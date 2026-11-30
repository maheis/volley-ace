import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:volleyace/src/analytics/match_stats_page.dart';

void main() {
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

  testWidgets('history edits match-end and non-scoring event timestamps',
      (tester) async {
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

    for (final eventId in [2, 3]) {
      final editButton = find.byKey(ValueKey('edit-match-event-$eventId'));
      expect(editButton, findsOneWidget);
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
