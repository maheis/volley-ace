import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:volleyace/src/settings/app_settings.dart';
import 'package:volleyace/src/settings/server_connection_client.dart';
import 'package:volleyace/src/sharing/team_sharing_repository.dart';
import 'package:volleyace/src/sharing/team_sharing_page.dart';
import 'package:volleyace/src/sharing/shared_team_page.dart';
import 'package:volleyace/src/teams/teams_page.dart';

class MemoryTeamKeys implements TeamKeyStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class MemoryTeamServer extends ServerConnectionClient {
  Map<String, dynamic>? stored;
  String? readPIN;
  String? writeKey;
  bool loseCreateResponse = false;
  final methods = <String>[];

  @override
  Future<Map<String, dynamic>?> requestJson(
      {required String serverUrl,
      required String method,
      required String path,
      required bool allowUntrustedCertificate,
      Map<String, String> headers = const {},
      Map<String, dynamic>? payload}) async {
    methods.add(method);
    if (method == 'POST') {
      stored ??= {
        'id': headers['X-Team-ID'],
        'revision': 1,
        'payload': payload,
        'updatedAt': '2026-12-11T12:00:00Z'
      };
      readPIN = headers['X-Team-Read-PIN'];
      writeKey = headers['X-Team-Key'];
      if (loseCreateResponse) {
        loseCreateResponse = false;
        throw const ServerRequestException('Verbindung unterbrochen');
      }
      return stored;
    }
    if (stored == null) {
      throw const ServerRequestException('Fehlt', statusCode: 404);
    }
    if (headers['X-Team-Key'] != writeKey &&
        (method != 'GET' || headers['X-Team-Key'] != readPIN)) {
      throw const ServerRequestException('Verboten', statusCode: 403);
    }
    if (method == 'GET') return Map<String, dynamic>.from(stored!);
    if (headers['If-Match'] != '${stored!['revision']}') {
      throw const ServerRequestException('Konflikt', statusCode: 409);
    }
    if (method == 'DELETE') {
      stored = null;
      return null;
    }
    stored = {
      ...stored!,
      'revision': (stored!['revision'] as int) + 1,
      'payload': payload
    };
    return stored;
  }
}

void main() {
  late Database database;
  late MemoryTeamKeys keys;
  late MemoryTeamServer server;
  late TeamSharingRepository repository;
  const team = Team(id: 1, name: 'Lokales Team', players: [], coaches: []);
  final settings =
      AppSettings.defaults.copyWith(serverUrl: 'https://sync.example');

  setUp(() async {
    database = await databaseFactoryMemory
        .openDatabase('sharing-${DateTime.now().microsecondsSinceEpoch}');
    keys = MemoryTeamKeys();
    server = MemoryTeamServer();
    repository = TeamSharingRepository(database,
        settings: settings, keyStore: keys, client: server);
    await TeamsRepository(database).save([team]);
  });
  tearDown(() => database.close());

  test(
      'publish persists cloud metadata but keeps credentials out of the database',
      () async {
    final result = await repository.publish(team);
    expect(result.owner, isTrue);
    expect(result.revision, 1);
    expect(keys.values, hasLength(2));
    final cache = await StoreRef<String, Map<String, dynamic>>('cloud_teams')
        .find(database);
    final encoded = jsonEncode(cache.map((row) => row.value).toList());
    for (final secret in keys.values.values) {
      expect(encoded.contains(secret), isFalse);
    }
    final updated = await repository.publish(team);
    expect(updated.id, result.id);
    expect(updated.revision, 2);
    expect(server.methods, ['POST', 'PUT']);
  });

  testWidgets(
      'publishing requires confirmation and cached team opens without edit controls',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: TeamSharingPage(database: database, repository: repository)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('publish-team')));
    await tester.pumpAndSettle();
    expect(server.methods, isEmpty);
    expect(find.textContaining('Geburtsdaten'), findsOneWidget);
    await tester.tap(find.text('Veröffentlichen'));
    await tester.pumpAndSettle();
    expect(server.methods, ['POST']);
    await tester.tap(find.text('Lokales Team'));
    await tester.pumpAndSettle();
    expect(find.byType(SharedTeamPage), findsOneWidget);
    expect(find.byTooltip('Schreibgeschützter Teamstand'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.text('Speichern'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('read-only subscriber UI offers no publishing action for a team',
      (tester) async {
    final prepared = await tester.runAsync(() async {
      final published = await repository.publish(team);
      final readerDatabase =
          await databaseFactoryMemory.openDatabase('reader-ui');
      final reader = TeamSharingRepository(readerDatabase,
          settings: settings, keyStore: MemoryTeamKeys(), client: server);
      await reader.subscribe(published.id, server.readPIN!);
      return (readerDatabase, reader);
    });
    final (readerDatabase, reader) = prepared!;
    addTearDown(readerDatabase.close);
    await tester.pumpWidget(MaterialApp(
        home: TeamSharingPage(database: readerDatabase, repository: reader)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('publish-team')), findsNothing);
    await tester.tap(find.byTooltip('Team-Aktionen'));
    await tester.pumpAndSettle();
    expect(find.text('Veröffentlichen'), findsNothing);
    expect(find.text('Schreibzugang sichern'), findsNothing);
    expect(find.text('Aktualisieren'), findsOneWidget);
  });

  test('interrupted first upload retains keys and retries the same publication',
      () async {
    server.loseCreateResponse = true;
    await expectLater(
        repository.publish(team), throwsA(isA<ServerRequestException>()));
    final draft = (await repository.load()).single;
    expect(draft.revision, 0);
    expect(keys.values, hasLength(2));
    final published = await repository.publish(team);
    expect(published.id, draft.id);
    expect(published.revision, 1);
    expect(server.methods, ['POST', 'POST']);
  });

  test('subscription stays separate and cannot publish over its cached team',
      () async {
    final published = await repository.publish(team);
    final readerDatabase =
        await databaseFactoryMemory.openDatabase('sharing-reader');
    addTearDown(readerDatabase.close);
    await TeamsRepository(readerDatabase)
        .save([team.copyWith(name: 'Andere lokale Daten')]);
    final reader = TeamSharingRepository(readerDatabase,
        settings: settings, keyStore: MemoryTeamKeys(), client: server);
    final subscribed = await reader.subscribe(published.id, server.readPIN!);
    expect(subscribed.owner, isFalse);
    expect((await TeamsRepository(readerDatabase).load()).single.name,
        'Andere lokale Daten');
    await expectLater(reader.publish(team, existing: subscribed),
        throwsA(isA<ServerRequestException>()));
    final revision = (await reader.refresh(subscribed)).revision;
    expect(revision, 1);
    await reader.remove(subscribed);
    expect(server.stored, isNotNull);
    expect(await reader.load(), isEmpty);
  });

  test('stale writer cannot silently replace a newer snapshot', () async {
    final published = await repository.publish(team);
    server.stored!['revision'] = 2;
    await expectLater(repository.publish(team, existing: published),
        throwsA(isA<ServerRequestException>()));
    expect((await repository.load()).single.revision, 1);
    expect((await repository.refresh(published)).revision, 2);
  });

  test('owner access backup can be restored without sending it to the database',
      () async {
    final published = await repository.publish(team);
    final backup =
        await repository.accessBackup(published, includeWriteKey: true);
    final recoveryDatabase =
        await databaseFactoryMemory.openDatabase('sharing-recovery');
    addTearDown(recoveryDatabase.close);
    final recoveredKeys = MemoryTeamKeys();
    final recovery = TeamSharingRepository(recoveryDatabase,
        settings: settings, keyStore: recoveredKeys, client: server);
    final restored = await recovery.restoreAccess(backup);
    expect(restored.id, published.id);
    expect(restored.owner, isTrue);
    expect(restored.localTeamId, isNull);
    expect(recoveredKeys.values, hasLength(2));
  });

  test(
      'changing the configured server does not send its PIN to a previous server',
      () async {
    final published = await repository.publish(team);
    final changed = TeamSharingRepository(database,
        settings: settings.copyWith(serverUrl: 'https://other.example'),
        keyStore: keys,
        client: server);
    final calls = server.methods.length;
    await expectLater(
        changed.refresh(published), throwsA(isA<ServerRequestException>()));
    expect(server.methods.length, calls);
  });
}
