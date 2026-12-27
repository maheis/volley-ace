import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:volleyace/src/analytics/match_stats_page.dart';
import 'package:volleyace/src/teams/players_page.dart';
import 'package:volleyace/src/teams/teams_page.dart';

void main() {
  Team team(int id, {int? personId}) => Team(
    id: id,
    name: 'Team $id',
    players: [
      TeamPlayer(
        id: id + 10,
        name: 'Ada',
        number: 7,
        birthDate: null,
        position: '',
        profile: '',
        personId: personId,
      ),
    ],
    coaches: const [],
  );

  test('date filters include season and date boundaries', () {
    final range = DateTimeRange(
      start: DateTime(2026, 6, 30),
      end: DateTime(2026, 7, 1),
    );
    expect(
      playerStatisticsDateMatches(
        DateTime(2026, 6, 30, 23, 59),
        season: 2025,
        range: range,
      ),
      isTrue,
    );
    expect(
      playerStatisticsDateMatches(
        DateTime(2026, 7, 1),
        season: 2025,
        range: range,
      ),
      isFalse,
    );
    expect(
      playerStatisticsDateMatches(
        DateTime(2026, 7, 1, 23, 59),
        season: 2026,
        range: range,
      ),
      isTrue,
    );
    expect(
      playerStatisticsDateMatches(
        DateTime(2026, 7, 2),
        season: 2026,
        range: range,
      ),
      isFalse,
    );
  });

  test('statistics do not attribute another same-name player', () {
    final first = team(1, personId: 1);
    final date = DateTime(2026, 8, 1);
    final game = MatchGame(
      id: 1,
      createdAt: date,
      location: '',
      opponentTeam: '',
      matchDateTime: date,
      matchTag: '',
      matchType: 'Liga',
      teamId: 1,
      players: const [
        MatchPlayer(id: 1, name: 'Ada', number: 7, teamPlayerId: 11),
        MatchPlayer(id: 2, name: 'Ada', number: 7, teamPlayerId: 99),
      ],
      events: [
        MatchEvent(
          id: 1,
          playerId: 2,
          playerName: 'Ada',
          playerNumber: 7,
          kind: 'point',
          category: 'Angriff',
          occurredAt: date,
        ),
        MatchEvent(
          id: 2,
          playerId: 1,
          playerName: 'Ada',
          playerNumber: 7,
          kind: 'point',
          category: 'Angriff',
          occurredAt: date.add(const Duration(minutes: 5)),
        ),
      ],
    );
    final records = playerMatchRecordsForTeamPlayer(
      matches: [game],
      team: first,
      player: first.players.single,
      linkedTeams: [first],
    );
    expect(records.single.events, hasLength(2));
    final samples = matchPlayerTrendSamples(
      combineMatchesForStatistics(records),
      records,
      1,
    );
    expect(samples.last.points, 1);
    expect(samples.first.time, date);
    final otherOnly = game.copyWith(players: [game.players.last]);
    expect(
      playerMatchRecordsForTeamPlayer(
        matches: [otherOnly],
        team: first,
        player: first.players.single,
        linkedTeams: [first],
      ),
      isEmpty,
    );
  });

  testWidgets('profile statistics filters linked teams and seasons', (
    tester,
  ) async {
    final database = await databaseFactoryMemory.openDatabase(
      'player-stats-filters',
    );
    addTearDown(database.close);
    final person = await tester.runAsync(() async {
      await TeamsRepository(database).save([team(1), team(2)]);
      return (await PeopleRepository(database).loadDirectory()).people.single;
    });
    MatchGame match(int id, int teamId, DateTime date) => MatchGame(
      id: id,
      createdAt: date,
      location: '',
      opponentTeam: 'Gegner $id',
      matchDateTime: date,
      matchTag: '',
      matchType: 'Liga',
      teamId: teamId,
      players: [
        MatchPlayer(
          id: id,
          name: 'Ada',
          number: 7,
          teamPlayerId: teamId + 10,
          sourceTeamId: teamId,
        ),
      ],
      events: [
        MatchEvent(
          id: id,
          playerId: id,
          playerName: 'Ada',
          playerNumber: 7,
          kind: 'point',
          category: 'Angriff',
          occurredAt: date,
        ),
      ],
    );
    await tester.runAsync(
      () => MatchStatsRepository(database).save(
        MatchStatsState(
          matches: [
            match(1, 1, DateTime(2026, 6, 30)),
            match(2, 1, DateTime(2026, 7, 1)),
            match(3, 2, DateTime(2026, 7, 2)),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PlayersPage(database: database, initialPersonId: person!.id),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-person-statistics')));
    await tester.pumpAndSettle();
    expect(find.text('Statistik: Ada'), findsOneWidget);
    expect(find.text('Alle Mannschaften'), findsOneWidget);
    final chart = tester.widget<MatchStatsTrendChart>(
      find.byWidgetPredicate(
        (widget) =>
            widget is MatchStatsTrendChart &&
            widget.title == 'Zeitverlauf Punkte und Fehler',
      ),
    );
    expect(chart.showTimeLabels, isFalse);
    await tester.tap(find.byKey(const ValueKey('player-stats-team-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Team 2').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('player-stats-season-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2025/2026').last);
    await tester.pumpAndSettle();
    expect(
      find.text('Für diese Auswahl wurden keine Spiele gefunden.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('player-stats-season-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026/2027').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('player-stat-match-3')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('player-stat-match-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('player-stat-match-1')), findsNothing);
    expect(find.byKey(const ValueKey('player-stat-match-2')), findsNothing);
    await tester.tap(find.byTooltip('Zurück zu Spielern'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('open-person-statistics')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
