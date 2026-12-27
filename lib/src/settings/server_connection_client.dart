import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class ServerCredentialStore {
  Future<String?> readServerPin();
  Future<void> writeServerPin(String pin);
  Future<void> deleteServerPin();
  Future<String?> readTrustedFingerprint(String serverOrigin);
  Future<void> writeTrustedFingerprint(String serverOrigin, String fingerprint);
}

class SecureServerCredentialStore implements ServerCredentialStore {
  SecureServerCredentialStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _serverPinKey = 'volleyace.server.pin';
  static const String _fingerprintPrefix = 'volleyace.server.fingerprint.';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readServerPin() => _storage.read(key: _serverPinKey);

  @override
  Future<void> writeServerPin(String pin) =>
      _storage.write(key: _serverPinKey, value: pin);

  @override
  Future<void> deleteServerPin() => _storage.delete(key: _serverPinKey);

  @override
  Future<String?> readTrustedFingerprint(String serverOrigin) =>
      _storage.read(key: '$_fingerprintPrefix${_originKey(serverOrigin)}');

  @override
  Future<void> writeTrustedFingerprint(
    String serverOrigin,
    String fingerprint,
  ) =>
      _storage.write(
        key: '$_fingerprintPrefix${_originKey(serverOrigin)}',
        value: fingerprint,
      );

  String _originKey(String origin) =>
      sha256.convert(utf8.encode(origin)).toString();
}

enum ServerConnectionState { connected, certificateApprovalRequired, failed }

class ServerRequestException implements Exception {
  const ServerRequestException(this.message,
      {this.statusCode, this.errorCode, this.resourceId});
  final String message;
  final int? statusCode;
  final String? errorCode;
  final String? resourceId;

  @override
  String toString() => message;
}

class ServerConnectionResult {
  const ServerConnectionResult({
    required this.state,
    required this.message,
    this.fingerprint,
    this.version,
  });

  final ServerConnectionState state;
  final String message;
  final String? fingerprint;
  final String? version;

  bool get isConnected => state == ServerConnectionState.connected;
  bool get needsCertificateApproval =>
      state == ServerConnectionState.certificateApprovalRequired;
}

class ServerConnectionClient {
  ServerConnectionClient({
    ServerCredentialStore? credentialStore,
    HttpClient Function()? createHttpClient,
  })  : _credentialStore = credentialStore ?? SecureServerCredentialStore(),
        _createHttpClient = createHttpClient ?? HttpClient.new;

  static const Duration _requestTimeout = Duration(seconds: 8);
  static const int _maximumResponseBytes = 16 * 1024;

  final ServerCredentialStore _credentialStore;
  final HttpClient Function() _createHttpClient;

  Future<String?> readServerPin() => _credentialStore.readServerPin();

  Future<void> saveServerPin(String pin) =>
      _credentialStore.writeServerPin(pin);

  Future<void> deleteServerPin() => _credentialStore.deleteServerPin();

  static Uri statusUriFor(String serverUrl) {
    final uri = Uri.tryParse(serverUrl.trim());
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FormatException(
        'Bitte eine HTTPS-Adresse ohne Zugangsdaten, Pfad oder Parameter angeben.',
      );
    }
    return uri.replace(path: '/api/v1/status');
  }

  static String originFor(String serverUrl) {
    final statusUri = statusUriFor(serverUrl);
    return Uri(
      scheme: statusUri.scheme,
      host: statusUri.host.toLowerCase(),
      port: statusUri.hasPort ? statusUri.port : null,
    ).toString();
  }

  Future<ServerConnectionResult> testConnection({
    required String serverUrl,
    required String pin,
    required bool allowUntrustedCertificate,
  }) async {
    if (pin.isEmpty) {
      return const ServerConnectionResult(
        state: ServerConnectionState.failed,
        message: 'Server-PIN fehlt.',
      );
    }

    late final Uri statusUri;
    late final String origin;
    try {
      statusUri = statusUriFor(serverUrl);
      origin = originFor(serverUrl);
    } on FormatException catch (error) {
      return ServerConnectionResult(
        state: ServerConnectionState.failed,
        message: error.message,
      );
    }

    String? trustedFingerprint;
    try {
      trustedFingerprint =
          await _credentialStore.readTrustedFingerprint(origin);
    } catch (_) {
      return const ServerConnectionResult(
        state: ServerConnectionState.failed,
        message: 'Sicherer Gerätespeicher ist nicht verfügbar.',
      );
    }

    final httpClient = _createHttpClient()..connectionTimeout = _requestTimeout;
    String? presentedFingerprint;
    if (allowUntrustedCertificate) {
      httpClient.badCertificateCallback = (certificate, _, __) {
        presentedFingerprint = certificateFingerprint(certificate.der);
        return trustedFingerprint != null &&
            _fingerprintsMatch(trustedFingerprint, presentedFingerprint!);
      };
    }

    try {
      final request =
          await httpClient.getUrl(statusUri).timeout(_requestTimeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $pin');
      final response = await request.close().timeout(_requestTimeout);
      final body = await _readResponse(response).timeout(_requestTimeout);
      if (response.statusCode != HttpStatus.ok) {
        final message = switch (response.statusCode) {
          HttpStatus.unauthorized => 'Server-PIN wurde abgelehnt.',
          HttpStatus.tooManyRequests =>
            'Zu viele Versuche; der Server hat die IP gesperrt.',
          _ => 'Server antwortete mit HTTP ${response.statusCode}.',
        };
        return ServerConnectionResult(
          state: ServerConnectionState.failed,
          message: message,
        );
      }

      final payload = jsonDecode(body);
      if (payload is! Map || payload['status'] != 'ok') {
        return const ServerConnectionResult(
          state: ServerConnectionState.failed,
          message: 'Unerwartete Antwort vom Server.',
        );
      }
      return ServerConnectionResult(
        state: ServerConnectionState.connected,
        message: 'Verbindung erfolgreich.',
        version:
            payload['version'] is String ? payload['version'] as String : null,
      );
    } on HandshakeException {
      if (presentedFingerprint != null) {
        return ServerConnectionResult(
          state: ServerConnectionState.certificateApprovalRequired,
          message: trustedFingerprint == null
              ? 'Zertifikat ist nicht von einer vertrauenswürdigen Stelle signiert.'
              : 'Der Fingerprint des Serverzertifikats hat sich geändert.',
          fingerprint: presentedFingerprint,
        );
      }
      return const ServerConnectionResult(
        state: ServerConnectionState.failed,
        message:
            'TLS-Verbindung fehlgeschlagen. Zertifikat und Serveradresse prüfen.',
      );
    } on TimeoutException {
      return const ServerConnectionResult(
        state: ServerConnectionState.failed,
        message: 'Zeitüberschreitung beim Verbindungsaufbau.',
      );
    } on SocketException {
      return const ServerConnectionResult(
        state: ServerConnectionState.failed,
        message: 'Server nicht erreichbar. Adresse und Reverse Proxy prüfen.',
      );
    } on FormatException {
      return const ServerConnectionResult(
        state: ServerConnectionState.failed,
        message: 'Serverantwort ist kein gültiges JSON.',
      );
    } catch (_) {
      if (presentedFingerprint != null) {
        return ServerConnectionResult(
          state: ServerConnectionState.certificateApprovalRequired,
          message: trustedFingerprint == null
              ? 'Zertifikat ist nicht von einer vertrauenswürdigen Stelle signiert.'
              : 'Der Fingerprint des Serverzertifikats hat sich geändert.',
          fingerprint: presentedFingerprint,
        );
      }
      return const ServerConnectionResult(
        state: ServerConnectionState.failed,
        message: 'Verbindung fehlgeschlagen.',
      );
    } finally {
      httpClient.close(force: true);
    }
  }

  Future<void> trustFingerprint(String serverUrl, String fingerprint) async {
    final origin = originFor(serverUrl);
    await _credentialStore.writeTrustedFingerprint(origin, fingerprint);
  }

  Future<Map<String, dynamic>?> requestJson({
    required String serverUrl,
    required String method,
    required String path,
    required bool allowUntrustedCertificate,
    Map<String, String> headers = const {},
    Map<String, dynamic>? payload,
  }) async {
    final base = statusUriFor(serverUrl);
    final pin = await readServerPin();
    if (pin == null || pin.isEmpty) {
      throw const ServerRequestException(
          'Bitte zuerst die Serververbindung in den Einstellungen einrichten.');
    }
    final trusted =
        await _credentialStore.readTrustedFingerprint(originFor(serverUrl));
    final client = _createHttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    if (allowUntrustedCertificate) {
      client.badCertificateCallback = (certificate, host, port) =>
          host == base.host &&
          port == base.port &&
          trusted != null &&
          _fingerprintsMatch(trusted, certificateFingerprint(certificate.der));
    }
    try {
      final request = await client
          .openUrl(method, base.replace(path: path))
          .timeout(const Duration(seconds: 20));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $pin');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      headers.forEach(request.headers.set);
      if (payload != null) {
        final bytes = utf8.encode(jsonEncode(payload));
        if (bytes.length > 32 * 1024 * 1024) {
          throw const ServerRequestException(
              'Das Teampaket ist größer als 32 MiB.');
        }
        request.headers.contentType = ContentType.json;
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final response =
          await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        String? errorCode;
        String? resourceId;
        if (response.statusCode == 410 &&
            response.headers.contentType?.mimeType == 'application/json') {
          final body = BytesBuilder(copy: false);
          await for (final chunk
              in response.timeout(const Duration(seconds: 30))) {
            if (body.length + chunk.length > 4096) {
              throw const ServerRequestException(
                  'Ungültige Serverantwort zum Teamstatus.', statusCode: 410);
            }
            body.add(chunk);
          }
          try {
            final decoded = jsonDecode(utf8.decode(body.takeBytes()));
            if (decoded is Map<String, dynamic>) {
              errorCode = decoded['code'] is String ? decoded['code'] : null;
              resourceId = decoded['id'] is String ? decoded['id'] : null;
            }
          } on FormatException {
            throw const ServerRequestException(
                'Ungültige Serverantwort zum Teamstatus.', statusCode: 410);
          }
        }
        throw ServerRequestException(
            switch (response.statusCode) {
              401 => 'Die Server-PIN wurde abgelehnt.',
              403 =>
                'Der Team-Zugang ist ungültig oder erlaubt diese Aktion nicht.',
              404 =>
                'Team nicht verfügbar. Veröffentlichung und Serverversion prüfen.',
              410 => 'Teamfreigabe nicht mehr verfügbar.',
              409 =>
                'Der Serverstand hat sich geändert. Bitte zuerst aktualisieren.',
              413 =>
                'Das Teampaket überschreitet die Größenbegrenzung des Servers.',
              429 => 'Zu viele Zugangsversuche. Bitte später erneut versuchen.',
              _ =>
                'Serveranfrage fehlgeschlagen (HTTP ${response.statusCode}).',
            },
            statusCode: response.statusCode,
            errorCode: errorCode,
            resourceId: resourceId);
      }
      if (response.statusCode == 204) return null;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        if (builder.length + chunk.length > 34 * 1024 * 1024) {
          throw const ServerRequestException('Die Serverantwort ist zu groß.');
        }
        builder.add(chunk);
      }
      final decoded = jsonDecode(utf8.decode(builder.takeBytes()));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected an object');
      }
      return decoded;
    } on HandshakeException {
      throw const ServerRequestException(
          'Zertifikat nicht vertrauenswürdig. Bitte den Verbindungstest in den Einstellungen durchführen.');
    } on SocketException {
      throw const ServerRequestException(
          'Server nicht erreichbar. Der gespeicherte Teamstand bleibt verfügbar.');
    } on TimeoutException {
      throw const ServerRequestException(
          'Zeitüberschreitung. Den Serverstand vor einem erneuten Veröffentlichen prüfen.');
    } on FormatException {
      throw const ServerRequestException(
          'Der Server hat kein gültiges Teampaket geliefert.');
    } finally {
      client.close(force: true);
    }
  }

  static String certificateFingerprint(List<int> derBytes) {
    final digest = sha256.convert(derBytes).bytes;
    return digest
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(':');
  }

  static bool _fingerprintsMatch(String first, String second) =>
      first.replaceAll(':', '').toLowerCase() ==
      second.replaceAll(':', '').toLowerCase();

  static Future<String> _readResponse(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (builder.length + chunk.length > _maximumResponseBytes) {
        throw const FormatException('Serverantwort ist zu groß.');
      }
      builder.add(chunk);
    }
    return utf8.decode(builder.takeBytes());
  }
}
