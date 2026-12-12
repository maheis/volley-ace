import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:volleyace/src/app.dart';
import 'package:volleyace/src/analytics/match_stats_page.dart';
import 'package:volleyace/src/backup/app_backup_service.dart';
import 'package:volleyace/src/scoreboard/rotation_state.dart';
import 'package:volleyace/src/settings/settings_controller.dart';
import 'package:volleyace/src/settings/settings_repository.dart';
import 'package:volleyace/src/teams/players_page.dart';
import 'package:volleyace/src/teams/teams_page.dart';
import 'package:volleyace/src/training/training_page.dart';

void main() {
  testWidgets('main menu opens the player directory', (tester) async {
    final database = await databaseFactoryMemory.openDatabase('players-menu');
    addTearDown(database.close);
    final settings = SettingsController(SettingsRepository(database));
    await tester.runAsync(settings.load);
    await tester.pumpWidget(VolleyAceApp(
      settingsController: settings,
      database: database,
    ));
    await tester.pumpAndSettle();
    final entry = find.byKey(const ValueKey('main-menu-players'));
    await tester.scrollUntilVisible(entry, 300);
    expect(
        find.text('Personen und Teamzugehörigkeit verwalten.'), findsOneWidget);
    final teamsEntry = find.widgetWithText(ListTile, 'Teams');
    expect(tester.getTopLeft(entry).dy,
        lessThan(tester.getTopLeft(teamsEntry).dy));
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('Spieler / Trainer'), findsOneWidget);
    expect(find.byKey(const ValueKey('players-filter')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  Team team(int id, {String name = 'Ada', int? personId}) => Team(
        id: id,
        name: 'Team $id',
        players: [
          TeamPlayer(
            id: id + 10,
            name: name,
            number: id + 3,
            birthDate: DateTime(2000, 5, 6),
            position: 'Position $id',
            profile: 'Profil $id',
            personId: personId,
          ),
        ],
        coaches: const [],
      );

  test('directory migrates existing players and retains team-specific fields',
      () async {
    final database = await databaseFactoryMemory.openDatabase('directory');
    addTearDown(database.close);
    await TeamsRepository(database).save([team(1), team(2)]);
    final repository = PeopleRepository(database);
    final directory = await repository.loadDirectory();
    expect(directory.people, hasLength(1));
    final person = directory.people.single;
    expect(person.isPlayer, isTrue);
    expect(person.birthDate, DateTime(2000, 5, 6));
    for (final linked in directory.teams) {
      expect(linked.players.single.personId, person.id);
      expect(linked.players.single.number, linked.id + 3);
      expect(linked.players.single.position, 'Position ${linked.id}');
    }
    expect((await repository.loadDirectory()).people, hasLength(1));
  });

  test('central edits update all teams without changing membership details',
      () async {
    final database = await databaseFactoryMemory.openDatabase('player-edits');
    addTearDown(database.close);
    await TeamsRepository(database).save([team(1), team(2)]);
    final repository = PeopleRepository(database);
    final directory = await repository.loadDirectory();
    await repository.savePlayer(directory.people.single.copyWith(
      name: 'Ada Neu',
      birthDate: DateTime(2001, 2, 3),
    ));
    for (final linked in await TeamsRepository(database).load()) {
      final player = linked.players.single;
      expect(player.name, 'Ada Neu');
      expect(player.birthDate, DateTime(2001, 2, 3));
      expect(player.number, linked.id + 3);
      expect(player.position, 'Position ${linked.id}');
      expect(player.profile, 'Profil ${linked.id}');
    }
    await repository.savePlayer((await repository.load()).single.copyWith(
          clearBirthDate: true,
        ));
    expect(
        (await TeamsRepository(database).load()).first.players.single.birthDate,
        isNull);
  });

  test('display names preserve originals and update linked records', () async {
    final database = await databaseFactoryMemory.openDatabase('display-names');
    addTearDown(database.close);
    final sourceTeam = Team(
      id: 1,
      name: 'U18 Nord',
      players: [
        TeamPlayer(
          id: 11,
          name: 'Ada Original',
          number: 7,
          birthDate: null,
          position: 'Zuspiel',
          profile: '',
        ),
      ],
      coaches: [
        const TeamCoach(
          id: 3,
          name: 'Coach Original',
          profile: 'Mannschaftsprofil',
          birthDate: null,
          position: 'Trainerin',
        ),
      ],
    );
    await TeamsRepository(database).save([sourceTeam]);
    final peopleRepository = PeopleRepository(database);
    final directory = await peopleRepository.loadDirectory();
    expect(directory.people, hasLength(2));
    final player = directory.people.singleWhere((person) => person.isPlayer);
    final coach = directory.people.singleWhere((person) => person.isCoach);
    final alias = player.copyWith(displayName: 'Ada Zuspiel');
    await peopleRepository.savePerson(alias);
    await peopleRepository.savePerson(
      coach.copyWith(displayName: 'Coach Mara'),
    );

    final storedPeople = await peopleRepository.load();
    final savedPlayer =
        storedPeople.singleWhere((person) => person.id == player.id);
    final savedCoach =
        storedPeople.singleWhere((person) => person.id == coach.id);
    expect(savedPlayer.name, 'Ada Original');
    expect(savedPlayer.displayName, 'Ada Zuspiel');
    expect(savedPlayer.visibleName, 'Ada Zuspiel');
    final restoredPerson = LocalPerson.fromJson(savedPlayer.toJson());
    expect(restoredPerson.name, 'Ada Original');
    expect(restoredPerson.visibleName, 'Ada Zuspiel');
    expect(savedCoach.name, 'Coach Original');
    expect(savedCoach.visibleName, 'Coach Mara');
    final linkedTeam = (await TeamsRepository(database).load()).single;
    final bundle = await AppBackupService.buildTeamBundle(database, linkedTeam);
    final bundledPeople = ((bundle['people'] as Map)['people'] as List)
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList();
    final bundledPlayer = bundledPeople.singleWhere(
      (entry) => entry['id'] == player.id,
    );
    expect(bundledPlayer['name'], 'Ada Original');
    expect(bundledPlayer['displayName'], 'Ada Zuspiel');
    expect(linkedTeam.players.single.name, 'Ada Zuspiel');
    expect(linkedTeam.coaches.single.name, 'Coach Mara');
    expect(linkedTeam.players.single.position, 'Zuspiel');
    expect(linkedTeam.coaches.single.profile, 'Mannschaftsprofil');

    final rotationSnapshot = ScoreboardRotationState(
      league: 'U18',
      left: RotationTeamState(
        name: sourceTeam.name,
        sourceTeamId: sourceTeam.id,
        players: const [
          RotationPlayer(
            id: 'match-11',
            name: 'Ada Original',
            number: 7,
          ),
        ],
        positions: const ['match-11'],
      ),
      right: const RotationTeamState(),
      servingSide: 0,
    );
    final scoreboardStore =
        StoreRef<String, Map<String, dynamic>>('scoreboard');
    await scoreboardStore.record('current').put(database, {
      'rotationState': rotationSnapshot.toJson(),
    });
    await scoreboardStore.record('snapshots').put(database, {
      'items': [
        {
          'id': 'snapshot-1',
          'name': 'Endstand',
          'savedAtMillis': 1,
          'state': {'rotationState': rotationSnapshot.toJson()},
        },
      ],
    });

    await MatchStatsRepository(database).save(MatchStatsState(matches: [
      MatchGame(
        id: 1,
        createdAt: DateTime(2026, 11, 1),
        location: 'Halle',
        opponentTeam: 'Team Rot',
        matchDateTime: DateTime(2026, 11, 1),
        matchTag: '',
        matchType: 'Liga',
        rotationSetup: rotationSnapshot,
        coaches: [MatchCoach(id: 3, name: coach.name)],
        players: [
          MatchPlayer(
            id: 1,
            name: player.name,
            number: 7,
            teamPlayerId: 11,
            sourceTeamId: sourceTeam.id,
          ),
        ],
        events: [
          MatchEvent(
            id: 1,
            playerId: 1,
            playerIds: const [1],
            playerName: player.name,
            playerNumber: 7,
            kind: 'point',
            category: 'Angriff',
            occurredAt: DateTime(2026, 11, 1),
          ),
        ],
      ),
    ]));
    await TrainingRepository(database).save([
      TrainingSession(
        id: 1,
        name: 'Training',
        teamId: sourceTeam.id,
        teamIds: [sourceTeam.id],
        date: DateTime(2026, 11, 2),
        location: 'Halle',
        duration: '90',
        description: '',
        exercises: const [],
        attendance: const {'player:11': TrainingAttendance.participating},
        comments: const {},
        guests: [player.name],
      ),
    ]);
    await peopleRepository.savePerson(
      savedCoach.copyWith(displayName: 'Coach Mara'),
    );
    await peopleRepository.savePerson(savedPlayer.copyWith(
      displayName: 'Ada Zuspielerin',
    ));

    final updatedMatch =
        (await MatchStatsRepository(database).load()).matches.single;
    expect(updatedMatch.players.single.name, 'Ada Zuspielerin');
    expect(updatedMatch.events.single.playerName, 'Ada Zuspielerin');
    expect(updatedMatch.coaches.single.name, 'Coach Mara');
    expect(updatedMatch.rotationSetup!.left.players.single.name,
        'Ada Zuspielerin');
    final currentScoreboard =
        await scoreboardStore.record('current').get(database);
    final currentRotation = ScoreboardRotationState.fromJson(
      currentScoreboard?['rotationState'],
    );
    expect(currentRotation!.left.players.single.name, 'Ada Zuspielerin');
    final savedSnapshots =
        await scoreboardStore.record('snapshots').get(database);
    final savedRotation = ScoreboardRotationState.fromJson(
      (savedSnapshots!['items'] as List).single['state']['rotationState'],
    );
    expect(savedRotation!.left.players.single.name, 'Ada Zuspielerin');
    final updatedSession = (await TrainingRepository(database).load()).single;
    expect(updatedSession.guests, ['Ada Zuspielerin']);
    expect(updatedSession.attendance, {
      'player:11': TrainingAttendance.participating,
    });
  });

  test('unlinked players remain in the directory and receive unique IDs',
      () async {
    final database = await databaseFactoryMemory.openDatabase('unlinked');
    addTearDown(database.close);
    final repository = PeopleRepository(database);
    for (final name in ['Ada', 'Berta']) {
      await repository.savePlayer(
        LocalPerson(id: 0, memberNumber: 0, name: name),
      );
    }
    final directory = await repository.loadDirectory();
    expect(directory.teams, isEmpty);
    expect(directory.people.map((person) => person.id), [1, 2]);
    expect(directory.people.every((person) => person.isPlayer), isTrue);
  });

  test('legacy team coaches migrate into the central directory', () async {
    final database =
        await databaseFactoryMemory.openDatabase('coach-migration');
    addTearDown(database.close);
    await TeamsRepository(database).save([
      Team(
        id: 1,
        name: 'U18 Nord',
        players: const [],
        coaches: const [
          TeamCoach(
            id: 1,
            name: 'Coach Mara',
            profile: 'Mannschaftstraining',
            birthDate: null,
            position: 'Cheftrainerin',
          ),
        ],
      ),
    ]);
    final directory = await PeopleRepository(database).loadDirectory();
    expect(directory.people, hasLength(1));
    expect(directory.people.single.isCoach, isTrue);
    expect(directory.people.single.isPlayer, isFalse);
    expect(directory.teams.single.coaches.single.personId,
        directory.people.single.id);
  });

  testWidgets('players are ordered by ID and filtered by name and team',
      (tester) async {
    final database = await databaseFactoryMemory.openDatabase('players-filter');
    addTearDown(database.close);
    await tester.runAsync(() async {
      await PeopleRepository(database).save(const [
        LocalPerson(id: 8, memberNumber: 8, name: 'Ada', isPlayer: true),
        LocalPerson(id: 2, memberNumber: 2, name: 'Berta', isPlayer: true),
      ]);
      await TeamsRepository(database).save([
        team(1, name: 'Ada', personId: 8).copyWith(name: 'U18 Nord'),
        team(2, name: 'Berta', personId: 2).copyWith(name: 'Damen Sued'),
      ]);
    });
    await tester.pumpWidget(MaterialApp(home: PlayersPage(database: database)));
    await tester.pumpAndSettle();
    final ada = find.byKey(const ValueKey('player-row-8'));
    final berta = find.byKey(const ValueKey('player-row-2'));
    expect(tester.getTopLeft(berta).dy, lessThan(tester.getTopLeft(ada).dy));
    final filter = find.byKey(const ValueKey('players-filter'));
    await tester.enterText(filter, 'ADA nord');
    await tester.pumpAndSettle();
    expect(ada, findsOneWidget);
    expect(berta, findsNothing);
    await tester.enterText(filter, 'sued');
    await tester.pumpAndSettle();
    expect(berta, findsOneWidget);
    expect(ada, findsNothing);
    await tester.enterText(filter, 'Ada Sued');
    await tester.pumpAndSettle();
    expect(find.text('Keine Spieler oder Trainer gefunden.'), findsOneWidget);
    await tester.tap(find.byTooltip('Filter löschen'));
    await tester.pumpAndSettle();
    expect(ada, findsOneWidget);
    expect(berta, findsOneWidget);
  });

  testWidgets('people cards fit phone and desktop widths', (tester) async {
    final database =
        await databaseFactoryMemory.openDatabase('people-card-size');
    addTearDown(database.close);
    await tester.runAsync(() async {
      await PeopleRepository(database).save(const [
        LocalPerson(
          id: 8,
          memberNumber: 8,
          name: 'Alexandria Spielername mit vielen Buchstaben',
          isPlayer: true,
        ),
        LocalPerson(
          id: 9,
          memberNumber: 9,
          name: 'Trainerin mit einem besonders langen Namen',
          isCoach: true,
        ),
      ]);
      await TeamsRepository(database).save([
        Team(
          id: 1,
          name: 'Mannschaftsname der auf schmalen Geräten länger wird',
          players: const [
            TeamPlayer(
              id: 1,
              name: 'Alexandria Spielername mit vielen Buchstaben',
              number: 8,
              birthDate: null,
              position: 'Außenangriff',
              profile: '',
              personId: 8,
            ),
          ],
          coaches: const [
            TeamCoach(
              id: 1,
              name: 'Trainerin mit einem besonders langen Namen',
              profile: '',
              birthDate: null,
              position: '',
              personId: 9,
            ),
          ],
        ),
      ]);
    });
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final width in [320.0, 900.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpWidget(MaterialApp(
        home: PlayersPage(database: database),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('player-row-8')), findsOneWidget);
      expect(find.byKey(const ValueKey('player-row-9')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('standalone players can be created with general information',
      (tester) async {
    final database = await databaseFactoryMemory.openDatabase('player-create');
    addTearDown(database.close);
    await tester.pumpWidget(MaterialApp(home: PlayersPage(database: database)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-player-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spieler hinzufügen').last);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('player-name-input')), 'Cara');
    expect(
        find.byKey(const ValueKey('player-birthdate-input')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('team-player-number-input')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('player-save-button')));
    await tester.pumpAndSettle();
    final people =
        await tester.runAsync(() => PeopleRepository(database).load());
    expect(people!.single.name, 'Cara');
    expect(people.single.displayName, isNull);
    expect(people.single.visibleName, 'Cara');
    expect(people.single.isPlayer, isTrue);
    expect(find.text('ID ${people.single.id}'), findsOneWidget);
  });

  testWidgets('person alias is editable without replacing the original name',
      (tester) async {
    final database =
        await databaseFactoryMemory.openDatabase('display-name-ui');
    addTearDown(database.close);
    await tester.runAsync(() => PeopleRepository(database).savePlayer(
          const LocalPerson(
            id: 0,
            memberNumber: 0,
            name: 'Alex Original',
          ),
        ));
    final person =
        (await tester.runAsync(() => PeopleRepository(database).load()))!
            .single;
    await tester.pumpWidget(MaterialApp(
      home: PlayersPage(database: database, initialPersonId: person.id),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Alex Original'), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('player-display-name-input')),
      'Alex Zuspiel',
    );
    await tester.tap(find.byKey(const ValueKey('player-save-button')));
    await tester.pumpAndSettle();
    final saved =
        (await tester.runAsync(() => PeopleRepository(database).load()))!
            .single;
    expect(saved.name, 'Alex Original');
    expect(saved.displayName, 'Alex Zuspiel');
    expect(saved.visibleName, 'Alex Zuspiel');
  });

  testWidgets('unsaved team player edits ask before leaving', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database =
        await databaseFactoryMemory.openDatabase('team-player-discard');
    addTearDown(database.close);
    await tester.runAsync(() => TeamsRepository(database).save([team(1)]));
    await tester.pumpWidget(MaterialApp(
      home: TeamsPage(
        database: database,
        initialTeamId: 1,
        initialSection: 'players',
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Spieler bearbeiten'));
    await tester.tap(find.byTooltip('Spieler bearbeiten'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('team-player-number-input')),
      '17',
    );

    await tester.tap(find.byIcon(Icons.arrow_back).first);
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('team-player-number-input')),
          )
          .controller!
          .text,
      '17',
    );

    await tester.tap(find.byIcon(Icons.arrow_back).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verwerfen'));
    await tester.pumpAndSettle();
    expect(find.text('Spieler'), findsOneWidget);
    final savedTeam =
        (await tester.runAsync(() => TeamsRepository(database).load()))!.single;
    expect(savedTeam.players.single.number, 4);
  });

  testWidgets('unsaved person edits ask before leaving', (tester) async {
    final database = await databaseFactoryMemory.openDatabase('person-discard');
    addTearDown(database.close);
    final personId = await tester.runAsync(() async {
      return (await PeopleRepository(database).savePlayer(
        const LocalPerson(id: 0, memberNumber: 0, name: 'Ada'),
      ))
          .id;
    });
    await tester.pumpWidget(MaterialApp(
      home: PlayersPage(database: database, initialPersonId: personId),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('player-name-input')),
      'Ada Neu',
    );

    await tester.tap(find.byTooltip('Zurück zu Spielern'));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('player-name-input')),
          )
          .controller!
          .text,
      'Ada Neu',
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Verwerfen'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('player-row-$personId')), findsOneWidget);
    final saved =
        (await tester.runAsync(() => PeopleRepository(database).load()))!
            .single;
    expect(saved.name, 'Ada');
  });

  testWidgets('standalone coaches can be created and linked to a team',
      (tester) async {
    final database = await databaseFactoryMemory.openDatabase('coach-create');
    addTearDown(database.close);
    final teamId = await tester.runAsync(() async {
      await TeamsRepository(database).save([
        const Team(id: 1, name: 'U18 Nord', players: [], coaches: []),
      ]);
      return 1;
    });
    await tester.pumpWidget(MaterialApp(home: PlayersPage(database: database)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-player-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trainer hinzufügen').last);
    await tester.pumpAndSettle();
    expect(find.text('Neuer Trainer'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('player-name-input')),
      'Coach Mara',
    );
    await tester.tap(find.byKey(const ValueKey('player-save-button')));
    await tester.pumpAndSettle();
    final coach =
        (await tester.runAsync(() => PeopleRepository(database).load()))!
            .single;
    expect(coach.isCoach, isTrue);
    expect(coach.isPlayer, isFalse);
    await tester.tap(find.byTooltip('Zurück zu Spielern'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('player-row-${coach.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('link-player-team')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('U18 Nord'));
    await tester.pumpAndSettle();
    final team =
        (await tester.runAsync(() => TeamsRepository(database).load()))!
            .singleWhere((entry) => entry.id == teamId);
    expect(team.coaches.single.name, 'Coach Mara');
    expect(team.coaches.single.personId, coach.id);
    expect(team.players, isEmpty);
    await tester.tap(find.byKey(const ValueKey('player-team-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('team-coach-name-input')), findsOneWidget);
    expect(find.byKey(const ValueKey('team-player-name-input')), findsNothing);
  });

  testWidgets('team-created coaches are registered as central people',
      (tester) async {
    final database =
        await databaseFactoryMemory.openDatabase('coach-from-team');
    addTearDown(database.close);
    await tester.runAsync(() => TeamsRepository(database).save([
          const Team(id: 1, name: 'U18 Nord', players: [], coaches: []),
        ]));
    await tester.pumpWidget(MaterialApp(
      home: TeamsPage(
        database: database,
        initialTeamId: 1,
        initialSection: 'coaches',
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('team-coach-name-input')),
      'Coach Mara',
    );
    await tester.tap(find.byKey(const ValueKey('add-team-coach-button')));
    await tester.pumpAndSettle();
    final people =
        (await tester.runAsync(() => PeopleRepository(database).load()))!;
    expect(people.single.name, 'Coach Mara');
    expect(people.single.isCoach, isTrue);
    expect(people.single.isPlayer, isFalse);
  });

  testWidgets(
      'player form edits update linked teams without changing membership',
      (tester) async {
    final database =
        await databaseFactoryMemory.openDatabase('player-form-edit');
    addTearDown(database.close);
    final personId = await tester.runAsync(() async {
      await TeamsRepository(database).save([team(1), team(2)]);
      return (await PeopleRepository(database).loadDirectory())
          .people
          .single
          .id;
    });
    await tester.pumpWidget(MaterialApp(
      home: PlayersPage(database: database, initialPersonId: personId),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('player-name-input')),
      'Ada Neu',
    );
    await tester.tap(find.byKey(const ValueKey('player-birthdate-clear')));
    await tester.tap(find.byKey(const ValueKey('player-save-button')));
    await tester.pumpAndSettle();
    final savedTeams =
        await tester.runAsync(() => TeamsRepository(database).load());
    for (final linked in savedTeams!) {
      expect(linked.players.single.name, 'Ada Neu');
      expect(linked.players.single.birthDate, isNull);
      expect(linked.players.single.number, linked.id + 3);
      expect(linked.players.single.position, 'Position ${linked.id}');
      expect(linked.players.single.profile, 'Profil ${linked.id}');
    }
  });

  testWidgets('unlinked player can be linked to an existing team',
      (tester) async {
    final database = await databaseFactoryMemory.openDatabase('player-link');
    addTearDown(database.close);
    final personId = await tester.runAsync(() async {
      await TeamsRepository(database).save([
        const Team(id: 1, name: 'U18 Nord', players: [], coaches: []),
      ]);
      return (await PeopleRepository(database).savePlayer(
        const LocalPerson(id: 0, memberNumber: 0, name: 'Ada'),
      ))
          .id;
    });
    await tester.pumpWidget(MaterialApp(
      home: PlayersPage(database: database, initialPersonId: personId),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('link-player-team')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('U18 Nord'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-team-1')), findsOneWidget);
    final savedTeams =
        await tester.runAsync(() => TeamsRepository(database).load());
    expect(savedTeams!.single.players.single.personId, personId);
  });

  testWidgets('player team links open and save only membership information',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = await databaseFactoryMemory.openDatabase('player-team');
    addTearDown(database.close);
    final personId = await tester.runAsync(() async {
      await TeamsRepository(database).save([team(1), team(2)]);
      return (await PeopleRepository(database).loadDirectory())
          .people
          .single
          .id;
    });
    await tester.pumpWidget(MaterialApp(
      home: PlayersPage(database: database, initialPersonId: personId),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-team-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('player-team-2')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('player-team-1')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('team-player-number-input')), findsOneWidget);
    await tester.tap(find.byTooltip('Spieler bearbeiten'));
    await tester.pumpAndSettle();
    final name = tester.widget<TextField>(
      find.byKey(const ValueKey('team-player-name-input')),
    );
    expect(name.readOnly, isTrue);
    expect(
        find.byKey(const ValueKey('edit-player-general-info')), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('team-player-number-input')), '17');
    await tester.enterText(
        find.byKey(const ValueKey('team-player-position-input')), 'Zuspiel');
    await tester.tap(find.byKey(const ValueKey('add-team-player-button')));
    await tester.pumpAndSettle();
    final savedTeams =
        await tester.runAsync(() => TeamsRepository(database).load());
    final first =
        savedTeams!.singleWhere((team) => team.id == 1).players.single;
    final second =
        savedTeams.singleWhere((team) => team.id == 2).players.single;
    expect(first.number, 17);
    expect(first.position, 'Zuspiel');
    expect(first.birthDate, DateTime(2000, 5, 6));
    expect(second.number, 5);
    expect(second.position, 'Position 2');
  });
}
