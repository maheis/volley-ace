import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:volleyace/src/backup/app_backup_service.dart';
import 'package:volleyace/src/teams/teams_page.dart';

void main() {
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
