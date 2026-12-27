import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:volleyace/src/backup/app_backup_service.dart';
import 'package:volleyace/src/teams/teams_page.dart';
import 'package:volleyace/src/teams/players_page.dart';

void main() {
  testWidgets(
      'person directory displays and searches combined local and global IDs',
      (tester) async {
    final database =
        await databaseFactoryMemory.openDatabase('global-person-ui');
    addTearDown(database.close);
    await tester.runAsync(() => PeopleRepository(database).save(const [
          LocalPerson(
              id: 1, memberNumber: 77, name: 'Lokale Person', isPlayer: true),
          LocalPerson(
              id: 2,
              memberNumber: 88,
              name: 'Globale Person',
              isPlayer: true,
              globalId:
                  GlobalPersonId(serverId: 'server-instance-1', value: 'AB')),
        ]));
    await tester.pumpWidget(MaterialApp(home: PlayersPage(database: database)));
    await tester.pumpAndSettle();
    expect(find.textContaining('ID 1 · Lokal'), findsOneWidget);
    expect(find.textContaining('ID 2-AB'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('players-filter')), '2-ab');
    await tester.pumpAndSettle();
    expect(find.text('Lokale Person'), findsNothing);
    expect(find.text('Globale Person'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('players-filter')), 'AB');
    await tester.pumpAndSettle();
    expect(find.text('Lokale Person'), findsNothing);
    await tester.tap(find.text('Globale Person'));
    await tester.pumpAndSettle();
    expect(find.text('ID 2-AB'), findsOneWidget);
    expect(find.text('Server-ID: server-instance-1'), findsOneWidget);
    await tester.tap(find.byTooltip('Zurück zu Spielern'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('players-filter')), '1');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lokale Person'));
    await tester.pumpAndSettle();
    expect(find.text('ID 1'), findsOneWidget);
    expect(find.text('Nur lokal'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  test('legacy person keeps its numeric ID and has no global identity', () {
    final person = LocalPerson.fromJson({
      'id': 42,
      'memberNumber': 7,
      'name': 'Alex',
    });
    expect(person.id, 42);
    expect(person.globalId, isNull);
    expect(person.toJson().containsKey('globalId'), isFalse);
  });

  test('invalid global identities are rejected instead of silently lost', () {
    for (final value in [
      {'serverId': '', 'value': 'A'},
      {'serverId': 'server', 'value': 'a'},
      {'serverId': 'server', 'value': '123'},
      {'value': 'A'},
      'A',
    ]) {
      expect(() => LocalPerson.fromJson({'id': 1, 'globalId': value}),
          throwsFormatException);
    }
    expect(() => LocalPerson.fromJson({'id': 1, 'registrationId': 'invalid'}),
        throwsFormatException);
  });

  test('server-scoped identity survives edits, storage and full export',
      () async {
    final database = await databaseFactoryMemory.openDatabase('global-person');
    addTearDown(database.close);
    final repository = PeopleRepository(database);
    const identity = GlobalPersonId(serverId: 'server-instance-1', value: 'AA');
    final created = await repository.savePlayer(const LocalPerson(
      id: 0,
      memberNumber: 0,
      name: 'Alex',
      globalId: identity,
    ));
    expect(created.id, greaterThan(0));
    await repository.savePerson(created.copyWith(displayName: 'Alex B.'));
    final loaded = (await repository.load()).single;
    expect(loaded.id, created.id);
    expect(loaded.globalId?.serverId, 'server-instance-1');
    expect(loaded.globalId?.value, 'AA');
    final backup = await AppBackupService.buildFullBackup(database);
    final people = (backup['people'] as Map)['people'] as List;
    expect((people.single as Map)['globalId'],
        {'serverId': 'server-instance-1', 'value': 'AA'});
    expect(loaded.copyWith(clearGlobalId: true).globalId, isNull);
  });
}
