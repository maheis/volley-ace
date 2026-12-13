import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:volleyace/src/analytics/match_stats_page.dart';
import 'package:volleyace/src/backup/app_backup_service.dart';

class _MarkerRecordingCanvas implements Canvas {
  final markerColors = <Color>[];

  @override
  void drawCircle(Offset center, double radius, Paint paint) {
    markerColors.add(paint.color);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  MatchGame game(int day, int playerId, {bool hasPlayer = true}) {
    final time = DateTime(2026, 11, day, 18);
    return MatchGame(
      id: day,
      createdAt: time,
      location: 'Halle',
      opponentTeam: 'Team $day',
      matchDateTime: time,
      matchTag: '',
      matchType: 'Liga',
      players: hasPlayer
          ? [MatchPlayer(id: playerId, name: 'Ada', number: 7)]
          : const [],
      events: [
        for (var index = 0; index < 2; index++)
          MatchEvent(
            id: index + 1,
            playerId: hasPlayer ? playerId : null,
            playerName: hasPlayer ? 'Ada' : 'Mannschaft',
            playerNumber: hasPlayer ? 7 : 0,
            kind: index == 0 ? 'point' : 'error',
            category: day == 1 && index == 0
                ? 'Gegnerfehler · Annahmefehler'
                : 'Angriff · Angriffsschlag',
            occurredAt: time.add(Duration(minutes: index)),
          ),
      ],
    );
  }

  final matches = [game(3, 0, hasPlayer: false), game(2, 9), game(1, 4)];
  final combined = combineMatchesForStatistics(matches);
  final playerId = combined.players.single.id;

  test('combined statistics sort team first and unknown last', () {
    final sorted = combineMatchesForStatistics([
      MatchGame(
        id: 1,
        createdAt: DateTime(2026, 11, 1, 18),
        location: 'Halle',
        opponentTeam: 'Gegner',
        matchDateTime: DateTime(2026, 11, 1, 18),
        matchTag: '',
        matchType: 'Liga',
        players: const [
          MatchPlayer(id: 1, name: 'Zoe', number: 3),
          MatchPlayer(id: 2, name: 'Ada', number: 7),
          MatchPlayer(id: -2, name: 'Mannschaft', number: 0),
          MatchPlayer(id: -1, name: 'Unbekannt', number: 0),
        ],
        events: const [],
      ),
    ]);

    expect(
      sorted.players.map((player) => player.name).toList(),
      ['Mannschaft', 'Ada', 'Zoe', 'Unbekannt'],
    );
  });

  test('opponent error trends include categorized and legacy point events', () {
    final time = DateTime(2026, 11, 1, 18);
    MatchEvent event(int id, String category,
            {String kind = 'point', int? scorerId = 4}) =>
        MatchEvent(
          id: id,
          playerId: scorerId,
          playerName: scorerId == 4 ? 'Ada' : 'Gegner',
          playerNumber: 7,
          kind: kind,
          category: category,
          occurredAt: time.add(Duration(minutes: id)),
        );
    final match = game(1, 4).copyWith(events: [
      event(1, 'Gegnerfehler'),
      event(2, 'Gegnerfehler · Aufschlagfehler'),
      event(3, 'Gegnerfehler · Sonstiges: Netz'),
      event(4, 'Gegnerfehlerhaft'),
      event(5, 'Angriff · Gegner Annahmefehler'),
      event(6, 'Gegnerfehler · Netzfehler', kind: 'error'),
      event(7, 'Gegnerfehler · Angrifffehler', scorerId: null),
      event(8, 'Gegnerfehler · Provoziert', scorerId: 9),
    ]);
    expect(matchComparisonTrendSamples([match]).last.opponentErrors, 5);
    final playerTrend = matchPlayerTrendSamples(match, [match], 4).last;
    expect(playerTrend.opponentErrors, 0);
    expect(playerTrend.points, 5);
    expect(playerTrend.errors, 1);
  });

  test('opponent error comparison resets categorized counts per match', () {
    final first = game(1, 0, hasPlayer: false);
    final second = game(2, 0, hasPlayer: false);
    MatchGame withErrors(MatchGame match, List<String> categories) =>
        match.copyWith(
          events: [
            for (var index = 0; index < categories.length; index++)
              MatchEvent(
                id: index + 1,
                playerId: null,
                playerName: 'Gegner',
                playerNumber: 0,
                kind: 'point',
                category: categories[index],
                occurredAt: match.matchDateTime.add(Duration(minutes: index)),
              ),
          ],
        );
    final samples = matchComparisonTrendSamples([
      withErrors(second, ['Gegnerfehler · Netzfehler']),
      withErrors(first, ['Gegnerfehler', 'Gegnerfehler · Annahmefehler']),
    ]);
    final firstMatch =
        samples.where((sample) => sample.matchIndex == 0).toList();
    final secondMatch =
        samples.where((sample) => sample.matchIndex == 1).toList();
    expect(firstMatch.first.opponentErrors, 0);
    expect(firstMatch.last.opponentErrors, 2);
    expect(secondMatch.first.opponentErrors, 0);
    expect(secondMatch.last.opponentErrors, 1);
  });

  test('player comparison resets counters and preserves match participation',
      () {
    final samples = matchPlayerTrendSamples(
      combined,
      matches,
      playerId,
      resetPerMatch: true,
    );
    for (var matchIndex = 0; matchIndex < 3; matchIndex++) {
      final segment =
          samples.where((sample) => sample.matchIndex == matchIndex).toList();
      expect(segment.first.beginsMatch, isTrue);
      expect(segment.last.endsMatch, isTrue);
      expect(segment.first.time.day, matchIndex + 1);
      expect(segment.first.points, 0);
      expect(segment.first.errors, 0);
      expect(segment.first.opponentErrors, 0);
      expect(segment.last.points, matchIndex < 2 ? 1 : 0);
      expect(segment.last.errors, matchIndex < 2 ? 1 : 0);
      expect(segment.last.opponentErrors, 0);
      expect(segment.first.playerInMatchRoster, matchIndex < 2);
    }
    final cumulative = matchPlayerTrendSamples(combined, matches, playerId);
    expect(cumulative.last.points, 2);
    expect(cumulative.last.errors, 2);
    expect(cumulative.last.opponentErrors, 0);
  });

  testWidgets('player chart hides opponent errors but total chart keeps legend',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            const MatchStatsTrendChart(
              title: 'Einzelspieler-Test',
              samples: <MatchTrendSample>[],
              timeoutMarkers: <DateTime>[],
              showOpponentErrors: false,
              height: 180,
            ),
            const MatchStatsTrendChart(
              title: 'Gesamt-Test',
              samples: <MatchTrendSample>[],
              timeoutMarkers: <DateTime>[],
              height: 180,
            ),
          ]),
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('Gegnerfehler'), findsOneWidget);
  });

  testWidgets('player chart marks only personal and shared scoring actions',
      (tester) async {
    final time = DateTime(2026, 11, 1, 18);
    MatchEvent event(int minute, String kind, int scorerId,
            {List<int> sharedIds = const []}) =>
        MatchEvent(
          id: minute,
          playerId: scorerId,
          playerIds: sharedIds,
          playerName: scorerId == 4 ? 'Ada' : 'Berta',
          playerNumber: scorerId == 4 ? 7 : 9,
          kind: kind,
          category: 'Angriff',
          occurredAt: time.add(Duration(minutes: minute)),
        );
    final source = game(1, 4).copyWith(
      players: const [
        MatchPlayer(id: 4, name: 'Ada', number: 7),
        MatchPlayer(id: 9, name: 'Berta', number: 9),
      ],
      events: [
        event(0, 'point', 4),
        event(1, 'point', 9),
        event(2, 'error', 9),
        event(3, 'point', 9, sharedIds: [4, 9]),
        event(4, 'error', 9, sharedIds: [4, 9]),
        event(5, 'manual_set_end', 9),
      ],
    );
    final sources = [source, game(2, 0, hasPlayer: false)];
    final combined = combineMatchesForStatistics(sources);
    final ada = combined.players.singleWhere((player) => player.name == 'Ada');
    for (final comparisonMode in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MatchStatsTrendChart(
              title: 'Markierungen',
              samples: matchPlayerTrendSamples(
                combined,
                sources,
                ada.id,
                resetPerMatch: comparisonMode,
              ),
              timeoutMarkers: const [],
              matchRanges: matchTimeRangesFor(sources),
              comparisonMode: comparisonMode,
              matchLabels: const ['Team 1', 'Team 2'],
              height: 220,
            ),
          ),
        ),
      ));
      await tester.pump();
      final chart = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .singleWhere((widget) =>
              widget.painter.runtimeType.toString() == '_TrendChartPainter');
      final canvas = _MarkerRecordingCanvas();
      chart.painter!.paint(canvas, const Size(600, 220));
      expect(
          canvas.markerColors.where(
              (color) => color.toARGB32() == Colors.greenAccent.toARGB32()),
          hasLength(2));
      expect(
          canvas.markerColors.where((color) =>
              color.toARGB32() == const Color(0xFFe57373).toARGB32()),
          hasLength(1));
      expect(canvas.markerColors, hasLength(3));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'player comparison renders with status bands on phone and desktop',
      (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final width in [320.0, 900.0]) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MatchStatsTrendChart(
              title: 'Ada · Spielvergleich',
              samples: matchPlayerTrendSamples(
                combined,
                matches,
                playerId,
                resetPerMatch: true,
              ),
              timeoutMarkers: const [],
              matchRanges: matchTimeRangesFor(matches),
              comparisonMode: true,
              matchLabels: const ['Team 1', 'Team 2', 'Team 3'],
              height: 220,
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('Ada · Spielvergleich'), findsOneWidget);
      expect(find.text('Punkte'), findsOneWidget);
      expect(find.text('Fehler'), findsOneWidget);
      expect(find.text('Gegnerfehler'), findsOneWidget);
      expect(find.textContaining('gestrichelt'), findsNothing);
      expect(find.textContaining('durchgezogen'), findsNothing);
      expect(find.textContaining('gepunktet'), findsNothing);
      expect(find.text('Nicht eingesetzt'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('multi-match screen places player comparison below total',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 5000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = await databaseFactoryMemory.openDatabase('comparison.db');
    addTearDown(database.close);
    await tester.runAsync(() => MatchStatsRepository(database).save(
          MatchStatsState(matches: matches),
        ));
    await tester.pumpWidget(MaterialApp(
      home: MatchStatsPage(database: database),
    ));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const ValueKey('match-row-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('match-row-2')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('multi-match-statistics-button')),
    );
    await tester.pumpAndSettle();
    final playerSection = find.byKey(
      const ValueKey('player-game-category-section-1-4'),
    );
    await tester.scrollUntilVisible(
      playerSection,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    final playerChart = find.byKey(const ValueKey('player-game-chart-1-4'));
    final playerTree = find.byKey(const ValueKey('player-game-tree-1-4'));
    expect(tester.getTopLeft(playerChart).dy,
        lessThan(tester.getTopLeft(playerTree).dy));
    final valueTableFinder = find.descendant(
      of: playerTree,
      matching: find.byKey(const ValueKey('category-tree-player-value-table')),
    );
    final categoryTable = tester.widget<DataTable>(valueTableFinder);
    expect(
      categoryTable.rows
          .map((row) => ((row.cells.single.child as SizedBox).child as Center)
              .child as Text)
          .map((text) => text.data)
          .toList(),
      ['1', '1'],
    );
    final pointRootValue =
        (categoryTable.rows.first.cells.single.child as SizedBox).child
            as Center;
    expect((pointRootValue.child as Text).style!.color, Colors.green);
    final errorRootValue =
        (categoryTable.rows.last.cells.single.child as SizedBox).child
            as Center;
    expect(
        (errorRootValue.child as Text).style!.color, const Color(0xFFc62828));

    final pointsRootToggle = find.descendant(
      of: playerTree,
      matching:
          find.byKey(const ValueKey('toggle-player-category-point-0-Gesamt')),
    );
    await tester.tap(pointsRootToggle);
    await tester.pumpAndSettle();
    final errorsRootToggle = find.descendant(
      of: playerTree,
      matching:
          find.byKey(const ValueKey('toggle-player-category-error-0-Gesamt')),
    );
    await tester.tap(errorsRootToggle);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
          of: playerTree, matching: find.text('Gegnerfehler · Punkte')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: playerTree, matching: find.text('Angriff · Fehler')),
      findsOneWidget,
    );
    final attackToggle = find.descendant(
      of: playerTree,
      matching:
          find.byKey(const ValueKey('toggle-player-category-error-1-Angriff')),
    );
    await tester.tap(attackToggle);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: playerTree,
        matching: find.text('Angriffsschlag · Fehler'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  test('multi-match player report renders in portrait, endless and tiled PDF',
      () async {
    for (final layout in ['portrait', 'endless', 'tiled']) {
      final bytes = await AppBackupService.buildMatchStatsPdf(
        combined,
        title: 'Spielervergleich',
        sourceMatches: matches,
        continuous: layout == 'endless',
        landscape: layout == 'endless',
        tiled: layout == 'tiled',
      );
      expect(bytes.take(5), [0x25, 0x50, 0x44, 0x46, 0x2D]);
      expect(bytes.length, greaterThan(1000));
    }
  });
}
