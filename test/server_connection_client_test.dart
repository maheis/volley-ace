import 'package:material_ui/material_ui.dart';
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

void main() {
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
