import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:volleyace/src/analytics/match_stats_page.dart';
import 'package:volleyace/src/scoreboard/rotation_state.dart';
import 'package:volleyace/src/scoreboard/scoreboard_page.dart';

void main() {
  test('voice point commands require exact red or blue phrases', () {
    expect(parseVoicePointCommand('Punkt Rot'), VoicePointSide.red);
    expect(parseVoicePointCommand('punkt blau'), VoicePointSide.blue);
    expect(parseVoicePointCommand('Punkt Rot.'), VoicePointSide.red);
    expect(parseVoicePointCommand('Punkt Blau!'), VoicePointSide.blue);
    expect(parseVoicePointCommand('. rot'), VoicePointSide.red);
    expect(parseVoicePointCommand('. blau'), VoicePointSide.blue);
    expect(parseVoicePointCommand('Punkt Grün'), isNull);
    expect(parseVoicePointCommand('Punkt'), isNull);
    expect(parseVoicePointCommand('Punkt Rot bitte'), isNull);
    expect(parseVoicePointCommand('Punkt Blau und weiter'), isNull);
    expect(parseVoicePointCommand('Punkt Blue'), isNull);
    expect(parseVoicePointCommand('Rückgängig'), isNull);
    expect(
        parseVoicePointCommand('Punkt Rot', confidence: 0), VoicePointSide.red);
    expect(parseVoicePointCommand('Punkt Blau', confidence: -1),
        VoicePointSide.blue);
    expect(parseVoicePointCommand('Punkt Rot', confidence: 0.64), isNull);
  });

  test('late match end is clamped to five minutes after the last action', () {
    final start = DateTime(2026, 11, 30, 18);
    final match = MatchGame(
      id: 1,
      createdAt: start,
      location: 'Halle',
      opponentTeam: 'Team Rot',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      players: const [],
      events: [
        MatchEvent(
          id: 1,
          playerId: null,
          playerName: 'Mannschaft',
          playerNumber: 0,
          kind: 'point',
          category: 'Block',
          occurredAt: start,
        ),
        MatchEvent(
          id: 2,
          playerId: null,
          playerName: 'Notiz',
          playerNumber: 0,
          kind: 'note',
          category: 'Kurze Pause',
          occurredAt: start.add(const Duration(hours: 1)),
        ),
      ],
    );

    expect(
      matchEndOccurredAt(match, start.add(const Duration(hours: 2))),
      start.add(const Duration(minutes: 5)),
    );
    expect(
      matchEndOccurredAt(match, start.add(const Duration(minutes: 3))),
      start.add(const Duration(minutes: 3)),
    );
    expect(
      matchEndOccurredAt(
        match.copyWith(events: const []),
        start.add(const Duration(hours: 2)),
      ),
      start.add(const Duration(hours: 2)),
    );
  });

  test('editing date or time preserves the other timestamp component', () {
    final current = DateTime(2026, 11, 30, 18, 27);
    expect(
      updateMatchEventDateTime(
        current,
        date: DateTime(2026, 12, 1),
      ),
      DateTime(2026, 12, 1, 18, 27),
    );
    expect(
      updateMatchEventDateTime(
        current,
        time: const TimeOfDay(hour: 20, minute: 5),
      ),
      DateTime(2026, 11, 30, 20, 5),
    );
  });

  test('rotation reconstruction stops at the selected history event', () {
    final start = DateTime(2026, 11, 30, 18);
    final rotation = ScoreboardRotationState(
      league: 'U18',
      left: RotationTeamState(
        name: 'Team Rot',
        players: [
          for (var index = 1; index <= 6; index++)
            RotationPlayer(
              id: 'match-$index',
              name: 'Spieler $index',
              number: index,
            ),
        ],
        positions: [
          for (var index = 1; index <= 6; index++) 'match-$index',
        ],
      ),
      right: const RotationTeamState(),
      servingSide: 1,
    );
    final point = MatchEvent(
      id: 1,
      playerId: 1,
      playerName: 'Spieler 1',
      playerNumber: 1,
      kind: 'point',
      category: 'Block',
      occurredAt: start,
    );
    final opponentPoint = MatchEvent(
      id: 2,
      playerId: null,
      playerName: 'Gegner',
      playerNumber: 0,
      kind: 'error',
      category: 'Aufschlag',
      occurredAt: start.add(const Duration(minutes: 1)),
    );
    final laterPoint = MatchEvent(
      id: 3,
      playerId: 2,
      playerName: 'Spieler 2',
      playerNumber: 2,
      kind: 'point',
      category: 'Block',
      occurredAt: start.add(const Duration(minutes: 2)),
    );
    final match = MatchGame(
      id: 2,
      createdAt: start,
      location: 'Halle',
      opponentTeam: 'Team Blau',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      rotationSetup: rotation,
      players: const [],
      events: [laterPoint, point, opponentPoint],
    );

    expect(rotationAtMatchEvent(match, point)!.left.positions.first, 'match-2');
    expect(rotationAtMatchEvent(match, opponentPoint)!.left.positions.first,
        'match-2');
    expect(rotationAtMatchEvent(match, laterPoint)!.left.positions.first,
        'match-3');
    expect(rotationAtMatchEvent(match, laterPoint)!.left.players.first.name,
        'Spieler 1');
  });

  testWidgets('history includes set start and set end entries', (tester) async {
    final database =
        await databaseFactoryMemory.openDatabase('history-set-markers');
    addTearDown(database.close);
    final start = DateTime(2026, 11, 30, 18);
    final match = MatchGame(
      id: 9,
      createdAt: start,
      location: 'Halle',
      opponentTeam: 'Team Rot',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      players: const [],
      events: [
        MatchEvent(
          id: 1,
          playerId: null,
          playerName: 'Mannschaft',
          playerNumber: 0,
          kind: 'point',
          category: 'Block',
          occurredAt: start.add(const Duration(minutes: 1)),
        ),
        MatchEvent(
          id: 2,
          playerId: null,
          playerName: 'Satzende',
          playerNumber: 0,
          kind: 'manual_set_end',
          category: 'Manuell',
          occurredAt: start.add(const Duration(minutes: 20)),
        ),
        MatchEvent(
          id: 3,
          playerId: null,
          playerName: 'Mannschaft',
          playerNumber: 0,
          kind: 'point',
          category: 'Block',
          occurredAt: start.add(const Duration(minutes: 21)),
        ),
      ],
    );
    await tester.runAsync(() => MatchStatsRepository(database).save(
          MatchStatsState(matches: [match]),
        ));
    await tester.pumpWidget(MaterialApp(
      home: MatchStatsPage(
        database: database,
        initialMatchId: match.id,
        initialSection: 'scoring',
      ),
    ));
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.byKey(const ValueKey('match-history-appbar-button')));
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Satz 1 gestartet'), findsOneWidget);
    expect(find.text('Satz 1 beendet'), findsNothing);
    expect(find.text('Satz 2 gestartet'), findsOneWidget);
    expect(find.text('Satzende'), findsOneWidget);
  });

  testWidgets('history includes automatic set end and following set start',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database =
        await databaseFactoryMemory.openDatabase('history-auto-set');
    addTearDown(database.close);
    final start = DateTime(2026, 11, 30, 18);
    final match = MatchGame(
      id: 10,
      createdAt: start,
      location: 'Halle',
      opponentTeam: 'Team Rot',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      players: const [],
      events: [
        for (var index = 0; index < 25; index++)
          MatchEvent(
            id: index + 1,
            playerId: null,
            playerName: 'Mannschaft',
            playerNumber: 0,
            kind: 'point',
            category: 'Block',
            occurredAt: start.add(Duration(minutes: index)),
          ),
      ],
    );
    await tester.runAsync(() => MatchStatsRepository(database).save(
          MatchStatsState(matches: [match]),
        ));
    await tester.pumpWidget(MaterialApp(
      home: MatchStatsPage(
        database: database,
        initialMatchId: match.id,
        initialSection: 'scoring',
      ),
    ));
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.byKey(const ValueKey('match-history-appbar-button')));
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Satz 1 gestartet'), findsOneWidget);
    expect(find.text('Satz 1 beendet'), findsOneWidget);
    expect(find.text('Satz 2 gestartet'), findsOneWidget);
  });

  testWidgets('history edits match-end and non-scoring event timestamps',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = await databaseFactoryMemory.openDatabase('history-edit');
    addTearDown(database.close);
    final start = DateTime(2026, 11, 30, 18);
    final match = MatchGame(
      id: 8,
      createdAt: start,
      location: 'Halle',
      opponentTeam: 'Team Rot',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      rotationSetup: ScoreboardRotationState(
        league: 'U18',
        left: RotationTeamState(
          name: 'Team Rot',
          players: [
            for (var index = 1; index <= 6; index++)
              RotationPlayer(
                id: 'match-$index',
                name: 'Spieler $index',
                number: index,
              ),
          ],
          positions: [
            for (var index = 1; index <= 6; index++) 'match-$index',
          ],
        ),
        right: const RotationTeamState(),
        servingSide: 1,
      ),
      players: const [
        MatchPlayer(id: 1, name: 'Spieler 1', number: 1),
        MatchPlayer(id: 2, name: 'Spieler 2', number: 2),
        MatchPlayer(id: 3, name: 'Spieler 3', number: 3),
        MatchPlayer(id: 4, name: 'Spieler 4', number: 4),
        MatchPlayer(id: 5, name: 'Spieler 5', number: 5),
        MatchPlayer(id: 6, name: 'Spieler 6', number: 6),
      ],
      events: [
        MatchEvent(
          id: 1,
          playerId: null,
          playerName: 'Mannschaft',
          playerNumber: 0,
          kind: 'point',
          category: 'Block',
          occurredAt: start,
        ),
        MatchEvent(
          id: 2,
          playerId: null,
          playerName: 'Notiz',
          playerNumber: 0,
          kind: 'note',
          category: 'Besprechung',
          occurredAt: start.add(const Duration(minutes: 1)),
        ),
        MatchEvent(
          id: 3,
          playerId: null,
          playerName: 'Spiel beendet',
          playerNumber: 0,
          kind: 'match_end',
          category: 'Manuell',
          occurredAt: start.add(const Duration(minutes: 2)),
        ),
      ],
    );
    await tester.runAsync(() => MatchStatsRepository(database).save(
          MatchStatsState(matches: [match]),
        ));
    await tester.pumpWidget(MaterialApp(
      home: MatchStatsPage(
        database: database,
        initialMatchId: match.id,
        initialSection: 'scoring',
      ),
    ));
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.byKey(const ValueKey('match-history-appbar-button')));
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    for (final eventId in [1, 2, 3]) {
      expect(find.byKey(ValueKey('view-match-event-lineup-$eventId')),
          findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('view-match-event-lineup-1')));
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Aufstellung zu diesem Zeitpunkt'), findsOneWidget);
    expect(find.text('Spieler 2'), findsWidgets);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('match-rotation-serve-number')),
          )
          .data,
      '1',
    );
    await tester.tap(find.byTooltip('Schließen'));
    for (var frame = 0; frame < 2; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    for (final eventId in [2, 3]) {
      final editButton = find.byKey(ValueKey('edit-match-event-$eventId'));
      expect(editButton, findsOneWidget);
      await tester.ensureVisible(editButton);
      await tester.tap(editButton);
      for (var frame = 0; frame < 3; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
          find.byKey(const ValueKey('match-event-date-input')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('match-event-time-input')), findsOneWidget);
      expect(find.byKey(const ValueKey('match-event-description-input')),
          findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('match-event-description-input')),
        eventId == 3 ? 'Spielende korrigiert' : 'Notiz korrigiert',
      );
      await tester.tap(find.text('Speichern'));
      for (var frame = 0; frame < 3; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final savedMatch =
        (await tester.runAsync(() => MatchStatsRepository(database).load()))!
            .matches
            .single;
    expect(savedMatch.events[1].category, 'Notiz korrigiert');
    expect(savedMatch.events[2].category, 'Spielende korrigiert');
    expect(
        savedMatch.events[1].occurredAt, start.add(const Duration(minutes: 1)));
    expect(
        savedMatch.events[2].occurredAt, start.add(const Duration(minutes: 2)));
    expect(matchIsEnded(savedMatch), isTrue);
    expect(tester.takeException(), isNull);
  });
}
