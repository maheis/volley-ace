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
