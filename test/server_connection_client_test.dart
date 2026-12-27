import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:volleyace/src/settings/app_settings.dart';
import 'package:volleyace/src/settings/server_connection_client.dart';
import 'package:volleyace/src/settings/settings_page.dart';
import 'package:volleyace/src/settings/settings_repository.dart';

class _MemoryServerCredentialStore implements ServerCredentialStore {
  String? serverPin;
  final Map<String, String> fingerprints = <String, String>{};

  @override
  Future<String?> readServerPin() async => serverPin;

  @override
  Future<void> writeServerPin(String pin) async => serverPin = pin;

  @override
  Future<void> deleteServerPin() async => serverPin = null;

  @override
  Future<String?> readTrustedFingerprint(String serverOrigin) async =>
      fingerprints[serverOrigin];

  @override
  Future<void> writeTrustedFingerprint(
    String serverOrigin,
    String fingerprint,
  ) async {
    fingerprints[serverOrigin] = fingerprint;
  }
}

class _Headers implements HttpHeaders {
  _Headers([this.contentType]);

  @override
  ContentType? contentType;

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.body, {ContentType? contentType})
      : headers = _Headers(contentType);

  final String body;
  @override
  final int statusCode = 410;
  @override
  final HttpHeaders headers;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream<List<int>>.value(utf8.encode(body)).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this.response);
  final HttpClientResponse response;
  @override
  final HttpHeaders headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => response;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HttpClient implements HttpClient {
  _HttpClient(this.response);
  final HttpClientResponse response;
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _Request(response);
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('revocation errors preserve validated server response fields', () async {
    const id = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final credentials = _MemoryServerCredentialStore()..serverPin = 'pin';
    Future<void> check(String body, ContentType contentType,
        Matcher expected) async {
      final client = ServerConnectionClient(
        credentialStore: credentials,
        createHttpClient: () =>
            _HttpClient(_Response(body, contentType: contentType)),
      );
      await expectLater(
        client.requestJson(
          serverUrl: 'https://sync.example',
          method: 'GET',
          path: '/api/v1/teams/$id',
          allowUntrustedCertificate: false,
        ),
        throwsA(expected),
      );
    }

    await check('{"code":"team_publication_revoked","id":"$id"}',
        ContentType.json,
        isA<ServerRequestException>()
            .having((error) => error.statusCode, 'status', 410)
            .having((error) => error.errorCode, 'code', 'team_publication_revoked')
            .having((error) => error.resourceId, 'id', id));
    await check('not-json', ContentType.json,
        isA<ServerRequestException>()
            .having((error) => error.statusCode, 'status', 410)
            .having((error) => error.errorCode, 'code', isNull));
    await check('{"code":"team_publication_revoked","id":"$id"}',
        ContentType.text,
        isA<ServerRequestException>()
            .having((error) => error.errorCode, 'code', isNull));
  });

  testWidgets('Linux preview checkbox is saved with the other settings',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    AppSettings? saved;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    saved = await Navigator.of(context).push<AppSettings>(
                      MaterialPageRoute(
                          builder: (_) => SettingsPage(
                                initial: AppSettings.defaults,
                                serverConnectionClient: ServerConnectionClient(
                                  credentialStore:
                                      _MemoryServerCredentialStore(),
                                ),
                              )),
                    );
                  },
                  child: const Text('Open settings'),
                ),
              )),
    ));
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(find.text('Design'), findsOneWidget);
    final checkbox = find.byKey(const ValueKey('preview-updates-checkbox'));
    await tester.scrollUntilVisible(
      checkbox,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Update'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Update')).dy,
        lessThan(tester.getTopLeft(checkbox).dy));
    expect(find.text('Cloud'), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(checkbox).value, isFalse);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(saved?.preview, isTrue);
  });

  test('status endpoint requires HTTPS and a root server URL', () {
    expect(
      ServerConnectionClient.statusUriFor('https://sync.example'),
      Uri.parse('https://sync.example/api/v1/status'),
    );
    expect(
      ServerConnectionClient.statusUriFor('https://sync.example:9443/'),
      Uri.parse('https://sync.example:9443/api/v1/status'),
    );
    expect(
      () => ServerConnectionClient.statusUriFor('http://sync.example'),
      throwsFormatException,
    );
    expect(
      () => ServerConnectionClient.statusUriFor('https://sync.example/custom'),
      throwsFormatException,
    );
  });

  test('origin is normalized for per-server certificate trust', () {
    expect(
      ServerConnectionClient.originFor('https://Sync.Example:9443/'),
      'https://sync.example:9443',
    );
  });

  testWidgets('settings loads the PIN securely and shows connection controls',
      (tester) async {
    final credentials = _MemoryServerCredentialStore()
      ..serverPin = 'ValidServerPin123';
    final connectionClient =
        ServerConnectionClient(credentialStore: credentials);

    await tester.pumpWidget(MaterialApp(
      home: SettingsPage(
        initial: AppSettings.defaults.copyWith(
          serverUrl: 'https://sync.example',
        ),
        serverConnectionClient: connectionClient,
      ),
    ));
    await tester.pumpAndSettle();

    final serverUrlFinder = find.byKey(const ValueKey('server-url-input'));
    await tester.scrollUntilVisible(
      serverUrlFinder,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(serverUrlFinder, findsOneWidget);
    final serverPinFinder = find.byKey(const ValueKey('server-pin-input'));
    await tester.scrollUntilVisible(
      serverPinFinder,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    final pinField = tester.widget<TextField>(
      serverPinFinder,
    );
    expect(pinField.obscureText, isTrue);
    final connectionButton =
        find.byKey(const ValueKey('test-server-connection'));
    await tester.scrollUntilVisible(
      connectionButton,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      connectionButton,
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  test('settings repository persists server connection preferences', () async {
    final database = await databaseFactoryMemory.openDatabase(
      'server-connection-settings',
    );
    addTearDown(database.close);
    final repository = SettingsRepository(database);
    final configured = AppSettings.defaults.copyWith(
      serverUrl: 'https://sync.example',
      allowUntrustedServerCertificate: true,
    );

    await repository.save(configured);
    final loaded = await repository.load();

    expect(loaded.serverUrl, 'https://sync.example');
    expect(loaded.allowUntrustedServerCertificate, isTrue);
  });

  test('connection test rejects non-HTTPS URLs before network access',
      () async {
    final client = ServerConnectionClient(
      credentialStore: _MemoryServerCredentialStore(),
    );

    final result = await client.testConnection(
      serverUrl: 'http://sync.example',
      pin: 'ValidServerPin123',
      allowUntrustedCertificate: false,
    );

    expect(result.isConnected, isFalse);
    expect(result.message, contains('HTTPS-Adresse'));
  });
}
