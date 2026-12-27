import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:image/image.dart' as image;
import 'package:sembast/sembast_memory.dart' hide Finder;
import 'package:volleyace/src/settings/app_settings.dart';
import 'package:volleyace/src/settings/server_connection_client.dart';
import 'package:volleyace/src/sharing/team_sharing_repository.dart';
import 'package:volleyace/src/sharing/team_sharing_page.dart';
import 'package:volleyace/src/sharing/subscription_update_watcher.dart';
import 'package:volleyace/src/sharing/cloud_projection.dart';
import 'package:volleyace/src/sharing/shared_team_page.dart';
import 'package:volleyace/src/teams/teams_page.dart';
import 'package:volleyace/src/teams/players_page.dart';
import 'package:volleyace/src/app.dart';
import 'package:volleyace/src/settings/settings_controller.dart';
import 'package:volleyace/src/settings/settings_repository.dart';
import 'package:volleyace/src/sharing/team_qr_input.dart';
import 'package:volleyace/src/sharing/cloud_readonly.dart';
import 'package:volleyace/src/analytics/match_stats_page.dart';
import 'package:volleyace/src/training/training_page.dart';

Future<void> expectQrData(WidgetTester tester, Finder finder, String data) async {
  final qr = tester.widget<QrImageView>(finder);
  final painter = tester
      .widgetList<CustomPaint>(
        find.descendant(of: finder, matching: find.byType(CustomPaint)),
      )
      .map((widget) => widget.painter)
      .whereType<QrPainter>()
      .single;
  final rendered = (await tester.runAsync(() async {
    final actual = await painter.toImageData(256);
    final expected = await QrPainter(
      data: data,
      version: QrVersions.auto,
      gapless: qr.gapless,
      errorCorrectionLevel: qr.errorCorrectionLevel,
    ).toImageData(256);
    return (actual!.buffer.asUint8List(), expected!.buffer.asUint8List());
  }))!;
  expect(rendered.$1, orderedEquals(rendered.$2));
}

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
  bool losePersonResponse = false;
  String? revokedId;
  ServerRequestException? getFailure;
  Completer<void>? teamGetGate;
  final methods = <String>[];
  final people = <String, String>{};
  static const serverID = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

  @override
  Future<Map<String, dynamic>?> requestJson({
    required String serverUrl,
    required String method,
    required String path,
    required bool allowUntrustedCertificate,
    Map<String, String> headers = const {},
    Map<String, dynamic>? payload,
  }) async {
    methods.add(method);
    if (path == '/api/v1/people' && method == 'POST') {
      final token = payload!['token'] as String;
      final id = people.putIfAbsent(
        token,
        () => String.fromCharCode(65 + people.length),
      );
      if (losePersonResponse) {
        losePersonResponse = false;
        throw const ServerRequestException('Verbindung unterbrochen');
      }
      return {'serverId': serverID, 'value': id};
    }
    if (path.startsWith('/api/v1/people/') && method == 'GET') {
      final id = path.substring('/api/v1/people/'.length);
      if (!people.containsValue(id)) {
        throw const ServerRequestException('Fehlt', statusCode: 404);
      }
      return {'serverId': serverID, 'value': id};
    }
    if (method == 'POST') {
      stored ??= {
        'id': headers['X-Team-ID'],
        'revision': 1,
        'payload': payload,
        'updatedAt': '2026-12-11T12:00:00Z',
      };
      readPIN = headers['X-Team-Read-PIN'];
      writeKey = headers['X-Team-Key'];
      if (loseCreateResponse) {
        loseCreateResponse = false;
        throw const ServerRequestException('Verbindung unterbrochen');
      }
      return stored;
    }
    if (method == 'GET' && teamGetGate != null) {
      await teamGetGate!.future;
    }
    if (method == 'GET' && getFailure != null) throw getFailure!;
    if (stored == null) {
      if (revokedId != null && path.endsWith(revokedId!)) {
        if (headers['X-Team-Key'] != writeKey &&
            (method != 'GET' || headers['X-Team-Key'] != readPIN)) {
          throw const ServerRequestException('Verboten', statusCode: 403);
        }
        throw ServerRequestException('Widerrufen',
            statusCode: 410,
            errorCode: 'team_publication_revoked',
            resourceId: revokedId);
      }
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
      revokedId = stored!['id'] as String;
      stored = null;
      return null;
    }
    stored = {
      ...stored!,
      'revision': (stored!['revision'] as int) + 1,
      'payload': payload,
    };
    return stored;
  }
}

class BatchSyncRepository extends TeamSharingRepository {
  BatchSyncRepository(super.database, {required super.settings, required this.entries});

  final List<CloudTeam> entries;
  final List<int> attempts = [];
  final Map<String, CloudTeam> updates = {};

  @override
  Future<List<CloudTeam>> load() async => entries;

  @override
  Future<CloudTeam> publish(Team localTeam, {CloudTeam? existing}) async {
    attempts.add(localTeam.id);
    if (localTeam.id == 1) {
      throw const ServerRequestException('Konflikt', statusCode: 409);
    }
    return existing!;
  }

  @override
  Future<CloudTeam> fetch(CloudTeam entry) async => updates[entry.recordKey]!;

  @override
  Future<CloudTeam> refresh(CloudTeam entry) async {
    final update = updates[entry.recordKey]!;
    entries[entries.indexOf(entry)] = update;
    return update;
  }
}

void main() {
  test('read-only guard blocks all projected normal data kinds', () async {
    final database = await databaseFactoryMemory.openDatabase('readonly-guard');
    addTearDown(database.close);
    await StoreRef<String, Map<String, dynamic>>(
      'cloud_projections',
    ).record('team-a').put(database, {
      'teams': [1],
      'people': [2],
      'matches': [3],
      'training': [4],
      'plans': [5],
      'exercises': [6],
    });
    for (final entry in {
      ('teams', 1),
      ('people', 2),
      ('matches', 3),
      ('training', 4),
      ('plans', 5),
      ('exercises', 6),
    }) {
      await expectLater(
        CloudReadonlyGuard.assertEditable(database, entry.$1, entry.$2),
        throwsA(isA<CloudReadonlyException>()),
      );
    }
    await CloudReadonlyGuard.assertEditable(database, 'teams', 99);
  });

  late Database database;
  late MemoryTeamKeys keys;
  late MemoryTeamServer server;
  late TeamSharingRepository repository;
  const team = Team(id: 1, name: 'Lokales Team', players: [], coaches: []);
  final settings = AppSettings.defaults.copyWith(
    serverUrl: 'https://sync.example',
  );

  setUp(() async {
    database = await databaseFactoryMemory.openDatabase(
      'sharing-${DateTime.now().microsecondsSinceEpoch}',
    );
    keys = MemoryTeamKeys();
    server = MemoryTeamServer();
    repository = TeamSharingRepository(
      database,
      settings: settings,
      keyStore: keys,
      client: server,
    );
    await TeamsRepository(database).save([team]);
  });
  tearDown(() => database.close());

  testWidgets('subscription update requires consent and checks again for newer revisions',
      (tester) async {
    final prepared = await tester.runAsync(() async {
      final published = await repository.publish(team);
      final readerDatabase = await databaseFactoryMemory.openDatabase('update-reader');
      final reader = TeamSharingRepository(readerDatabase,
          settings: settings, keyStore: MemoryTeamKeys(), client: server);
      final subscribed = await reader.subscribe(published.id, server.readPIN!);
      await repository.publish(team.copyWith(name: 'Neu 2'));
      return (readerDatabase, reader, subscribed);
    });
    final (readerDatabase, reader, subscribed) = prepared!;
    addTearDown(readerDatabase.close);
    await tester.pumpWidget(MaterialApp(
      home: SubscriptionUpdateWatcher(
        database: readerDatabase,
        settings: settings,
        repository: reader,
        child: const Scaffold(body: Text('Start')),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Neuer Teamstand verfügbar'), findsOneWidget);
    expect((await tester.runAsync(reader.load))!.single.revision, 1);
    expect((await tester.runAsync(() => TeamsRepository(readerDatabase).load()))!
        .single.name, 'Lokales Team');
    await tester.tap(find.text('Später'));
    await tester.pumpAndSettle();
    server.methods.clear();
    await tester.pump(const Duration(minutes: 14, seconds: 59));
    await tester.pumpAndSettle();
    expect(server.methods.where((method) => method == 'GET'), isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(server.methods.where((method) => method == 'GET'), hasLength(1));
    expect(find.text('Neuer Teamstand verfügbar'), findsNothing);
    await tester.runAsync(() => repository.publish(team.copyWith(name: 'Neu 3')));
    await tester.pump(const Duration(minutes: 15));
    await tester.pumpAndSettle();
    expect(find.text('Neuer Teamstand verfügbar'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('import-subscription-update')));
    await tester.pumpAndSettle();
    expect((await tester.runAsync(reader.load))!.single.revision, 3);
    expect((await tester.runAsync(() => TeamsRepository(readerDatabase).load()))!
        .single.name, 'Neu 3');
    await tester.runAsync(() async {
      await expectLater(reader.refresh(subscribed),
          throwsA(isA<CloudProjectionException>()));
      await expectLater(reader.removeRevoked(subscribed),
          throwsA(isA<CloudProjectionException>()));
      expect((await reader.load()).single.revision, 3);
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sync button processes publications and subscriptions despite conflicts',
      (tester) async {
    final entry = (await tester.runAsync(() => repository.publish(team)))!;
    const secondTeam = Team(id: 2, name: 'Zweites Team', players: [], coaches: []);
    await tester.runAsync(() => TeamsRepository(database).save([team, secondTeam]));
    final second = CloudTeam(
      id: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      origin: entry.origin,
      revision: 1,
      payload: entry.payload,
      owner: true,
      localTeamId: 2,
    );
    final subscription = CloudTeam(
      id: 'cccccccccccccccccccccccccccccccc',
      origin: entry.origin,
      revision: 1,
      payload: entry.payload,
      owner: false,
    );
    final batch = BatchSyncRepository(database, settings: settings,
        entries: [entry, second, subscription]);
    batch.updates[subscription.recordKey] = CloudTeam(
      id: subscription.id,
      origin: subscription.origin,
      revision: 2,
      payload: subscription.payload,
      owner: false,
    );
    await tester.pumpWidget(MaterialApp(
      home: TeamSharingPage(database: database, repository: batch),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sync-published-teams')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Neuer Teamstand verfügbar'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('import-subscription-update')));
    await tester.pumpAndSettle();
    expect(batch.attempts, [1, 2]);
    expect(find.textContaining('Synchronisiert: 1/2.'), findsOneWidget);
    expect(find.textContaining('1 geprüft, 1 importiert'), findsOneWidget);
    expect(batch.entries.last.revision, 2);
    expect(find.textContaining('Konflikt'), findsOneWidget);
  });

  testWidgets('sync button updates read-only subscriptions only after consent',
      (tester) async {
    final prepared = await tester.runAsync(() async {
      final published = await repository.publish(team);
      final readerDatabase = await databaseFactoryMemory.openDatabase('sync-reader');
      final reader = TeamSharingRepository(readerDatabase,
          settings: settings, keyStore: MemoryTeamKeys(), client: server);
      await reader.subscribe(published.id, server.readPIN!);
      await repository.publish(team.copyWith(name: 'Neu'));
      return (readerDatabase, reader);
    });
    final (readerDatabase, reader) = prepared!;
    addTearDown(readerDatabase.close);
    await tester.pumpWidget(MaterialApp(
      home: TeamSharingPage(database: readerDatabase, repository: reader),
    ));
    await tester.pumpAndSettle();
    final sync = find.byKey(const ValueKey('sync-published-teams'));
    expect(sync, findsOneWidget);
    await tester.tap(sync);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Neuer Teamstand verfügbar'), findsOneWidget);
    expect((await tester.runAsync(reader.load))!.single.revision, 1);
    await tester.tap(find.text('Später'));
    await tester.pumpAndSettle();
    expect((await tester.runAsync(reader.load))!.single.revision, 1);
    await tester.tap(sync);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Neuer Teamstand verfügbar'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('import-subscription-update')));
    await tester.pumpAndSettle();
    expect((await tester.runAsync(reader.load))!.single.revision, 2);
    expect((await tester.runAsync(() => TeamsRepository(readerDatabase).load()))!
        .single.name, 'Neu');
    await tester.tap(sync);
    await tester.pumpAndSettle();
    expect(find.text('Neuer Teamstand verfügbar'), findsNothing);
    expect((await tester.runAsync(reader.load))!.single.revision, 2);
  });

  test('simultaneous subscription checks do not prompt twice', () async {
    final published = await repository.publish(team);
    final entry = CloudTeam(
      id: published.id,
      origin: published.origin,
      revision: 1,
      payload: published.payload,
      owner: false,
    );
    final batch = BatchSyncRepository(database, settings: settings, entries: [entry]);
    batch.updates[entry.recordKey] = CloudTeam(
      id: entry.id, origin: entry.origin, revision: 2,
      payload: entry.payload, owner: false,
    );
    final coordinator = SubscriptionUpdateCoordinator.forDatabase(database);
    final shown = Completer<void>();
    final release = Completer<void>();
    var prompts = 0;
    Future<bool?> confirm(CloudTeam current, CloudTeam remote) async {
      prompts++;
      shown.complete();
      await release.future;
      return true;
    }
    final first = coordinator.check(
        repository: batch, isActive: () => true, confirm: confirm);
    await shown.future;
    final second = coordinator.check(
        repository: batch, isActive: () => true, confirm: confirm,
        includePostponed: true);
    release.complete();
    final results = await Future.wait([first, second]);
    expect(prompts, 1);
    expect(results.map((result) => result.imported), [1, 0]);
  });

  testWidgets('subscription check reports connection errors without changing cache',
      (tester) async {
    final prepared = await tester.runAsync(() async {
      final published = await repository.publish(team);
      final readerDatabase = await databaseFactoryMemory.openDatabase('offline-reader');
      final reader = TeamSharingRepository(readerDatabase,
          settings: settings, keyStore: MemoryTeamKeys(), client: server);
      await reader.subscribe(published.id, server.readPIN!);
      server.stored = null;
      return (readerDatabase, reader);
    });
    final (readerDatabase, reader) = prepared!;
    addTearDown(readerDatabase.close);
    await tester.pumpWidget(MaterialApp(
      home: SubscriptionUpdateWatcher(
        database: readerDatabase,
        settings: settings,
        repository: reader,
        child: const Scaffold(body: Text('Start')),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cloud-Prüfung fehlgeschlagen'), findsOneWidget);
    expect(find.text('Neuer Teamstand verfügbar'), findsNothing);
    expect((await tester.runAsync(reader.load))!.single.revision, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('revoked subscription is removed automatically and reported',
      (tester) async {
    final prepared = await tester.runAsync(() async {
      final published = await repository.publish(team);
      final readerDatabase = await databaseFactoryMemory.openDatabase('revoked-reader');
      await TeamsRepository(readerDatabase)
          .save([team.copyWith(name: 'Eigenes Team')]);
      final readerKeys = MemoryTeamKeys();
      final reader = TeamSharingRepository(readerDatabase,
          settings: settings, keyStore: readerKeys, client: server);
      await reader.subscribe(published.id, server.readPIN!);
      await repository.remove(published);
      return (readerDatabase, reader, readerKeys);
    });
    final (readerDatabase, reader, readerKeys) = prepared!;
    addTearDown(readerDatabase.close);
    await tester.pumpWidget(MaterialApp(
      home: SubscriptionUpdateWatcher(
        database: readerDatabase,
        settings: settings,
        repository: reader,
        child: const Scaffold(body: Text('Start')),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Freigabe aufgehoben, Abo entfernt'), findsOneWidget);
    expect(find.text('Neuer Teamstand verfügbar'), findsNothing);
    expect(await tester.runAsync(reader.load), isEmpty);
    expect((await tester.runAsync(() => TeamsRepository(readerDatabase).load()))!
        .map((team) => team.name), ['Eigenes Team']);
    expect(readerKeys.values, isEmpty);
    expect((await tester.runAsync(() => TeamsRepository(database).load()))!
        .single.name, 'Lokales Team');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('manual full sync removes a revoked subscription', (tester) async {
    final prepared = await tester.runAsync(() async {
      final published = await repository.publish(team);
      final readerDatabase = await databaseFactoryMemory.openDatabase('revoked-sync-reader');
      final reader = TeamSharingRepository(readerDatabase,
          settings: settings, keyStore: MemoryTeamKeys(), client: server);
      await reader.subscribe(published.id, server.readPIN!);
      await repository.remove(published);
      return (readerDatabase, reader);
    });
    final (readerDatabase, reader) = prepared!;
    addTearDown(readerDatabase.close);
    await tester.pumpWidget(MaterialApp(
      home: TeamSharingPage(database: readerDatabase, repository: reader),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sync-published-teams')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Freigabe aufgehoben, Abo entfernt'), findsOneWidget);
    expect(await tester.runAsync(reader.load), isEmpty);
    expect(await tester.runAsync(() => TeamsRepository(readerDatabase).load()), isEmpty);
  });

  testWidgets('manual single-team refresh removes a revoked subscription',
      (tester) async {
    final prepared = await tester.runAsync(() async {
      final published = await repository.publish(team);
      final readerDatabase = await databaseFactoryMemory.openDatabase('revoked-single-reader');
      final reader = TeamSharingRepository(readerDatabase,
          settings: settings, keyStore: MemoryTeamKeys(), client: server);
      await reader.subscribe(published.id, server.readPIN!);
      await repository.remove(published);
      return (readerDatabase, reader);
    });
    final (readerDatabase, reader) = prepared!;
    addTearDown(readerDatabase.close);
    await tester.pumpWidget(MaterialApp(
      home: TeamSharingPage(database: readerDatabase, repository: reader),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Team-Aktionen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aktualisieren'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Freigabe aufgehoben, Abo entfernt'), findsOneWidget);
    expect(await tester.runAsync(reader.load), isEmpty);
  });

  test('unconfirmed errors never remove a subscription', () async {
    final published = await repository.publish(team);
    final readerDatabase = await databaseFactoryMemory.openDatabase('safe-revocation');
    addTearDown(readerDatabase.close);
    final reader = TeamSharingRepository(readerDatabase,
        settings: settings, keyStore: MemoryTeamKeys(), client: server);
    await reader.subscribe(published.id, server.readPIN!);
    final errors = [
      const ServerRequestException('offline'),
      const ServerRequestException('missing', statusCode: 404),
      const ServerRequestException('forbidden', statusCode: 403),
      const ServerRequestException('gone', statusCode: 410),
      const ServerRequestException('wrong team', statusCode: 410,
          errorCode: 'team_publication_revoked',
          resourceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'),
    ];
    for (final error in errors) {
      server.getFailure = error;
      final result = await SubscriptionUpdateCoordinator.forDatabase(readerDatabase)
          .check(repository: reader, isActive: () => true,
              confirm: (_, _) async => fail('Unexpected confirmation'));
      expect(result.failures, hasLength(1));
      expect(result.removed, isEmpty);
      expect(await reader.load(), hasLength(1));
      expect(await TeamsRepository(readerDatabase).load(), hasLength(1));
    }
  });

  test('owner can finish removal after a lost delete response', () async {
    final published = await repository.publish(team);
    await server.requestJson(
      serverUrl: settings.serverUrl,
      method: 'DELETE',
      path: '/api/v1/teams/${published.id}',
      allowUntrustedCertificate: false,
      headers: {
        'X-Team-Key': keys.values[published.keyName('write')]!,
        'If-Match': '${published.revision}',
      },
    );
    await repository.remove(published);
    expect(await repository.load(), isEmpty);
    expect(keys.values, isEmpty);
    expect(await TeamsRepository(database).load(), hasLength(1));
  });

  test('revocation preserves locally owned shared people', () async {
    final readerDatabase = await databaseFactoryMemory.openDatabase('revoked-person');
    addTearDown(readerDatabase.close);
    const identity = GlobalPersonId(serverId: MemoryTeamServer.serverID, value: 'A');
    const localPerson = LocalPerson(id: 7, memberNumber: 7, name: 'Lokal',
        isPlayer: true, globalId: identity);
    const sourcePerson = LocalPerson(id: 91, memberNumber: 91, name: 'Lokal',
        isPlayer: true, globalId: identity);
    const cloudPerson = LocalPerson(id: 92, memberNumber: 92, name: 'Nur Cloud',
        isPlayer: true);
    TeamPlayer player(int id, int personId, String name) => TeamPlayer(
        id: id, name: name, number: 1, birthDate: null,
        position: '', profile: '', personId: personId);
    final localTeam = Team(id: 1, name: 'Eigenes Team',
        players: [player(1, 7, 'Lokal')], coaches: const []);
    final cloudTeam = Team(id: 2, name: 'Cloud Team',
        players: [player(2, 91, 'Lokal'), player(3, 92, 'Nur Cloud')],
        coaches: const []);
    await PeopleRepository(readerDatabase).save([localPerson]);
    await TeamsRepository(readerDatabase).save([localTeam]);
    const id = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    server.readPIN = '12345678';
    server.stored = {
      'id': id, 'revision': 1,
      'payload': {
        'type': 'team-publication', 'formatVersion': 1,
        'team': cloudTeam.toJson(), 'teams': [cloudTeam.toJson()],
        'people': {'people': [sourcePerson.toJson(), cloudPerson.toJson()]},
      },
    };
    final reader = TeamSharingRepository(readerDatabase,
        settings: settings, keyStore: MemoryTeamKeys(), client: server);
    await reader.subscribe(id, server.readPIN!);
    expect(await PeopleRepository(readerDatabase).load(), hasLength(2));
    server.stored = null;
    server.revokedId = id;
    final result = await SubscriptionUpdateCoordinator.forDatabase(readerDatabase)
        .check(repository: reader, isActive: () => true,
            confirm: (_, _) async => fail('Unexpected confirmation'));
    expect(result.removed, ['Cloud Team']);
    final remaining = await PeopleRepository(readerDatabase).load();
    expect(remaining.map((person) => person.id), [localPerson.id]);
    expect((await TeamsRepository(readerDatabase).load()).single.players.single.personId,
        localPerson.id);
  });

  test('shared projected people remain until their last subscription is removed',
      () async {
    final readerDatabase = await databaseFactoryMemory.openDatabase('shared-people');
    addTearDown(readerDatabase.close);
    const person = LocalPerson(id: 1, memberNumber: 1, name: 'Cloud',
        isPlayer: true,
        globalId: GlobalPersonId(serverId: MemoryTeamServer.serverID, value: 'A'));
    const cloudTeam = Team(id: 1, name: 'Cloud Team', coaches: [], players: [
      TeamPlayer(id: 1, name: 'Cloud', number: 1, birthDate: null,
          position: '', profile: '', personId: 1),
    ]);
    final payload = {
      'type': 'team-publication', 'formatVersion': 1,
      'team': cloudTeam.toJson(), 'teams': [cloudTeam.toJson()],
      'people': {'people': [person.toJson()]},
    };
    server.readPIN = '12345678';
    final reader = TeamSharingRepository(readerDatabase,
        settings: settings, keyStore: MemoryTeamKeys(), client: server);
    server.stored = {'id': 'a' * 32, 'revision': 1, 'payload': payload};
    final first = await reader.subscribe('a' * 32, server.readPIN!);
    server.stored = {'id': 'b' * 32, 'revision': 1, 'payload': payload};
    final second = await reader.subscribe('b' * 32, server.readPIN!);
    expect(await PeopleRepository(readerDatabase).load(), hasLength(1));
    await reader.remove(first);
    expect(await PeopleRepository(readerDatabase).load(), hasLength(1));
    await reader.remove(second);
    expect(await PeopleRepository(readerDatabase).load(), isEmpty);
  });

  test('legacy subscription does not delete people of unknown ownership',
      () async {
    final readerDatabase = await databaseFactoryMemory.openDatabase('legacy-people');
    addTearDown(readerDatabase.close);
    const person = LocalPerson(id: 1, memberNumber: 1, name: 'Alt', isPlayer: true);
    const cloudTeam = Team(id: 1, name: 'Alt', coaches: [], players: [
      TeamPlayer(id: 1, name: 'Alt', number: 1, birthDate: null,
          position: '', profile: '', personId: 1),
    ]);
    server.readPIN = '12345678';
    server.stored = {'id': 'a' * 32, 'revision': 1, 'payload': {
      'type': 'team-publication', 'formatVersion': 1,
      'team': cloudTeam.toJson(), 'teams': [cloudTeam.toJson()],
      'people': {'people': [person.toJson()]},
    }};
    final reader = TeamSharingRepository(readerDatabase,
        settings: settings, keyStore: MemoryTeamKeys(), client: server);
    final entry = await reader.subscribe('a' * 32, server.readPIN!);
    final record = StoreRef<String, Map<String, dynamic>>('cloud_projections')
        .record(entry.recordKey);
    final projection = Map<String, dynamic>.from(
        (await record.get(readerDatabase))!)..remove('ownedPeople');
    await record.put(readerDatabase, projection);
    await reader.remove(entry);
    expect(await TeamsRepository(readerDatabase).load(), isEmpty);
    expect(await PeopleRepository(readerDatabase).load(), hasLength(1));
  });

  test('in-flight refresh cannot restore a removed subscription', () async {
    final published = await repository.publish(team);
    final readerDatabase = await databaseFactoryMemory.openDatabase('removed-reader');
    addTearDown(readerDatabase.close);
    final reader = TeamSharingRepository(readerDatabase,
        settings: settings, keyStore: MemoryTeamKeys(), client: server);
    final subscribed = await reader.subscribe(published.id, server.readPIN!);
    await repository.publish(team.copyWith(name: 'Neu'));
    server.teamGetGate = Completer<void>();
    server.methods.clear();
    final refresh = reader.refresh(subscribed);
    while (!server.methods.contains('GET')) {
      await Future<void>.delayed(Duration.zero);
    }
    await reader.remove(subscribed);
    server.teamGetGate!.complete();
    await expectLater(refresh, throwsA(isA<CloudProjectionException>()));
    expect(await reader.load(), isEmpty);
    expect(await TeamsRepository(readerDatabase).load(), isEmpty);
  });

  test(
    'publish persists cloud metadata but keeps credentials out of the database',
    () async {
      final result = await repository.publish(team);
      expect(result.owner, isTrue);
      expect(result.revision, 1);
      expect(keys.values, hasLength(2));
      final cache = await StoreRef<String, Map<String, dynamic>>(
        'cloud_teams',
      ).find(database);
      final encoded = jsonEncode(cache.map((row) => row.value).toList());
      for (final secret in keys.values.values) {
        expect(encoded.contains(secret), isFalse);
      }
      final updated = await repository.publish(team);
      expect(updated.id, result.id);
      expect(updated.revision, 2);
      expect(server.methods, ['POST', 'PUT']);
    },
  );

  test(
    'publication registers both players and coaches once and includes their global IDs',
    () async {
      final peopleRepository = PeopleRepository(database);
      await peopleRepository.save(const [
        LocalPerson(id: 1, memberNumber: 1, name: 'Spieler', isPlayer: true),
        LocalPerson(id: 2, memberNumber: 2, name: 'Trainer', isCoach: true),
      ]);
      const roster = Team(
        id: 1,
        name: 'Team',
        players: [
          TeamPlayer(
            id: 1,
            name: 'Spieler',
            number: 7,
            birthDate: null,
            position: '',
            profile: '',
            personId: 1,
          ),
        ],
        coaches: [
          TeamCoach(
            id: 2,
            name: 'Trainer',
            birthDate: null,
            position: '',
            profile: '',
            personId: 2,
          ),
        ],
      );
      final first = await repository.publish(roster);
      final people = await peopleRepository.load();
      expect(people.map((person) => person.globalId?.value), ['A', 'B']);
      expect(people.map((person) => person.globalId?.serverId), [
        MemoryTeamServer.serverID,
        MemoryTeamServer.serverID,
      ]);
      final payloadPeople = (first.payload['people'] as Map)['people'] as List;
      expect(
        payloadPeople.every(
          (person) => !(person as Map).containsKey('registrationId'),
        ),
        isTrue,
      );
      expect(payloadPeople.map((person) => (person as Map)['globalId']), [
        {'serverId': MemoryTeamServer.serverID, 'value': 'A'},
        {'serverId': MemoryTeamServer.serverID, 'value': 'B'},
      ]);
      await repository.publish(roster);
      expect(server.people, hasLength(2));
      expect(server.methods.where((method) => method == 'POST'), hasLength(3));
    },
  );

  test(
    'a lost registration response retries without creating another global person',
    () async {
      const roster = Team(
        id: 1,
        name: 'Team',
        players: [
          TeamPlayer(
            id: 1,
            name: 'A',
            number: 7,
            birthDate: null,
            position: '',
            profile: '',
            personId: 1,
          ),
        ],
        coaches: [],
      );
      final peopleRepository = PeopleRepository(database);
      await peopleRepository.save(const [
        LocalPerson(id: 1, memberNumber: 1, name: 'A', isPlayer: true),
      ]);
      server.losePersonResponse = true;
      await expectLater(
        repository.publish(roster),
        throwsA(isA<ServerRequestException>()),
      );
      expect(server.stored, isNull);
      expect(server.people, hasLength(1));
      expect((await peopleRepository.load()).single.globalId, isNull);
      await repository.publish(roster);
      expect(server.people, hasLength(1));
      expect((await peopleRepository.load()).single.globalId?.value, 'A');
    },
  );

  test(
    'manual global identity assignment refuses duplicate local matches',
    () async {
      await PeopleRepository(database).save(const [
        LocalPerson(id: 1, memberNumber: 1, name: 'Spieler', isPlayer: true),
        LocalPerson(id: 2, memberNumber: 2, name: 'Trainer', isCoach: true),
      ]);
      server.people['token'] = 'A';
      final identity = await repository.lookupPerson('a');
      await repository.assignPerson(1, identity);
      await expectLater(
        repository.assignPerson(2, identity),
        throwsFormatException,
      );
      expect((await PeopleRepository(database).load())[1].globalId, isNull);
    },
  );

  test(
    'reused local numeric ID never reuses a deleted persons global ID',
    () async {
      const roster = Team(
        id: 1,
        name: 'Team',
        players: [
          TeamPlayer(
            id: 1,
            name: 'A',
            number: 7,
            birthDate: null,
            position: '',
            profile: '',
            personId: 1,
          ),
        ],
        coaches: [],
      );
      final peopleRepository = PeopleRepository(database);
      await peopleRepository.save(const [
        LocalPerson(id: 1, memberNumber: 1, name: 'A', isPlayer: true),
      ]);
      await repository.publish(roster);
      expect((await peopleRepository.load()).single.globalId?.value, 'A');
      await peopleRepository.save(const [
        LocalPerson(
          id: 1,
          memberNumber: 2,
          name: 'Neue Person',
          isPlayer: true,
        ),
      ]);
      await repository.publish(roster);
      expect((await peopleRepository.load()).single.globalId?.value, 'B');
    },
  );

  testWidgets('a trainer links an existing global ID only after confirmation', (
    tester,
  ) async {
    server.people['registered'] = 'A';
    await tester.runAsync(
      () => PeopleRepository(database).save(const [
        LocalPerson(id: 1, memberNumber: 1, name: 'Trainer', isCoach: true),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PlayersPage(
          database: database,
          initialPersonId: 1,
          sharingRepository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('link-global-person-id')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('global-person-id-input')),
      'a',
    );
    await tester.tap(find.text('Prüfen'));
    await tester.pumpAndSettle();
    expect(find.text('Person zuordnen?'), findsOneWidget);
    expect(
      (await tester.runAsync(
        () => PeopleRepository(database).load(),
      ))!.single.globalId,
      isNull,
    );
    await tester.tap(find.text('Zuordnen'));
    await tester.pumpAndSettle();
    expect(find.text('ID 1-A'), findsOneWidget);
    expect(
      (await tester.runAsync(
        () => PeopleRepository(database).load(),
      ))!.single.globalId?.value,
      'A',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'publishing requires confirmation and cached team opens without edit controls',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TeamSharingPage(database: database, repository: repository),
        ),
      );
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
    },
  );

  testWidgets(
    'read-only subscriber UI offers no publishing action for a team',
    (tester) async {
      final prepared = await tester.runAsync(() async {
        final published = await repository.publish(team);
        final readerDatabase = await databaseFactoryMemory.openDatabase(
          'reader-ui',
        );
        final reader = TeamSharingRepository(
          readerDatabase,
          settings: settings,
          keyStore: MemoryTeamKeys(),
          client: server,
        );
        await reader.subscribe(published.id, server.readPIN!);
        return (readerDatabase, reader);
      });
      final (readerDatabase, reader) = prepared!;
      addTearDown(readerDatabase.close);
      await tester.pumpWidget(
        MaterialApp(
          home: TeamSharingPage(database: readerDatabase, repository: reader),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('publish-team')), findsNothing);
      await tester.tap(find.byTooltip('Team-Aktionen'));
      await tester.pumpAndSettle();
      expect(find.text('Veröffentlichen'), findsNothing);
      expect(find.text('Schreibzugang sichern'), findsNothing);
      expect(find.text('Aktualisieren'), findsOneWidget);
    },
  );

  testWidgets(
    'read access dialog shows ID, PIN and a reader-only QR on phone and desktop',
    (tester) async {
      final published = (await tester.runAsync(
        () => repository.publish(team),
      ))!;
      await tester.runAsync(() async {
        server.readPIN = '00123456';
        await keys.write(published.keyName('read'), server.readPIN!);
      });
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final width in [320.0, 900.0]) {
        await tester.binding.setSurfaceSize(Size(width, 800));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: TeamSharingPage(database: database, repository: repository),
          ),
        );
        await tester.pumpAndSettle();
        final readAction = find.byKey(
          ValueKey('show-read-access-${published.recordKey}'),
        );
        final writeAction = find.byKey(
          ValueKey('show-write-access-${published.recordKey}'),
        );
        final menuAction = find.byTooltip('Team-Aktionen');
        expect(tester.widget(readAction), isA<IconButton>());
        expect(tester.widget(writeAction), isA<IconButton>());
        expect(find.text('Lesezugriff anzeigen'), findsNothing);
        expect(find.text('Schreibzugriff anzeigen'), findsNothing);
        expect(
          tester.getRect(readAction).right,
          lessThanOrEqualTo(tester.getRect(writeAction).left),
        );
        expect(
          tester.getRect(writeAction).right,
          lessThanOrEqualTo(tester.getRect(menuAction).left),
        );
        expect(
          tester.getCenter(readAction).dy,
          tester.getCenter(menuAction).dy,
        );
        await tester.tap(find.byTooltip('Team-Aktionen'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lesezugang anzeigen'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<SelectableText>(
                find.byKey(const ValueKey('team-access-id')),
              )
              .data,
          teamIdAlias(published.id)
              .replaceAllMapped(RegExp(r'.{1,4}'), (match) => '${match[0]} ')
              .trim(),
        );
        expect(
          tester
              .widget<SelectableText>(
                find.byKey(const ValueKey('team-access-read-pin')),
              )
              .data,
          '001 234 56',
        );
        final qr = tester.widget<QrImageView>(
          find.byKey(const ValueKey('team-access-qr')),
        );
        final expectedAccess = (await tester.runAsync(
          () => repository.accessBackup(published),
        ))!;
        final invitation = jsonDecode(expectedAccess) as Map<String, dynamic>;
        expect(invitation['id'], teamIdAlias(published.id));
        expect(invitation['readPin'], server.readPIN);
        expect(invitation['server'], settings.serverUrl);
        expect(invitation.containsKey('writeKey'), isFalse);
        expect(expectedAccess.contains(server.writeKey!), isFalse);
        final painter = tester
            .widgetList<CustomPaint>(
              find.descendant(
                of: find.byKey(const ValueKey('team-access-qr')),
                matching: find.byType(CustomPaint),
              ),
            )
            .map((widget) => widget.painter)
            .whereType<QrPainter>()
            .single;
        final rendered = (await tester.runAsync(() async {
          final actual = await painter.toImageData(256);
          final expected = await QrPainter(
            data: expectedAccess,
            version: QrVersions.auto,
            gapless: qr.gapless,
            errorCorrectionLevel: qr.errorCorrectionLevel,
          ).toImageData(256);
          return (actual!.buffer.asUint8List(), expected!.buffer.asUint8List());
        }))!;
        expect(rendered.$1, orderedEquals(rendered.$2));
        expect(qr.backgroundColor, Colors.white);
        final originalSize = tester.getSize(
          find.byKey(const ValueKey('team-access-qr')),
        );
        await tester.tap(find.byKey(const ValueKey('team-access-qr')));
        await tester.pumpAndSettle();
        final fullscreen = find.byKey(
          const ValueKey('team-access-qr-fullscreen'),
        );
        expect(fullscreen, findsOneWidget);
        final fullscreenQr = tester.widget<QrImageView>(fullscreen);
        await expectQrData(tester, fullscreen, expectedAccess);
        expect(fullscreenQr.backgroundColor, Colors.white);
        expect(tester.getSize(fullscreen).width, greaterThan(originalSize.width));
        expect(
          tester
              .widget<Scaffold>(
                find.byKey(const ValueKey('team-access-qr-fullscreen-page')),
              )
              .backgroundColor,
          Colors.black,
        );
        await tester.tap(fullscreen);
        await tester.pumpAndSettle();
        expect(fullscreen, findsNothing);
        expect(find.byKey(const ValueKey('team-access-qr')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Schließen'));
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'Android fullscreen QR restores system UI when closed',
    (tester) async {
      final published = (await tester.runAsync(
        () => repository.publish(team),
      ))!;
      final modes = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          modes.add(call.arguments as String);
        }
        return null;
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: TeamSharingPage(database: database, repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey('show-read-access-${published.recordKey}')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('team-access-qr')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('team-access-qr')));
      await tester.pumpAndSettle();
      expect(modes.last, 'SystemUiMode.immersiveSticky');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(modes.last, 'SystemUiMode.edgeToEdge');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'subscriptions appear beside local teams and update live without merging IDs',
    (tester) async {
      final prepared = await tester.runAsync(() async {
        final published = await repository.publish(team);
        final readerDatabase = await databaseFactoryMemory.openDatabase(
          'main-team-list-reader',
        );
        await TeamsRepository(
          readerDatabase,
        ).save([team.copyWith(name: 'Mein lokales Team')]);
        final reader = TeamSharingRepository(
          readerDatabase,
          settings: settings,
          keyStore: MemoryTeamKeys(),
          client: server,
        );
        final subscribed = await reader.subscribe(
          published.id,
          server.readPIN!,
        );
        return (readerDatabase, reader, subscribed);
      });
      final (readerDatabase, reader, subscribed) = prepared!;
      addTearDown(readerDatabase.close);
      await tester.pumpWidget(
        MaterialApp(home: TeamsPage(database: readerDatabase)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mein lokales Team'), findsOneWidget);
      expect(find.text('Lokales Team'), findsOneWidget);
      expect(find.text('Noch keine Teams angelegt.'), findsNothing);
      expect(
        find.byTooltip('Schreibgeschütztes Cloud-Abonnement'),
        findsOneWidget,
      );
      await tester.tap(find.text('Lokales Team'));
      await tester.pumpAndSettle();
      expect(find.byType(SharedTeamPage), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Team löschen'), findsNothing);
      await tester.tap(find.byIcon(Icons.arrow_back).first);
      await tester.pumpAndSettle();
      final updated = (await tester.runAsync(() async {
        final observed = TeamSharingRepository.watchCache(readerDatabase)
            .firstWhere(
              (entries) => entries.any(
                (entry) => entry.name == 'Aktualisiertes Abonnement',
              ),
            )
            .timeout(const Duration(seconds: 5));
        await repository.publish(
          team.copyWith(name: 'Aktualisiertes Abonnement'),
        );
        final refreshed = await reader.refresh(subscribed);
        await observed;
        return refreshed;
      }))!;
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(find.text('Aktualisiertes Abonnement'), findsOneWidget);
      expect(find.text('Mein lokales Team'), findsOneWidget);
      await tester.runAsync(() async {
        final observed = TeamSharingRepository.watchCache(readerDatabase)
            .firstWhere((entries) => entries.isEmpty)
            .timeout(const Duration(seconds: 5));
        await reader.remove(updated);
        await observed;
      });
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(find.text('Aktualisiertes Abonnement'), findsNothing);
      expect(find.text('Mein lokales Team'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('subscriber can create and reopen a local team', (tester) async {
    final prepared = await tester.runAsync(() async {
      final published = await repository.publish(team);
      final readerDatabase = await databaseFactoryMemory.openDatabase(
        'subscriber-local-team',
      );
      final reader = TeamSharingRepository(
        readerDatabase,
        settings: settings,
        keyStore: MemoryTeamKeys(),
        client: server,
      );
      await reader.subscribe(published.id, server.readPIN!);
      return readerDatabase;
    });
    final readerDatabase = prepared!;
    addTearDown(readerDatabase.close);

    await tester.pumpWidget(
      MaterialApp(home: TeamsPage(database: readerDatabase)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-team-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('team-name-input')),
      'Lokales Neues Team',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back).first);
    await tester.pumpAndSettle();

    expect(find.text('Lokales Neues Team'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'QR input fills the link dialog but subscribes only after confirmation',
    (tester) async {
      final prepared = await tester.runAsync(() async {
        final published = await repository.publish(team);
        final access = await repository.accessBackup(published);
        final readerDatabase = await databaseFactoryMemory.openDatabase(
          'qr-link-reader',
        );
        final reader = TeamSharingRepository(
          readerDatabase,
          settings: settings,
          keyStore: MemoryTeamKeys(),
          client: server,
        );
        return (published, access, readerDatabase, reader);
      });
      final (published, access, readerDatabase, reader) = prepared!;
      addTearDown(readerDatabase.close);
      await tester.pumpWidget(
        MaterialApp(
          home: TeamSharingPage(
            database: readerDatabase,
            repository: reader,
            qrReader: (_, __) async => access,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('subscribe-team')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('read-team-qr')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cloud-team-id')))
            .controller!
            .text,
        teamIdAlias(published.id),
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cloud-team-pin')))
            .controller!
            .text,
        server.readPIN,
      );
      expect(server.methods, ['POST']);
      await tester.tap(find.text('Abonnieren'));
      await tester.pumpAndSettle();
      expect(server.methods, ['POST', 'GET']);
      expect(find.text('Lokales Team'), findsOneWidget);
      expect(find.byTooltip('Lesezugriff anzeigen'), findsOneWidget);
      expect(find.byTooltip('Schreibzugriff anzeigen'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('QR for another server does not fill or submit team access', (
    tester,
  ) async {
    final code = jsonEncode({
      'type': 'volleyace-team-access',
      'version': 1,
      'server': 'https://other.example',
      'id': 'a' * 32,
      'readPin': '01234567',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: TeamSharingPage(
          database: database,
          repository: repository,
          qrReader: (_, __) async => code,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('subscribe-team')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('read-team-qr')));
    await tester.pumpAndSettle();
    expect(find.textContaining('anderen Server'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('cloud-team-id')))
          .controller!
          .text,
      isEmpty,
    );
    expect(server.methods, isEmpty);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'grouped manual ID and PIN with leading zeros can be used to subscribe',
    (tester) async {
      final prepared = await tester.runAsync(() async {
        final published = await repository.publish(team);
        server.readPIN = '00123456';
        final readerDatabase = await databaseFactoryMemory.openDatabase(
          'grouped-access-reader',
        );
        final reader = TeamSharingRepository(
          readerDatabase,
          settings: settings,
          keyStore: MemoryTeamKeys(),
          client: server,
        );
        return (published, readerDatabase, reader);
      });
      final (published, readerDatabase, reader) = prepared!;
      addTearDown(readerDatabase.close);
      await tester.pumpWidget(
        MaterialApp(
          home: TeamSharingPage(database: readerDatabase, repository: reader),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('subscribe-team')));
      await tester.pumpAndSettle();
      final groupedId = teamIdAlias(published.id)
          .toUpperCase()
          .replaceAllMapped(RegExp(r'.{1,4}'), (match) => '${match[0]}-');
      await tester.enterText(
        find.byKey(const ValueKey('cloud-team-id')),
        groupedId.substring(0, groupedId.length - 1),
      );
      await tester.enterText(
        find.byKey(const ValueKey('cloud-team-pin')),
        '001 234 56',
      );
      await tester.tap(find.text('Abonnieren'));
      await tester.pumpAndSettle();
      expect(find.text('Lokales Team'), findsOneWidget);
      expect((await tester.runAsync(reader.load))!.single.id, published.id);
      expect(server.readPIN, '00123456');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'subscription errors retain input and permit a successful retry',
    (tester) async {
      final prepared = await tester.runAsync(() async {
        final published = await repository.publish(team);
        server.readPIN = '00123456';
        final readerDatabase = await databaseFactoryMemory.openDatabase(
          'retry-access-reader',
        );
        final reader = TeamSharingRepository(
          readerDatabase,
          settings: settings,
          keyStore: MemoryTeamKeys(),
          client: server,
        );
        return (published, readerDatabase, reader);
      });
      final (published, readerDatabase, reader) = prepared!;
      addTearDown(readerDatabase.close);
      await tester.pumpWidget(
        MaterialApp(
          home: TeamSharingPage(database: readerDatabase, repository: reader),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('subscribe-team')));
      await tester.pumpAndSettle();

      final idField = find.byKey(const ValueKey('cloud-team-id'));
      final pinField = find.byKey(const ValueKey('cloud-team-pin'));
      final groupedId = teamIdAlias(published.id)
          .toUpperCase()
          .replaceAllMapped(RegExp(r'.{1,4}'), (match) => '${match[0]}-');
      final enteredId = groupedId.substring(0, groupedId.length - 1);
      const wrongPin = '001 234 57';
      await tester.enterText(idField, enteredId);
      await tester.enterText(pinField, wrongPin);
      final stored = server.stored;
      server.stored = null;
      server.teamGetGate = Completer<void>();
      await tester.tap(find.text('Abonnieren'));
      await tester.pump();

      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Abonnieren'),
            )
            .onPressed,
        isNull,
      );
      expect(tester.widget<TextField>(idField).enabled, isFalse);
      expect(tester.widget<TextField>(pinField).enabled, isFalse);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Abbrechen'))
            .onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(idField, findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pump();
      expect(idField, findsOneWidget);
      expect(server.methods, ['POST', 'GET']);

      server.teamGetGate!.complete();
      server.teamGetGate = null;
      await tester.pumpAndSettle();
      expect(find.text('Fehlt'), findsOneWidget);
      expect(tester.widget<TextField>(idField).controller!.text, enteredId);
      expect(tester.widget<TextField>(pinField).controller!.text, wrongPin);

      server.stored = stored;
      await tester.tap(find.text('Abonnieren'));
      await tester.pumpAndSettle();
      expect(find.text('Verboten'), findsOneWidget);
      expect(tester.widget<TextField>(idField).controller!.text, enteredId);
      expect(tester.widget<TextField>(pinField).controller!.text, wrongPin);

      await tester.enterText(pinField, '001 234 56');
      await tester.tap(find.text('Abonnieren'));
      await tester.pumpAndSettle();
      expect(idField, findsNothing);
      expect(find.text('Lokales Team'), findsOneWidget);
      expect((await tester.runAsync(reader.load))!.single.id, published.id);
      expect(server.methods, ['POST', 'GET', 'GET', 'GET']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('subscription completion does not close a newer route', (
    tester,
  ) async {
    final prepared = await tester.runAsync(() async {
      final published = await repository.publish(team);
      final readerDatabase = await databaseFactoryMemory.openDatabase(
        'subscription-route-reader',
      );
      final reader = TeamSharingRepository(
        readerDatabase,
        settings: settings,
        keyStore: MemoryTeamKeys(),
        client: server,
      );
      return (published, readerDatabase, reader);
    });
    final (published, readerDatabase, reader) = prepared!;
    addTearDown(readerDatabase.close);
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: TeamSharingPage(database: readerDatabase, repository: reader),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('subscribe-team')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('cloud-team-id')),
      teamIdAlias(published.id),
    );
    await tester.enterText(
      find.byKey(const ValueKey('cloud-team-pin')),
      server.readPIN!,
    );
    server.teamGetGate = Completer<void>();
    await tester.tap(find.text('Abonnieren'));
    await tester.pump();

    navigatorKey.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) => const Scaffold(body: Text('Andere Ansicht')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    server.teamGetGate!.complete();
    server.teamGetGate = null;
    await tester.pumpAndSettle();
    expect(find.text('Andere Ansicht'), findsOneWidget);
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cloud-team-id')), findsNothing);
    expect(find.text('Lokales Team'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('published team cards expose read and write access directly', (
    tester,
  ) async {
    final published = (await tester.runAsync(() => repository.publish(team)))!;
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final width in [320.0, 900.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpWidget(
        MaterialApp(
          home: TeamSharingPage(database: database, repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      final readButton = tester.widget<IconButton>(
        find.byKey(ValueKey('show-read-access-${published.recordKey}')),
      );
      expect((readButton.icon as Icon).icon, CupertinoIcons.eyeglasses);
      final writeButton = tester.widget<IconButton>(
        find.byKey(ValueKey('show-write-access-${published.recordKey}')),
      );
      expect((writeButton.icon as Icon).icon, Icons.edit_outlined);
      await tester.tap(
        find.byKey(ValueKey('show-read-access-${published.recordKey}')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('team-access-qr')), findsOneWidget);
      await tester.tap(find.text('Schließen'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey('show-write-access-${published.recordKey}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Schreibzugang sichern'), findsOneWidget);
      expect(find.byKey(const ValueKey('team-access-qr')), findsOneWidget);
      final writeAccess = (await tester.runAsync(
        () => repository.accessBackup(published, includeWriteKey: true),
      ))!;
      await tester.ensureVisible(find.byKey(const ValueKey('team-access-qr')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('team-access-qr')));
      await tester.pumpAndSettle();
      await expectQrData(
        tester,
        find.byKey(const ValueKey('team-access-qr-fullscreen')),
        writeAccess,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('team-access-qr')), findsOneWidget);
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const ValueKey('team-access-write-key')),
            )
            .data,
        server.writeKey!
            .replaceAllMapped(RegExp(r'.{1,4}'), (match) => '${match[0]} ')
            .trim(),
      );
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const ValueKey('team-access-id')),
            )
            .data,
        teamIdAlias(
          published.id,
        ).replaceAllMapped(RegExp(r'.{1,4}'), (match) => '${match[0]} ').trim(),
      );
      final backups = tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((widget) => widget.data)
          .whereType<String>();
      expect(
        backups.any((value) => value.replaceAll(' ', '') == server.writeKey),
        isTrue,
      );
      expect(tester.takeException(), isNull);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Schließen'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('home Cloud entry opens shared team management', (tester) async {
    final controller = SettingsController(SettingsRepository(database));
    await tester.runAsync(controller.load);
    addTearDown(controller.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final width in [320.0, 900.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpWidget(
        VolleyAceApp(settingsController: controller, database: database),
      );
      await tester.pumpAndSettle();
      final cloud = find.byKey(const ValueKey('main-header-cloud'));
      expect(cloud.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Cloud'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(cloud);
      await tester.pumpAndSettle();
      expect(find.byType(TeamSharingPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  test('QR image decoder reads a rendered invitation locally', () async {
    final published = await repository.publish(team);
    final access = await repository.accessBackup(published);
    final rendered = (await QrPainter(
      data: access,
      version: QrVersions.auto,
    ).toImageData(512))!;
    final qrImage = image.decodePng(rendered.buffer.asUint8List())!;
    final canvas = image.Image(width: 640, height: 640);
    image.fill(canvas, color: image.ColorRgb8(255, 255, 255));
    image.compositeImage(canvas, qrImage, dstX: 64, dstY: 64);
    final decoded = TeamQrInput.decodeImage(image.encodePng(canvas));
    final invitation = TeamReadAccess.parse(
      decoded,
      serverUrl: settings.serverUrl,
    );
    expect(invitation.id, teamIdAlias(published.id));
    expect(invitation.pin, server.readPIN);
  });

  test('Linux camera luminance decoder reads a rendered invitation', () async {
    final published = await repository.publish(team);
    final access = await repository.accessBackup(published);
    final rendered = (await QrPainter(
      data: access,
      version: QrVersions.auto,
    ).toImageData(512))!;
    final qrImage = image.decodePng(rendered.buffer.asUint8List())!;
    final canvas = image.Image(width: 640, height: 640);
    image.fill(canvas, color: image.ColorRgb8(255, 255, 255));
    image.compositeImage(canvas, qrImage, dstX: 64, dstY: 64);
    final luminance = Uint8List(640 * 640);
    for (var y = 0; y < 640; y++) {
      for (var x = 0; x < 640; x++) {
        luminance[y * 640 + x] = canvas.getPixel(x, y).r.toInt();
      }
    }

    final decoded = TeamQrInput.decodeLuminance(luminance, 640, 640, 640);
    final invitation = TeamReadAccess.parse(
      decoded,
      serverUrl: settings.serverUrl,
    );
    expect(invitation.id, teamIdAlias(published.id));
    expect(invitation.pin, server.readPIN);
  });

  test('Linux camera decodes a low-contrast phone display', () async {
    final published = await repository.publish(team);
    final access = await repository.accessBackup(published);
    final rendered = (await QrPainter(
      data: access,
      version: QrVersions.auto,
    ).toImageData(320))!;
    final qrImage = image.decodePng(rendered.buffer.asUint8List())!;
    final canvas = image.Image(width: 640, height: 480);
    image.fill(canvas, color: image.ColorRgb8(0, 0, 0));
    image.fillRect(
      canvas,
      x1: 140,
      y1: 40,
      x2: 499,
      y2: 399,
      color: image.ColorRgb8(255, 255, 255),
    );
    image.compositeImage(canvas, qrImage, dstX: 160, dstY: 60);
    final luminance = Uint8List(656 * 480);
    for (var y = 0; y < 480; y++) {
      for (var x = 0; x < 640; x++) {
        luminance[y * 656 + x] = canvas.getPixel(x, y).r < 128 ? 100 : 120;
      }
    }
    luminance[0] = 0;
    luminance[1] = 255;

    expect(TeamQrInput.decodeLuminance(luminance, 640, 480, 656), access);
  });

  test('Linux camera reports when no QR code is present', () {
    final luminance = Uint8List.fromList(
      List.generate(100 * 100, (index) => index.isEven ? 100 : 120),
    );
    expect(
      () => TeamQrInput.decodeLuminance(luminance, 100, 100, 100),
      throwsFormatException,
    );
  });

  test('Linux exposes live camera scanning', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    expect(TeamQrInput.supportsCamera, isTrue);
  });

  test('QR image decoder rejects invalid images', () {
    expect(
      () => TeamQrInput.decodeImage(
        image.encodePng(image.Image(width: 40, height: 40)),
      ),
      throwsFormatException,
    );
  });

  test('QR linking rejects writer credentials and malformed access', () {
    final access = {
      'type': 'volleyace-team-access',
      'version': 1,
      'server': settings.serverUrl,
      'id': 'a' * 32,
      'readPin': '01234567',
    };
    expect(
      TeamReadAccess.parse(
        jsonEncode(access),
        serverUrl: settings.serverUrl,
      ).pin,
      '01234567',
    );
    for (final modification in [
      {'writeKey': 'private'},
      {'id': '../invalid'},
      {'readPin': '123'},
      {'version': 2},
    ]) {
      expect(
        () => TeamReadAccess.parse(
          jsonEncode({...access, ...modification}),
          serverUrl: settings.serverUrl,
        ),
        throwsFormatException,
      );
    }
  });

  test(
    'subscription projects a complete team stand into normal stores and locks it',
    () async {
      final readerDatabase = await databaseFactoryMemory.openDatabase(
        'normal-subscription-projection',
      );
      addTearDown(readerDatabase.close);
      final reader = TeamSharingRepository(
        readerDatabase,
        settings: settings,
        keyStore: MemoryTeamKeys(),
        client: server,
      );
      server.readPIN = '12345678';
      server.stored = {
        'id': 'b' * 32,
        'revision': 1,
        'updatedAt': '2026-12-12T12:00:00Z',
        'payload': {
          'type': 'team-publication',
          'formatVersion': 1,
          'teams': [
            {
              'id': 1,
              'name': 'Abonniertes Team',
              'players': [
                {
                  'id': 11,
                  'name': 'Amina',
                  'number': 7,
                  'personId': 21,
                  'birthDateMillis': null,
                  'position': 'Zuspiel',
                  'profile': '',
                },
              ],
              'coaches': [],
            },
          ],
          'team': {
            'id': 1,
            'name': 'Abonniertes Team',
            'players': [
              {
                'id': 11,
                'name': 'Amina',
                'number': 7,
                'personId': 21,
                'birthDateMillis': null,
                'position': 'Zuspiel',
                'profile': '',
              },
            ],
            'coaches': [],
          },
          'people': {
            'people': [
              {
                'id': 21,
                'memberNumber': 21,
                'name': 'Amina',
                'isPlayer': true,
                'isCoach': false,
                'globalId': {
                  'serverId': MemoryTeamServer.serverID,
                  'value': 'A',
                },
              },
            ],
          },
          'matchStats': {
            'matches': [
              {
                'id': 31,
                'createdAtMillis': 1000,
                'location': 'Halle',
                'opponentTeam': 'Gegner',
                'matchDateTimeMillis': 2000,
                'matchTag': '',
                'matchType': 'Liga',
                'teamId': 1,
                'coaches': [],
                'players': [
                  {
                    'id': 41,
                    'name': 'Amina',
                    'number': 7,
                    'teamPlayerId': 11,
                    'sourceTeamId': 1,
                  },
                ],
                'events': [],
              },
            ],
          },
          'training': {
            'sessions': [
              {
                'id': 51,
                'name': 'Training',
                'teamId': 1,
                'teamIds': [1],
                'dateMillis': 3000,
                'location': 'Halle',
                'duration': '90',
                'description': '',
                'exercises': [],
                'attendance': {},
                'comments': {},
                'guests': [],
              },
            ],
          },
          'trainingPlans': {
            'plans': [
              {
                'id': 61,
                'topic': 'Plan',
                'duration': '',
                'description': '',
                'exercises': [],
              },
            ],
          },
          'trainingExercises': {
            'exercises': [
              {
                'id': 71,
                'title': 'Aufschlag',
                'type': 'Technik',
                'goal': '',
                'duration': '',
                'description': '',
                'status': '',
              },
            ],
          },
        },
      };
      final subscribed = await reader.subscribe('b' * 32, '12345678');

      final projection = await StoreRef<String, Map<String, dynamic>>(
        'cloud_projections',
      ).find(readerDatabase);
      expect(projection, isNotEmpty);
      final rawTeams = await StoreRef<String, Map<String, dynamic>>(
        'teams',
      ).record('all').get(readerDatabase);
      expect(rawTeams, isNotNull);
      expect(
        rawTeams!['teams'],
        isA<List>().having((value) => value, 'length', hasLength(1)),
      );
      final teams = await TeamsRepository(readerDatabase).load();
      final people = await PeopleRepository(readerDatabase).load();
      final matches = (await MatchStatsRepository(
        readerDatabase,
      ).load()).matches;
      final training = await TrainingRepository(readerDatabase).load();
      final plansData = await StoreRef<String, Map<String, dynamic>>(
        'training_plans',
      ).record('plans').get(readerDatabase);
      final exercisesData = await StoreRef<String, Map<String, dynamic>>(
        'training_exercises',
      ).record('exercises').get(readerDatabase);

      expect(teams.map((team) => team.name), contains('Abonniertes Team'));
      expect(people.map((person) => person.name), contains('Amina'));
      expect(matches.map((match) => match.opponentTeam), contains('Gegner'));
      expect(training.map((session) => session.name), contains('Training'));
      expect((plansData!['plans'] as List), hasLength(1));
      expect((exercisesData!['exercises'] as List), hasLength(1));

      server.stored = {...server.stored!, 'revision': 2};
      final refreshed = await reader.refresh(subscribed);
      expect((await TrainingRepository(readerDatabase).load()), hasLength(1));
      expect(((await StoreRef<String, Map<String, dynamic>>('training_plans')
          .record('plans').get(readerDatabase))!['plans'] as List), hasLength(1));
      expect(((await StoreRef<String, Map<String, dynamic>>('training_exercises')
          .record('exercises').get(readerDatabase))!['exercises'] as List), hasLength(1));

      await expectLater(
        TeamsRepository(readerDatabase).save(teams),
        throwsA(isA<CloudReadonlyException>()),
      );
      await expectLater(
        PeopleRepository(readerDatabase).save(people),
        throwsA(isA<CloudReadonlyException>()),
      );
      await expectLater(
        MatchStatsRepository(
          readerDatabase,
        ).save(MatchStatsState(matches: matches)),
        throwsA(isA<CloudReadonlyException>()),
      );
      await expectLater(
        TrainingRepository(readerDatabase).save(training),
        throwsA(isA<CloudReadonlyException>()),
      );
      final planId = ((plansData['plans'] as List).first as Map)['id'] as int;
      final exerciseId =
          ((exercisesData['exercises'] as List).first as Map)['id'] as int;
      await expectLater(
        CloudReadonlyGuard.assertEditable(readerDatabase, 'plans', planId),
        throwsA(isA<CloudReadonlyException>()),
      );
      await expectLater(
        CloudReadonlyGuard.assertEditable(
          readerDatabase,
          'exercises',
          exerciseId,
        ),
        throwsA(isA<CloudReadonlyException>()),
      );
      await reader.remove(refreshed);
      expect(
        (await TeamsRepository(readerDatabase).load()).map((team) => team.name),
        isNot(contains('Abonniertes Team')),
      );
      expect(
        (await PeopleRepository(
          readerDatabase,
        ).load()).map((person) => person.name),
        isNot(contains('Amina')),
      );
    },
  );

  test(
    'interrupted first upload retains keys and retries the same publication',
    () async {
      server.loseCreateResponse = true;
      await expectLater(
        repository.publish(team),
        throwsA(isA<ServerRequestException>()),
      );
      final draft = (await repository.load()).single;
      expect(draft.revision, 0);
      expect(keys.values, hasLength(2));
      final published = await repository.publish(team);
      expect(published.id, draft.id);
      expect(published.revision, 1);
      expect(server.methods, ['POST', 'POST']);
    },
  );

  test(
    'subscription stays separate and cannot publish over its cached team',
    () async {
      final published = await repository.publish(team);
      final readerDatabase = await databaseFactoryMemory.openDatabase(
        'sharing-reader',
      );
      addTearDown(readerDatabase.close);
      await TeamsRepository(
        readerDatabase,
      ).save([team.copyWith(name: 'Andere lokale Daten')]);
      final reader = TeamSharingRepository(
        readerDatabase,
        settings: settings,
        keyStore: MemoryTeamKeys(),
        client: server,
      );
      final subscribed = await reader.subscribe(published.id, server.readPIN!);
      expect(subscribed.owner, isFalse);
      expect(
        (await TeamsRepository(readerDatabase).load()).map((team) => team.name),
        contains('Andere lokale Daten'),
      );
      await expectLater(
        reader.publish(team, existing: subscribed),
        throwsA(isA<ServerRequestException>()),
      );
      final revision = (await reader.refresh(subscribed)).revision;
      expect(revision, 1);
      await reader.remove(subscribed);
      expect(server.stored, isNotNull);
      expect(await reader.load(), isEmpty);
    },
  );

  test('stale writer cannot silently replace a newer snapshot', () async {
    final published = await repository.publish(team);
    server.stored!['revision'] = 2;
    await expectLater(
      repository.publish(team, existing: published),
      throwsA(isA<ServerRequestException>()),
    );
    expect((await repository.load()).single.revision, 1);
    expect((await repository.refresh(published)).revision, 2);
  });

  test(
    'owner access backup can be restored without sending it to the database',
    () async {
      final published = await repository.publish(team);
      final backup = await repository.accessBackup(
        published,
        includeWriteKey: true,
      );
      final recoveryDatabase = await databaseFactoryMemory.openDatabase(
        'sharing-recovery',
      );
      addTearDown(recoveryDatabase.close);
      final recoveredKeys = MemoryTeamKeys();
      final recovery = TeamSharingRepository(
        recoveryDatabase,
        settings: settings,
        keyStore: recoveredKeys,
        client: server,
      );
      final restored = await recovery.restoreAccess(backup);
      expect(restored.id, published.id);
      expect(restored.owner, isTrue);
      expect(restored.localTeamId, isNull);
      expect(recoveredKeys.values, hasLength(2));
    },
  );

  test(
    'changing the configured server does not send its PIN to a previous server',
    () async {
      final published = await repository.publish(team);
      final changed = TeamSharingRepository(
        database,
        settings: settings.copyWith(serverUrl: 'https://other.example'),
        keyStore: keys,
        client: server,
      );
      final calls = server.methods.length;
      await expectLater(
        changed.refresh(published),
        throwsA(isA<ServerRequestException>()),
      );
      expect(server.methods.length, calls);
    },
  );
}
