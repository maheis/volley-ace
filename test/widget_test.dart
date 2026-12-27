import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:sembast/sembast_memory.dart';

import 'package:volleyace/src/analytics/match_stats_page.dart';
import 'package:volleyace/src/theme/app_palette.dart';
import 'package:volleyace/src/backup/app_backup_service.dart';
import 'package:volleyace/src/scoreboard/scoreboard_page.dart';
import 'package:volleyace/src/scoreboard/scoreboard_state.dart';
import 'package:volleyace/src/scoreboard/rotation_state.dart';
import 'package:volleyace/src/scoreboard/rotation_setup_page.dart';
import 'package:volleyace/src/arcade/arcade_page.dart';
import 'package:volleyace/src/scoreboard/scoreboard_repository.dart';
import 'package:volleyace/src/settings/app_settings.dart';
import 'package:volleyace/src/settings/settings_repository.dart';
import 'package:volleyace/src/settings/settings_page.dart';
import 'package:volleyace/src/teams/teams_page.dart';
import 'package:volleyace/src/tactics/tactics_page.dart';
import 'package:volleyace/src/training/training_page.dart';

Future<void> _pumpUi(WidgetTester tester) async {
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test(
      'serve display counts consecutive serves and resets on side and set changes',
      () {
    final start = DateTime(2026, 12, 1);
    MatchEvent event(int id, String kind, {String category = ''}) => MatchEvent(
          id: id,
          playerId: null,
          playerName: '',
          playerNumber: 0,
          kind: kind,
          category: category,
          occurredAt: start.add(Duration(seconds: id)),
        );
    final match = MatchGame(
      id: 1,
      createdAt: start,
      location: '',
      opponentTeam: '',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      players: const [],
      events: [
        event(1, 'serving_side', category: 'Eigenes Team'),
        event(2, 'point'),
        event(3, 'point'),
      ],
    );
    expect(currentMatchServe(match), (side: 0, number: 3));
    final youthMatch = match.copyWith(
      rotationSetup: const ScoreboardRotationState(
        league: 'U13',
        left: RotationTeamState(),
        right: RotationTeamState(),
        servingSide: 0,
      ),
    );
    expect(currentMatchServe(youthMatch), (side: 0, number: 1));
    final youthEnded = youthMatch.copyWith(events: [
      ...youthMatch.events,
      event(4, 'manual_set_end'),
    ]);
    expect(rotationAfterMatchEvents(youthEnded)?.servingSide, -1);
    final changed =
        match.copyWith(events: [...match.events, event(4, 'error')]);
    expect(currentMatchServe(changed), (side: 1, number: 1));
    expect(
      currentMatchServe(changed.copyWith(events: [
        ...changed.events,
        event(5, 'manual_set_end'),
      ])),
      (side: -1, number: 1),
    );
  });
  test('match stopwatch starts on first score and excludes set breaks', () {
    final start = DateTime(2026, 10, 27, 12);
    MatchEvent event(int id, String kind, int seconds) => MatchEvent(
          id: id,
          playerId: null,
          playerName: 'Mannschaft',
          playerNumber: 0,
          kind: kind,
          category: kind == 'manual_set_end' ? 'Manuell' : 'Block',
          occurredAt: start.add(Duration(seconds: seconds)),
        );
    var match = MatchGame(
      id: 1,
      createdAt: start,
      location: 'Halle',
      opponentTeam: 'Team Rot',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      players: const [],
      events: const [],
    );
    match = recordMatchEvent(match, event(1, 'point', 0), recordedAt: start);
    expect(match.stopwatchRunning, isTrue);
    expect(match.stopwatchStartedAt, start);
    match = recordMatchEvent(match, event(2, 'point', 5),
        recordedAt: start.add(const Duration(seconds: 5)));
    expect(match.stopwatchStartedAt, start);
    match = recordMatchEvent(match, event(3, 'manual_set_end', 10),
        recordedAt: start.add(const Duration(seconds: 10)));
    expect(match.stopwatchRunning, isFalse);
    expect(match.stopwatchStartedAt, isNull);
    expect(match.stopwatchElapsed, const Duration(seconds: 10));
    match = MatchGame.fromJson(match.toJson());
    match = recordMatchEvent(match, event(4, 'error', 70),
        recordedAt: start.add(const Duration(seconds: 70)));
    expect(match.stopwatchRunning, isTrue);
    expect(match.stopwatchStartedAt, start.add(const Duration(seconds: 70)));
    match = recordMatchEvent(match, event(5, 'manual_set_end', 80),
        recordedAt: start.add(const Duration(seconds: 80)));
    expect(match.stopwatchElapsed, const Duration(seconds: 20));
    expect(match.stopwatchRunning, isFalse);
  });

  test('match stopwatch stops on an automatically completed set', () {
    final start = DateTime(2026, 10, 27, 12);
    MatchEvent point(int id) => MatchEvent(
          id: id,
          playerId: null,
          playerName: 'Mannschaft',
          playerNumber: 0,
          kind: 'point',
          category: 'Block',
          occurredAt: start.add(Duration(seconds: id)),
        );
    final match = MatchGame(
      id: 1,
      createdAt: start,
      location: 'Halle',
      opponentTeam: 'Team Rot',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      players: const [],
      events: List.generate(24, (index) => point(index + 1)),
      stopwatchRunning: true,
      stopwatchStartedAt: start,
    );
    final ended = recordMatchEvent(match, point(25),
        recordedAt: start.add(const Duration(seconds: 25)));
    expect(ended.stopwatchRunning, isFalse);
    expect(ended.stopwatchStartedAt, isNull);
    expect(ended.stopwatchElapsed, const Duration(seconds: 25));
    expect(computeMatchSetResults(ended).single.isFinished, isTrue);
    final resumed = recordMatchEvent(ended, point(26),
        recordedAt: start.add(const Duration(minutes: 2)));
    expect(resumed.stopwatchRunning, isTrue);
    expect(resumed.stopwatchElapsed, const Duration(seconds: 25));
    final alreadyRunning = recordMatchEvent(
      match.copyWith(events: const []),
      point(1),
      recordedAt: start.add(const Duration(seconds: 5)),
    );
    expect(alreadyRunning.stopwatchStartedAt, start);
  });

  test('ending a match records an undoable event and pauses the clock', () {
    final start = DateTime(2026, 10, 27, 12);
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
      ],
      stopwatchRunning: true,
      stopwatchElapsed: const Duration(minutes: 4),
      stopwatchStartedAt: start,
    );
    final endEvent = MatchEvent(
      id: 2,
      playerId: null,
      playerName: 'Spiel beendet',
      playerNumber: 0,
      kind: 'match_end',
      category: 'Manuell',
      occurredAt: start.add(const Duration(seconds: 45)),
    );

    final ended = recordMatchEvent(
      match,
      endEvent,
      recordedAt: start.add(const Duration(seconds: 45)),
    );

    expect(matchIsEnded(ended), isTrue);
    expect(ended.stopwatchRunning, isFalse);
    expect(ended.stopwatchElapsed, const Duration(minutes: 4, seconds: 45));
    expect(lastMatchActionEvent(ended)?.kind, 'match_end');
    expect(matchIsEnded(undoLastMatchAction(ended)), isFalse);
  });

  testWidgets('scoring can end and undo a match', (WidgetTester tester) async {
    final database = await databaseFactoryMemory.openDatabase('end-match.db');
    final start = DateTime(2026, 10, 27, 12);
    final match = MatchGame(
      id: 90,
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
      ],
    );
    await tester.runAsync(
      () => MatchStatsRepository(database).save(
        MatchStatsState(matches: [match]),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MatchStatsPage(
          database: database,
          initialMatchId: match.id,
          initialSection: 'scoring',
        ),
      ),
    );
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('end-match-button')));
    await _pumpUi(tester);
    expect(find.text('Spiel beenden?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-end-match')));
    await _pumpUi(tester);
    expect(
      tester
          .widget<FilledButton>(
              find.byKey(const ValueKey('record-point-button')))
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const ValueKey('undo-last-match-action')));
    await _pumpUi(tester);
    expect(
      tester
          .widget<FilledButton>(
              find.byKey(const ValueKey('record-point-button')))
          .onPressed,
      isNotNull,
    );
  });

  test('legacy opponent-error category is normalized', () {
    final event = MatchEvent.fromJson({
      'id': 1,
      'category': 'Gegner Fehler',
    });

    expect(event.category, 'Gegnerfehler');
  });

  test('scoring labels bold the complete README keywords', () {
    const highlightColor = Color(0xFF31A987);
    const markedLabels = <String, String>{
      'Ball ins seitliche Aus': 'seitliche',
      'Ball ins hintere Aus': 'hintere',
      'Ball ins Netz': 'Netz',
      'Ball zu Kurz': 'zu Kurz',
      'Untere Annahme': 'Untere',
      'Obere Annahme': 'Obere',
      'Ball nicht rüber': 'nicht rüber',
      'Unteres Zuspiel': 'Unteres',
      'Oberes Zuspiel': 'Oberes',
    };

    for (final entry in markedLabels.entries) {
      final span = scoringCategoryLabelSpan(
        entry.key,
        highlightColor: highlightColor,
      );
      expect(span.toPlainText(), entry.key);
      expect(span.style?.fontWeight, FontWeight.normal);
      final emphasizedSpan = span.children!
          .whereType<TextSpan>()
          .singleWhere((child) => child.text == entry.value);
      expect(emphasizedSpan.style?.fontWeight, FontWeight.bold);
      expect(emphasizedSpan.style?.color, highlightColor);
    }

    final netzroller = scoringCategoryLabelSpan(
      'Netzroller',
      highlightColor: highlightColor,
    );
    expect(netzroller.toPlainText(), 'Netzroller');
    expect(
      (netzroller.children!.single as TextSpan).style?.color,
      isNull,
    );
  });

  test('rotation follows the selected youth and senior rules', () {
    RotationTeamState team(String prefix) => RotationTeamState(
          players: List<RotationPlayer>.generate(
            6,
            (index) =>
                RotationPlayer(id: '$prefix$index', name: 'Spieler $index'),
          ),
          positions: List<String>.generate(6, (index) => '$prefix$index'),
        );
    final youth = ScoreboardRotationState(
      league: 'U13',
      left: team('l'),
      right: team('r'),
      servingSide: 0,
    );
    final seniors = ScoreboardRotationState(
      league: 'Damen',
      left: team('l'),
      right: team('r'),
      servingSide: 0,
    );

    expect(rotationPlayerCount('U12'), 3);
    expect(rotationPlayerCount('U15'), 4);
    expect(rotationPlayerCount('Herren'), 6);
    expect(youth.afterPoint(0).left.positions, youth.left.positions);
    expect(youth.afterPoint(0).afterPoint(0).left.positions, [
      'l1',
      'l2',
      'l3',
      'l4',
      'l5',
      'l0',
    ]);
    expect(youth.afterPoint(1).servingSide, 1);
    expect(youth.afterPoint(1).right.positions.first, 'r1');
    expect(seniors.afterPoint(0).left.positions, seniors.left.positions);
    expect(seniors.afterPoint(1).left.positions, seniors.left.positions);
    expect(seniors.afterPoint(1).right.positions.first, 'r1');
  });

  test('a team league selects league match type', () {
    expect(matchTypeForTeamLeague('U14'), 'Liga');
    expect(matchTypeForTeamLeague(''), 'Freundschaftsspiel');
  });

  test('rotation court positions follow each league formation', () {
    final threePlayerPositions = rotationCourtPositions('U13');
    expect(threePlayerPositions.map((position) => position.depth), [
      0.22,
      0.76,
      0.22,
    ]);
    expect(threePlayerPositions.map((position) => position.lateral), [
      0.82,
      0.5,
      0.18,
    ]);

    final fourPlayerPositions = rotationCourtPositions('U14');
    expect(fourPlayerPositions.map((position) => position.depth), [
      0.22,
      0.38,
      0.76,
      0.38,
    ]);
    expect(fourPlayerPositions.map((position) => position.lateral), [
      0.5,
      0.82,
      0.5,
      0.18,
    ]);
    final leftPositionFour = rotationCourtScreenPosition(
      fourPlayerPositions[3],
      showOnLeft: true,
    );
    final rightPositionFour = rotationCourtScreenPosition(
      fourPlayerPositions[3],
      showOnLeft: false,
    );
    expect(leftPositionFour.x, closeTo(0.38, 0.001));
    expect(rightPositionFour.x, closeTo(0.62, 0.001));

    final sixPlayerPositions = rotationCourtPositions('Damen');
    expect(sixPlayerPositions.map((position) => position.depth), [
      0.22,
      0.76,
      0.76,
      0.76,
      0.22,
      0.22,
    ]);

    final leftPositionTwo = rotationCourtScreenPosition(
      sixPlayerPositions[1],
      showOnLeft: true,
    );
    final rightPositionTwo = rotationCourtScreenPosition(
      sixPlayerPositions[1],
      showOnLeft: false,
    );
    expect(leftPositionTwo.x + rightPositionTwo.x, 1);
    expect(leftPositionTwo.y + rightPositionTwo.y, 1);
  });

  test('rotation advances our playable team without opponent positions', () {
    const rotation = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(
        players: [
          RotationPlayer(id: 'one', name: 'Ada'),
          RotationPlayer(id: 'two', name: 'Berta'),
          RotationPlayer(id: 'three', name: 'Mara'),
        ],
        positions: ['one', 'two', 'three'],
      ),
      right: RotationTeamState(),
      servingSide: 1,
    );

    final next = rotation.afterPoint(0);

    expect(next.left.positions, ['two', 'three', 'one']);
    expect(next.right.positions, isEmpty);
    expect(next.servingSide, 0);
  });

  testWidgets('rotation setup opens on the court with info as a second page', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database =
        await databaseFactoryMemory.openDatabase('rotation-setup-flow.db');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: RotationSetupPage(database: database),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Aufstellung'), findsOneWidget);
    expect(find.byKey(const ValueKey('rotation-court')), findsOneWidget);
    expect(find.byKey(const ValueKey('save-rotation-setup')), findsOneWidget);
    expect(find.byKey(const ValueKey('cancel-rotation-setup')), findsOneWidget);
    expect(find.byKey(const ValueKey('open-lineup-button')), findsNothing);

    await tester.tap(find.byTooltip('Spielinfos'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Spielinfos'), findsOneWidget);
    expect(find.byKey(const ValueKey('rotation-court')), findsNothing);
    expect(
        find.byKey(const ValueKey('rotation-league-select')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('rotation-team-select-0')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('rotation-team-select-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('save-rotation-setup')), findsOneWidget);

    await tester.tap(find.byTooltip('Zur Aufstellung'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Aufstellung'), findsOneWidget);
    expect(find.byKey(const ValueKey('rotation-court')), findsOneWidget);
    expect(find.text('Bank Blau · 0'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await _pumpUi(tester);
    final serveSelector =
        find.byKey(const ValueKey('rotation-serving-side-select'));
    await tester.ensureVisible(serveSelector);
    expect(
        tester.widget<SegmentedButton<int>>(serveSelector).selected, isEmpty);
    expect(find.byKey(const ValueKey('rotation-bank-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('rotation-bank-1')), findsOneWidget);
  });

  testWidgets('match lineup setup shows one side and returns its orientation', (
    WidgetTester tester,
  ) async {
    final database =
        await databaseFactoryMemory.openDatabase('single-side-setup.db');
    const initial = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(
        players: [
          RotationPlayer(id: 'one', name: 'Ada'),
          RotationPlayer(id: 'two', name: 'Berta'),
          RotationPlayer(id: 'three', name: 'Mara'),
        ],
        positions: ['one', 'two', 'three'],
      ),
      right: RotationTeamState(
        name: 'Gast',
        players: [RotationPlayer(id: 'guest', name: 'Gastspieler')],
        positions: ['guest', null, null],
      ),
      servingSide: 0,
    );
    RotationSetupResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<RotationSetupResult>(
                  MaterialPageRoute(
                    builder: (_) => RotationSetupPage(
                      database: database,
                      initial: initial,
                      singleSideCourt: true,
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _pumpUi(tester);

    expect(find.byKey(const ValueKey('rotation-single-side-selector')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('rotation-position-0-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('rotation-position-1-0')), findsNothing);
    expect(find.byTooltip('Seiten tauschen'), findsNothing);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('rotation-bank-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('rotation-bank-1')), findsNothing);
    await tester.ensureVisible(
        find.byKey(const ValueKey('rotation-serving-side-select')));
    await _pumpUi(tester);
    expect(find.text('Gegner'), findsOneWidget);
    tester
        .widget<SegmentedButton<int>>(
            find.byKey(const ValueKey('rotation-serving-side-select')))
        .onSelectionChanged!({1});
    await tester.ensureVisible(
        find.byKey(const ValueKey('rotation-single-side-selector')));
    await _pumpUi(tester);
    await tester.tap(find.text('Rechts'));
    await tester.tap(find.byTooltip('Spielinfos'));
    await _pumpUi(tester);
    expect(
        find.byKey(const ValueKey('rotation-team-select-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('rotation-team-select-1')), findsNothing);
    await tester.tap(find.byTooltip('Zur Aufstellung'));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('save-rotation-setup')));
    await _pumpUi(tester);

    expect(result?.showOnLeft, isFalse);
    expect(result?.rotation.left.positions, ['one', 'two', 'three']);
    expect(result?.rotation.right.name, 'Gast');
    expect(result?.rotation.right.positions, ['guest', null, null]);
    expect(result?.rotation.servingSide, 1);
  });

  testWidgets('tap a court position to select or bench a player', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database =
        await databaseFactoryMemory.openDatabase('rotation-pick-player.db');
    const starter = RotationPlayer(id: 'starter', name: 'Ada', number: 7);
    const reserve = RotationPlayer(id: 'reserve', name: 'Berta', number: 3);
    const back = RotationPlayer(id: 'back', name: 'Mara', number: 5);
    final initial = ScoreboardRotationState(
      league: 'U13',
      left: const RotationTeamState(
        name: 'Blau',
        players: [starter, reserve, back],
        positions: ['starter', null, 'back'],
      ),
      right: const RotationTeamState(),
      servingSide: 0,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: RotationSetupPage(database: database, initial: initial),
      ),
    );
    await _pumpUi(tester);

    final courtCenterY =
        tester.getRect(find.byKey(const ValueKey('rotation-court'))).center.dy;
    final courtRect =
        tester.getRect(find.byKey(const ValueKey('rotation-court')));
    final leftPositionTwo = tester.getCenter(
      find.byKey(const ValueKey('rotation-position-0-1')),
    );
    final rightPositionTwo = tester.getCenter(
      find.byKey(const ValueKey('rotation-position-1-1')),
    );
    expect(
      leftPositionTwo.dx,
      greaterThan(courtRect.left + courtRect.width * 0.25),
    );
    expect(
      rightPositionTwo.dx,
      lessThan(courtRect.left + courtRect.width * 0.75),
    );
    expect(
      leftPositionTwo.dy + rightPositionTwo.dy,
      closeTo(courtRect.top + courtRect.bottom, 1),
    );
    expect(
      tester.getCenter(find.byKey(const ValueKey('rotation-position-1-0'))).dy,
      lessThan(courtCenterY),
    );

    await tester.tap(find.byKey(const ValueKey('rotation-position-0-0')));
    await _pumpUi(tester);
    final reserveTile = tester.widget<ListTile>(
      find.byKey(const ValueKey('choose-player-0-0-reserve')),
    );
    expect(
      reserveTile.tileColor,
      Theme.of(tester.element(find.byType(RotationSetupPage)))
          .colorScheme
          .secondaryContainer,
    );
    await tester.tap(find.byKey(const ValueKey('choose-player-0-0-back')));
    await _pumpUi(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('rotation-position-0-0')),
        matching: find.text('5'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('rotation-position-0-2')),
        matching: find.text('7'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('rotation-position-0-1')));
    await _pumpUi(tester);
    expect(find.text('Position 2'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('choose-player-0-1-reserve')),
    );
    await _pumpUi(tester);
    expect(find.text('Berta'), findsOneWidget);
    expect(find.text('Bank Blau · 0'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rotation-position-0-1')));
    await _pumpUi(tester);
    await tester.tap(
      find.byKey(const ValueKey('edit-rotation-number-0-reserve')),
    );
    await _pumpUi(tester);
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('rotation-number-input-0-reserve')),
          )
          .initialValue,
      '3',
    );
    await tester.enterText(
      find.byKey(const ValueKey('rotation-number-input-0-reserve')),
      '10',
    );
    await tester.tap(
      find.byKey(const ValueKey('save-rotation-number-0-reserve')),
    );
    await _pumpUi(tester);
    expect(find.text('10'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rotation-position-0-1')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('send-to-bank-0-1')));
    await _pumpUi(tester);
    expect(find.text('Bank Blau · 1'), findsOneWidget);

    final bankPlayer = find.byKey(
      const ValueKey('rotation-bank-player-0-reserve'),
    );
    final courtPosition = find.byKey(
      const ValueKey('rotation-position-0-0'),
    );
    final dragStart = tester.getCenter(bankPlayer);
    final dragEnd = tester.getCenter(courtPosition);
    await tester.timedDragFrom(
      dragStart,
      dragEnd - dragStart,
      const Duration(milliseconds: 500),
    );
    await _pumpUi(tester);
    expect(find.text('Bank Blau · 1'), findsOneWidget);
    expect(
      find.descendant(of: courtPosition, matching: find.text('10')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('rotation-bank-player-0-back')),
      findsOneWidget,
    );

    final activeReserve =
        find.byKey(const ValueKey('rotation-court-player-0-reserve'));
    final activePositionThree =
        find.byKey(const ValueKey('rotation-position-0-2'));
    final activeDragStart = tester.getCenter(activeReserve);
    final activeDragEnd = tester.getCenter(activePositionThree);
    await tester.timedDragFrom(
      activeDragStart,
      activeDragEnd - activeDragStart,
      const Duration(milliseconds: 500),
    );
    await _pumpUi(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('rotation-position-0-0')),
        matching: find.text('7'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: activePositionThree,
        matching: find.text('10'),
      ),
      findsOneWidget,
    );
  });

  test('scoreboard persists the rotation setup and its progress', () async {
    final database =
        await databaseFactoryMemory.openDatabase('rotation-score.db');
    RotationTeamState team(String prefix) => RotationTeamState(
          players: List<RotationPlayer>.generate(
            3,
            (index) =>
                RotationPlayer(id: '$prefix$index', name: '$prefix$index'),
          ),
          positions: List<String>.generate(3, (index) => '$prefix$index'),
        );
    final rotation = ScoreboardRotationState(
      league: 'U13',
      left: team('l'),
      right: team('r'),
      servingSide: 0,
    );
    final state = ScoreboardState.fromJson(
      <String, dynamic>{
        ...ScoreboardState.initial.toJson(),
        'rotationState': rotation.toJson()
      },
    );
    await ScoreboardRepository(database).save(
      state,
    );
    final loaded = (await ScoreboardRepository(database).load()).rotationState!;
    expect(loaded.left.positions, ['l0', 'l1', 'l2']);
    final afterTwoPoints = loaded.afterPoint(0).afterPoint(0);
    await ScoreboardRepository(database).save(
      ScoreboardState.fromJson(
        <String, dynamic>{
          ...state.toJson(),
          'leftPoints': 2,
          'rotationState': afterTwoPoints.toJson(),
        },
      ),
    );
    final progressed =
        (await ScoreboardRepository(database).load()).rotationState!;
    expect(progressed.left.positions, ['l1', 'l2', 'l0']);
    expect(progressed.consecutiveServePoints, 0);
    expect(loaded.left.positions, ['l0', 'l1', 'l2']);
  });

  testWidgets('Settings page shows typography controls', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: SettingsPage(initial: AppSettings.defaults)),
    );

    expect(find.text('Einstellungen'), findsOneWidget);
    expect(find.text('Schriftart'), findsOneWidget);
    expect(find.text('Speichern'), findsOneWidget);
  });

  test('Settings repository migrates the default font once', () async {
    final database = await databaseFactoryMemory.openDatabase(
      'settings-migration.db',
    );
    final repository = SettingsRepository(database);

    final migratedSettings = await repository.load();

    expect(migratedSettings.fontFamily, 'Ubuntu');
  });

  test('Team export payload contains one team', () {
    final team = Team(
      id: 7,
      name: 'SV Beispiel',
      players: const [
        TeamPlayer(
          id: 1,
          name: 'Ada',
          number: 12,
          birthDate: null,
          position: 'Mitte',
          profile: 'Stark am Netz',
        ),
      ],
      coaches: const [
        TeamCoach(
          id: 2,
          name: 'Mara',
          profile: 'Cheftrainerin',
          birthDate: null,
          position: 'Trainerin',
        ),
      ],
    );

    final payload = AppBackupService.buildTeamBackup(team);

    expect(payload['type'], 'team');
    expect(payload['team'], isA<Map<String, dynamic>>());
    expect((payload['team'] as Map<String, dynamic>)['name'], 'SV Beispiel');
  });

  test('team bundle includes linked records and app-wide board data', () async {
    final database = await databaseFactoryMemory.openDatabase('team-bundle.db');
    const team = Team(
      id: 7,
      name: 'SV Beispiel',
      players: [
        TeamPlayer(
          id: 1,
          name: 'Ada',
          number: 7,
          birthDate: null,
          position: 'Zuspiel',
          profile: '',
          personId: 100,
        ),
      ],
      coaches: [],
    );
    const otherTeam = Team(id: 8, name: 'Team Fremd', players: [], coaches: []);
    await TeamsRepository(database).save([team, otherTeam]);
    await PeopleRepository(database).save(const [
      LocalPerson(id: 100, memberNumber: 1, name: 'Ada'),
      LocalPerson(id: 101, memberNumber: 2, name: 'Gast'),
      LocalPerson(id: 102, memberNumber: 3, name: 'Nicht dabei'),
    ]);
    await MatchStatsRepository(database).save(
      MatchStatsState(
        matches: [
          MatchGame(
            id: 1,
            createdAt: DateTime(2026),
            location: 'Halle',
            opponentTeam: 'Team Rot',
            matchDateTime: DateTime(2026),
            matchTag: '',
            matchType: 'Liga',
            teamId: 7,
            players: const [],
            events: const [],
          ),
          MatchGame(
            id: 2,
            createdAt: DateTime(2026),
            location: 'Halle',
            opponentTeam: 'Team Blau',
            matchDateTime: DateTime(2026),
            matchTag: '',
            matchType: 'Liga',
            teamId: 8,
            players: const [],
            events: const [],
          ),
        ],
      ),
    );
    await StoreRef<String, Map<String, dynamic>>('training')
        .record('sessions')
        .put(database, {
      'sessions': [
        {
          'id': 11,
          'teamId': 7,
          'teamIds': [7],
          'trainingPlanIds': [21],
          'guests': ['Gast'],
          'exercises': [
            {'id': 31},
          ],
        },
        {
          'id': 12,
          'teamId': 8,
          'teamIds': [8],
          'trainingPlanIds': [22],
          'exercises': [
            {'id': 32},
          ],
        },
      ],
    });
    await StoreRef<String, Map<String, dynamic>>('training_plans')
        .record('plans')
        .put(database, {
      'plans': [
        {'id': 21, 'topic': 'Aufschlag'},
        {'id': 22, 'topic': 'Fremder Plan'},
      ],
    });
    await StoreRef<String, Map<String, dynamic>>('training_exercises')
        .record('exercises')
        .put(database, {
      'exercises': [
        {'id': 31, 'title': 'Annahme'},
        {'id': 32, 'title': 'Andere Übung'},
      ],
    });
    await StoreRef<String, Map<String, dynamic>>('scoreboard')
        .record('current')
        .put(database, {'leftPoints': 5});
    await StoreRef<String, Map<String, dynamic>>('scoreboard')
        .record('snapshots')
        .put(database, {
      'items': [
        {'id': 'snapshot-1', 'name': 'Spielstand'},
      ],
    });
    await StoreRef<String, Map<String, dynamic>>('tactics')
        .record('board')
        .put(database, {
      'pages': [
        {'note': 'Aufstellung'},
      ],
      'tactics': [
        {'id': 41, 'name': 'Block'},
      ],
    });

    final bundle = await AppBackupService.buildTeamBundle(database, team);
    List<Map> records(Object? section, String key) =>
        ((section as Map<String, dynamic>)[key] as List).cast<Map>();

    expect(bundle['type'], 'team-bundle');
    expect(bundle['teams'], hasLength(1));
    expect(records(bundle['matchStats'], 'matches').map((item) => item['id']),
        [1]);
    expect(records(bundle['training'], 'sessions').map((item) => item['id']),
        [11]);
    expect(records(bundle['trainingPlans'], 'plans').map((item) => item['id']),
        [21]);
    expect(
        records(bundle['trainingExercises'], 'exercises')
            .map((item) => item['id']),
        [31]);
    expect(records(bundle['people'], 'people').map((item) => item['id']),
        [100, 101]);
    expect(bundle['scoreboard'], isA<Map<String, dynamic>>());
    expect(bundle['tactics'], isA<Map<String, dynamic>>());
  });

  testWidgets('import merge prefers newer records and asks on unknown dates', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('ready'))),
    );
    final context = tester.element(find.text('ready'));
    final newer = await AppBackupService.mergeImportRecords(
      context,
      [
        {'id': 1, 'name': 'Local', 'updatedAtMillis': 10},
      ],
      [
        {'id': 1, 'name': 'Import', 'updatedAtMillis': 20},
      ],
      kind: 'Testdaten',
    );
    expect(newer.single['name'], 'Import');
    final older = await AppBackupService.mergeImportRecords(
      context,
      [
        {'id': 1, 'name': 'Neu', 'updatedAtMillis': 20},
      ],
      [
        {'id': 1, 'name': 'Alt', 'updatedAtMillis': 10},
      ],
      kind: 'Testdaten',
    );
    expect(older.single['name'], 'Neu');

    final unresolved = AppBackupService.mergeImportRecords(
      context,
      [
        {'id': 1, 'name': 'Vorhanden'},
      ],
      [
        {'id': 1, 'name': 'Import'},
      ],
      kind: 'Team',
    );
    await tester.pumpAndSettle();
    expect(find.text('Doppelte Daten: Team'), findsOneWidget);
    await tester.tap(find.text('Import übernehmen'));
    await tester.pumpAndSettle();
    expect((await unresolved).single['name'], 'Import');
  });

  testWidgets('complete backup exports and merges all persistent app stores', (
    WidgetTester tester,
  ) async {
    final source =
        await databaseFactoryMemory.openDatabase('full-backup-source.db');
    final destination =
        await databaseFactoryMemory.openDatabase('full-backup-destination.db');
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('backup-ready'))),
    );
    final context = tester.element(find.text('backup-ready'));
    final settingsStore = StoreRef<String, Map<String, dynamic>>('settings');
    final homeStore = StoreRef<String, Map<String, dynamic>>('home');
    final arcadeStore = StoreRef<String, Map<String, dynamic>>('arcade');
    await tester.runAsync(() async {
      await settingsStore.record('app').put(source, {
        'fontFamily': 'Ubuntu',
        'highlightColorValue': 0xFF31A987,
      });
      await homeStore.record('state').put(source, {
        'hiddenMatchIds': [11],
      });
      await arcadeStore.record('state').put(source, {
        'lastPlayerName': 'IMPORT',
        'highscores': [
          {
            'name': 'IMPORT',
            'setsFor': 3,
            'setsAgainst': 1,
            'pointsFor': 50,
            'pointsAgainst': 40,
          },
        ],
      });
      await homeStore.record('state').put(destination, {
        'hiddenMatchIds': [22],
      });
      await arcadeStore.record('state').put(destination, {
        'lastPlayerName': 'LOCAL',
        'highscores': [
          {
            'name': 'LOCAL',
            'setsFor': 2,
            'setsAgainst': 1,
            'pointsFor': 45,
            'pointsAgainst': 38,
          },
        ],
      });
    });

    final backup = await tester.runAsync(
      () => AppBackupService.buildFullBackup(source),
    );
    expect(backup, isNotNull);
    expect(backup!['type'], 'full');
    expect(backup.containsKey('teams'), isTrue);
    expect(backup.containsKey('matchStats'), isTrue);
    expect(backup.containsKey('settings'), isTrue);
    expect(backup.containsKey('home'), isTrue);
    expect(backup.containsKey('arcade'), isTrue);

    final imported = await tester.runAsync(
      () => AppBackupService.importVaceBytes(
        context,
        destination,
        Uint8List.fromList(
          utf8.encode(AppBackupService.encodeBackup(backup)),
        ),
      ),
    );
    expect(imported, isTrue);
    final mergedState = await tester.runAsync(() async {
      return (
        settings: await settingsStore.record('app').get(destination),
        home: await homeStore.record('state').get(destination),
        arcade: await arcadeStore.record('state').get(destination),
      );
    });
    expect(mergedState?.settings?['fontFamily'], 'Ubuntu');
    expect(mergedState?.home?['hiddenMatchIds'], [11, 22]);
    final highScores = mergedState?.arcade?['highscores'] as List;
    expect(highScores.map((entry) => (entry as Map)['name']), [
      'IMPORT',
      'LOCAL',
    ]);
    expect(mergedState?.arcade?['lastPlayerName'], 'LOCAL');
  });

  test('Match export payload contains one match', () {
    final match = MatchGame(
      id: 11,
      createdAt: DateTime(2026),
      location: 'Halle A',
      opponentTeam: 'Team B',
      matchDateTime: DateTime(2026),
      matchTag: 'Finale',
      matchType: 'Liga',
      teamId: null,
      coaches: const [],
      players: const [],
      events: const [],
    );

    final payload = AppBackupService.buildMatchBackup(match);

    expect(payload['type'], 'match');
    expect(payload['match'], isA<Map<String, dynamic>>());
    expect(
        (payload['match'] as Map<String, dynamic>)['opponentTeam'], 'Team B');
  });

  testWidgets('Arcade page moves the player on drag', (
    WidgetTester tester,
  ) async {
    final database = await databaseFactoryMemory.openDatabase('arcade.db');
    await tester.pumpWidget(
      MaterialApp(home: ArcadePage(database: database)),
    );
    await tester.pump(const Duration(milliseconds: 150));

    final state = tester.state(find.byType(ArcadePage)) as dynamic;
    state.model.startGame();
    await tester.pump(const Duration(milliseconds: 150));

    final before = state.model.player.x as double;
    await tester.drag(
      find.byKey(const ValueKey('arcade-court-gesture')),
      const Offset(140, 0),
    );
    await tester.pump(const Duration(milliseconds: 16));

    expect(state.model.player.x as double, greaterThan(before));
  });

  testWidgets('Tactics board adds a colored point',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = await databaseFactoryMemory.openDatabase('tactics.db');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: TacticsPage(database: database),
      ),
    );
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('new-tactic-button')));
    await _pumpUi(tester);
    await tester.enterText(
      find.byKey(const ValueKey('tactic-name-input')),
      'Aufschlag',
    );
    await tester.tap(find.text('Erstellen'));
    await _pumpUi(tester);
    final board = find.byKey(const ValueKey('tactics-board'));
    expect(board, findsOneWidget);
    await tester.tap(board);
    await _pumpUi(tester);
    await tester.tap(find.byTooltip('Feld ins Querformat drehen'));
    await _pumpUi(tester);
    expect(find.byTooltip('Feld ins Hochformat drehen'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.remove));
    await _pumpUi(tester);
    await tester.dragFrom(const Offset(200, 300), const Offset(80, 40));
    await _pumpUi(tester);
    await tester.tap(find.byIcon(Icons.arrow_forward));
    await _pumpUi(tester);
    await tester.dragFrom(const Offset(240, 420), const Offset(-70, 30));
    await _pumpUi(tester);
    await tester.drag(board, const Offset(32, 24));
    await _pumpUi(tester);
    expect(find.text('Taktiktafel'), findsOneWidget);
  });

  testWidgets('Tactics board deletes the selected object with delete key', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = await databaseFactoryMemory.openDatabase('tactics-del.db');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: TacticsPage(database: database),
      ),
    );
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('new-tactic-button')));
    await _pumpUi(tester);
    await tester.enterText(
      find.byKey(const ValueKey('tactic-name-input')),
      'Löschen',
    );
    await tester.tap(find.text('Erstellen'));
    await _pumpUi(tester);
    final board = find.byKey(const ValueKey('tactics-board'));
    await tester.tap(find.byIcon(Icons.circle));
    await tester.tap(board, warnIfMissed: false);
    await _pumpUi(tester);
    await tester.tap(find.byIcon(Icons.pan_tool_outlined));
    await tester.tap(board, warnIfMissed: false);
    await _pumpUi(tester);

    expect(
      find.byTooltip('Ausgewähltes Objekt löschen'),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await _pumpUi(tester);
    await tester.tap(find.text('Löschen').last);
    await _pumpUi(tester);

    expect(
      find.byTooltip('Ausgewähltes Objekt löschen'),
      findsNothing,
    );
  });

  testWidgets('Scoreboard awards and undoes a point with vertical swipes', (
    WidgetTester tester,
  ) async {
    final database = await databaseFactoryMemory.openDatabase('test1.db');
    await tester.pumpWidget(
      MaterialApp(home: ScoreboardPage(database: database)),
    );
    await _pumpUi(tester);

    final blueScore = find.byKey(const ValueKey('blau-score-panel'));
    expect(blueScore, findsOneWidget);

    await tester.fling(blueScore, const Offset(0, 300), 1000);
    await _pumpUi(tester);
    expect(
      find.descendant(of: blueScore, matching: find.text('1')),
      findsOneWidget,
    );

    await tester.fling(blueScore, const Offset(0, -300), 1000);
    await _pumpUi(tester);
    expect(
      find.descendant(of: blueScore, matching: find.text('0')),
      findsOneWidget,
    );
  });

  testWidgets('Scoreboard starts stopwatch automatically on first point', (
    WidgetTester tester,
  ) async {
    final database = await databaseFactoryMemory.openDatabase('stopwatch.db');
    await tester.pumpWidget(
      MaterialApp(home: ScoreboardPage(database: database)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final blueScore = find.byKey(const ValueKey('blau-score-panel'));
    await tester.fling(blueScore, const Offset(0, 300), 1000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final persisted = await ScoreboardRepository(database).load();
    expect(persisted.leftPoints, 1);
    expect(persisted.stopwatchRunning, isTrue);
    expect(persisted.stopwatchStartedAt, isNotNull);
    expect(persisted.stopwatchElapsed, Duration.zero);
  });

  testWidgets('Scoreboard can save and reload an old point state', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final database = await databaseFactoryMemory.openDatabase('snapshot.db');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: ScoreboardPage(database: database),
      ),
    );
    await _pumpUi(tester);

    final blueScore = find.byKey(const ValueKey('blau-score-panel'));

    await tester.fling(blueScore, const Offset(0, 300), 1000);
    await _pumpUi(tester);
    expect(
      find.descendant(of: blueScore, matching: find.text('1')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('save-scoreboard-button')));
    await _pumpUi(tester);
    await tester.enterText(find.byType(TextField), 'Erster Stand');
    await tester.tap(find.text('Speichern'));
    await _pumpUi(tester);

    await tester.fling(blueScore, const Offset(0, 300), 1000);
    await _pumpUi(tester);
    expect(
      find.descendant(of: blueScore, matching: find.text('2')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('load-scoreboard-button')));
    await _pumpUi(tester);
    final savedSnapshot = find.text('Erster Stand');
    await tester.scrollUntilVisible(
      savedSnapshot,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(savedSnapshot);
    await _pumpUi(tester);
    await tester.tap(find.text('Laden'));
    await _pumpUi(tester);

    expect(
      find.descendant(of: blueScore, matching: find.text('1')),
      findsOneWidget,
    );
  });

  test('Scoreboard can delete a saved point state', () async {
    final database =
        await databaseFactoryMemory.openDatabase('snapshot-del.db');
    final repository = ScoreboardRepository(database);

    await repository.saveSnapshot(
      ScoreboardSnapshot(
        id: '1',
        name: 'Loeschtest',
        savedAt: DateTime(2026),
        state: ScoreboardState.initial,
      ),
    );

    expect((await repository.loadSnapshots()).length, 1);

    await repository.deleteSnapshot('1');

    expect(await repository.loadSnapshots(), isEmpty);
  });

  testWidgets('Scoreboard swaps sides with a horizontal swipe', (
    WidgetTester tester,
  ) async {
    final database = await databaseFactoryMemory.openDatabase('test2.db');
    await tester.pumpWidget(
      MaterialApp(home: ScoreboardPage(database: database)),
    );
    await _pumpUi(tester);

    final setScoreArea = find.byKey(const ValueKey('set-score-area'));
    await tester.fling(setScoreArea, const Offset(300, 0), 1000);
    await _pumpUi(tester);

    expect(find.byKey(const ValueKey('rot-set-panel')), findsOneWidget);
  });

  testWidgets('Scoreboard keeps match points square', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final database = await databaseFactoryMemory.openDatabase('test2-score.db');
    await tester.pumpWidget(
      MaterialApp(home: ScoreboardPage(database: database)),
    );
    await _pumpUi(tester);

    final blueScore = find.byKey(const ValueKey('blau-score-panel'));
    final redScore = find.byKey(const ValueKey('rot-score-panel'));

    final blueRect = tester.getRect(blueScore);
    final redRect = tester.getRect(redScore);

    expect((blueRect.width - blueRect.height).abs(), lessThan(1.0));
    expect((redRect.width - redRect.height).abs(), lessThan(1.0));
  });

  testWidgets('Scoreboard keeps set points centered and square', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final database =
        await databaseFactoryMemory.openDatabase('test2-layout.db');
    await tester.pumpWidget(
      MaterialApp(home: ScoreboardPage(database: database)),
    );
    await _pumpUi(tester);

    final setArea = find.byKey(const ValueKey('set-score-area'));
    final blueSet = find.byKey(const ValueKey('blau-set-panel'));
    final redSet = find.byKey(const ValueKey('rot-set-panel'));

    final blueRect = tester.getRect(blueSet);
    final redRect = tester.getRect(redSet);
    final areaRect = tester.getRect(setArea);

    expect((blueRect.width - blueRect.height).abs(), lessThan(1.0));
    expect((redRect.width - redRect.height).abs(), lessThan(1.0));
    expect((areaRect.center.dx - 640).abs(), lessThan(45.0));
  });

  testWidgets('Undoing a set restores the previous point score', (
    WidgetTester tester,
  ) async {
    final database = await databaseFactoryMemory.openDatabase('test3.db');
    await tester.pumpWidget(
      MaterialApp(home: ScoreboardPage(database: database)),
    );
    await _pumpUi(tester);

    final blueScore = find.byKey(const ValueKey('blau-score-panel'));
    await tester.fling(blueScore, const Offset(0, 300), 1000);
    await _pumpUi(tester);

    final blueSet = find.byKey(const ValueKey('blau-set-panel'));
    await tester.fling(blueSet, const Offset(0, 300), 1000);
    await _pumpUi(tester);
    await tester.tap(find.text('Satz beenden'));
    await _pumpUi(tester);

    expect(
      find.descendant(of: blueScore, matching: find.text('0')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: blueSet, matching: find.text('1')),
      findsOneWidget,
    );

    await tester.fling(blueSet, const Offset(0, -300), 1000);
    await _pumpUi(tester);

    expect(
      find.descendant(of: blueScore, matching: find.text('1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: blueSet, matching: find.text('0')),
      findsOneWidget,
    );
  });

  testWidgets('Scoreboard starts a 30 second timeout and counts it down', (
    WidgetTester tester,
  ) async {
    final database =
        await databaseFactoryMemory.openDatabase('test-timeout.db');
    await tester.pumpWidget(
      MaterialApp(home: ScoreboardPage(database: database)),
    );
    await _pumpUi(tester);

    final blueTimeout = find.byKey(const ValueKey('blue-timeout-button'));
    expect(blueTimeout, findsOneWidget);

    await tester.tap(blueTimeout);
    await tester.pump();

    expect(find.byKey(const ValueKey('blue-timeout-count')), findsOneWidget);
    expect(
      find.descendant(
        of: blueTimeout,
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: blueTimeout,
        matching: find.textContaining('00:30'),
      ),
      findsOneWidget,
    );

    await tester.tap(blueTimeout);
    await _pumpUi(tester);

    expect(find.text('Auszeit beenden?'), findsOneWidget);
    await tester.tap(find.text('Zurücknehmen'));
    await _pumpUi(tester);

    expect(find.textContaining('00:30'), findsNothing);
    expect(
      find.descendant(
        of: blueTimeout,
        matching: find.text('0'),
      ),
      findsOneWidget,
    );

    await tester.tap(blueTimeout);
    await tester.pump();
    await tester.tap(blueTimeout);
    await _pumpUi(tester);

    expect(find.text('Auszeit beenden?'), findsOneWidget);
    await tester.tap(find.text('Beenden'));
    await _pumpUi(tester);

    expect(
      find.descendant(
        of: blueTimeout,
        matching: find.text('1'),
      ),
      findsOneWidget,
    );

    await tester.tap(blueTimeout);
    await tester.pump();
    await tester.tap(blueTimeout);
    await _pumpUi(tester);
    await tester.tap(find.text('Beenden'));
    await _pumpUi(tester);

    expect(
      find.descendant(
        of: blueTimeout,
        matching: find.text('2'),
      ),
      findsOneWidget,
    );

    await tester.tap(blueTimeout);
    await _pumpUi(tester);
    expect(find.text('Auszeit beenden?'), findsNothing);

    final blueSet = find.byKey(const ValueKey('blau-set-panel'));
    await tester.fling(blueSet, const Offset(0, 300), 1000);
    await _pumpUi(tester);
    await tester.tap(find.text('Satz beenden'));
    await _pumpUi(tester);

    expect(find.byKey(const ValueKey('blue-timeout-count')), findsOneWidget);
    expect(
      find.descendant(
        of: blueTimeout,
        matching: find.byKey(const ValueKey('blue-timeout-count')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('scoreboard saves its lineup setup result',
      (WidgetTester tester) async {
    final database =
        await databaseFactoryMemory.openDatabase('scoreboard-lineup-result.db');
    addTearDown(database.close);
    await tester
        .pumpWidget(MaterialApp(home: ScoreboardPage(database: database)));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('rotation-setup-button')));
    await _pumpUi(tester);
    expect(find.byType(RotationSetupPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('save-rotation-setup')));
    await tester.pumpAndSettle();
    expect(find.byType(RotationSetupPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Scoreboard timeout buttons are taller in landscape', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final database = await databaseFactoryMemory.openDatabase('landscape.db');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: ScoreboardPage(database: database),
      ),
    );
    await _pumpUi(tester);

    final setupButton = find.byKey(const ValueKey('rotation-setup-button'));
    expect(setupButton, findsOneWidget);
    expect(tester.getCenter(setupButton).dy, lessThan(60));

    final blueTimeout = find.byKey(const ValueKey('blue-timeout-button'));
    expect(blueTimeout, findsOneWidget);

    final blueScore = find.byKey(const ValueKey('blau-score-panel'));
    final blueSet = find.byKey(const ValueKey('blau-set-panel'));
    expect(blueScore, findsOneWidget);
    expect(blueSet, findsOneWidget);

    final scoreSize = tester.getSize(blueScore);
    final setSize = tester.getSize(blueSet);
    expect(scoreSize.width, greaterThan(setSize.width));
    expect(
      tester.getTopLeft(blueSet).dx - tester.getTopRight(blueScore).dx,
      lessThan(36),
    );

    final size = tester.getSize(blueTimeout);
    expect(size.height, greaterThan(40));
    expect((size.width - size.height).abs(), lessThan(1.0));

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpUi(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: ScoreboardPage(database: database),
      ),
    );
    await _pumpUi(tester);
    final androidSetupButton =
        find.byKey(const ValueKey('rotation-setup-button'));
    expect(androidSetupButton, findsOneWidget);
    expect(tester.getCenter(androidSetupButton).dy, lessThan(100));
  });

  testWidgets('Scoreboard timeout buttons stay fixed-size squares', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final database =
        await databaseFactoryMemory.openDatabase('timeout-square.db');
    await tester.pumpWidget(
      MaterialApp(home: ScoreboardPage(database: database)),
    );
    await _pumpUi(tester);

    final blueTimeout = find.byKey(const ValueKey('blue-timeout-button'));
    final redTimeout = find.byKey(const ValueKey('red-timeout-button'));

    final blueSize = tester.getSize(blueTimeout);
    final redSize = tester.getSize(redTimeout);
    final blueSet = find.byKey(const ValueKey('blau-set-panel'));
    final setSize = tester.getSize(blueSet);

    expect((blueSize.width - blueSize.height).abs(), lessThan(1.0));
    expect((redSize.width - redSize.height).abs(), lessThan(1.0));
    expect((blueSize.width - setSize.width).abs(), lessThan(1.0));
    expect((redSize.width - setSize.width).abs(), lessThan(1.0));
  });

  testWidgets('Scoreboard stacks the score panels vertically in portrait', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final database = await databaseFactoryMemory.openDatabase('portrait.db');
    await tester.pumpWidget(
      MaterialApp(home: ScoreboardPage(database: database)),
    );
    await _pumpUi(tester);

    final blueScore = find.byKey(const ValueKey('blau-score-panel'));
    final redScore = find.byKey(const ValueKey('rot-score-panel'));
    final setArea = find.byKey(const ValueKey('set-score-area'));

    final blueRect = tester.getRect(blueScore);
    final redRect = tester.getRect(redScore);
    final setRect = tester.getRect(setArea);

    expect(blueRect.center.dy, lessThan(setRect.top));
    expect(setRect.bottom, lessThan(redRect.center.dy));
    expect(blueRect.width, greaterThan(blueRect.height * 0.8));
    expect(redRect.width, greaterThan(redRect.height * 0.8));
  });

  testWidgets('Scoreboard opens set history on a separate page', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final database = await databaseFactoryMemory.openDatabase('history.db');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: ScoreboardPage(database: database),
      ),
    );
    await _pumpUi(tester);

    final blueScore = find.byKey(const ValueKey('blau-score-panel'));
    await tester.fling(blueScore, const Offset(0, 300), 1000);
    await _pumpUi(tester);

    final blueSet = find.byKey(const ValueKey('blau-set-panel'));
    await tester.fling(blueSet, const Offset(0, 300), 1000);
    await _pumpUi(tester);
    await tester.tap(find.text('Satz beenden'));
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('history-appbar-button')));
    await _pumpUi(tester);

    expect(find.text('Satzpunkte'), findsOneWidget);
    expect(find.text('Verlauf'), findsOneWidget);
    expect(find.text('Zeit'), findsOneWidget);
    expect(find.text('Aktion'), findsOneWidget);
    expect(find.text('Punkt blau'), findsOneWidget);
    expect(find.text('Satz beendet blau'), findsOneWidget);
    expect(find.text('1:0'), findsOneWidget);

    expect(
      tester.getTopLeft(find.text('Satzpunkte')).dy,
      lessThan(tester.getTopLeft(find.text('Verlauf')).dy),
    );
  });

  test('Scoreboard reset clears history entries', () async {
    final database = await databaseFactoryMemory.openDatabase('reset.db');
    final repository = ScoreboardRepository(database);

    await repository.save(
      ScoreboardState(
        leftPoints: 3,
        rightPoints: 2,
        leftSets: 1,
        rightSets: 0,
        leftTimeouts: 1,
        rightTimeouts: 2,
        leftColor: ScoreboardState.defaultLeftColor,
        rightColor: ScoreboardState.defaultRightColor,
        stopwatchElapsed: Duration(seconds: 12),
        stopwatchRunning: true,
        stopwatchStartedAt: null,
        timeoutSide: null,
        timeoutStartedAt: null,
        completedSets: <SetResult>[
          SetResult(
            leftPoints: 25,
            rightPoints: 18,
            winnerColor: ScoreboardState.defaultLeftColor,
            wonAt: DateTime.fromMillisecondsSinceEpoch(1),
            stopwatchAt: Duration(seconds: 31),
          ),
        ],
        historyEntries: <ScoreboardHistoryEntry>[
          ScoreboardHistoryEntry(
            action: 'Punkt blau',
            occurredAt: DateTime.fromMillisecondsSinceEpoch(2),
            stopwatchAt: Duration(seconds: 3),
            color: ScoreboardState.defaultLeftColor,
          ),
        ],
      ),
    );

    await repository.save(ScoreboardState.initial);

    final persisted = await repository.load();
    expect(persisted.historyEntries, isEmpty);
    expect(persisted.completedSets, isEmpty);
    expect(persisted.leftPoints, 0);
    expect(persisted.rightPoints, 0);
  });

  testWidgets('long press selects multiple scorers in the player picker', (
    WidgetTester tester,
  ) async {
    List<MatchPlayer>? selectedPlayers;
    var multiSelectStarted = false;
    await tester.pumpWidget(
      MaterialApp(
        home: MatchScorerSelectionView(
          players: const [
            MatchPlayer(id: 1, name: 'Ada', number: 7),
            MatchPlayer(id: 2, name: 'Berta', number: 8),
          ],
          countdownProgress: 0.5,
          displayPlayerName: (player) => player.name,
          onBack: () {},
          onBookUnknown: () {},
          onSelectSpecial: (_) {},
          onSelectPlayer: (_) {},
          onSelectPlayers: (players) => selectedPlayers = players,
          onMultiSelectStarted: () => multiSelectStarted = true,
        ),
      ),
    );
    await tester.pump();

    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0.5,
    );

    await tester.longPress(find.byKey(const ValueKey('select-player-1')));
    await tester.pump();
    expect(multiSelectStarted, isTrue);
    expect(
      tester
          .widget<Checkbox>(
            find.byKey(const ValueKey('select-multiple-player-1')),
          )
          .value,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('select-player-2')));
    await tester.pump();
    expect(
      tester
          .widget<Checkbox>(
            find.byKey(const ValueKey('select-multiple-player-2')),
          )
          .value,
      isTrue,
    );
    await tester.tap(
      find.byKey(const ValueKey('continue-multi-scorer-selection')),
    );
    await tester.pump();
    expect(selectedPlayers?.map((player) => player.id), [1, 2]);
  });

  test('one scoring event can credit multiple players', () {
    final event = MatchEvent(
      id: 1,
      playerId: 1,
      playerIds: const [1, 2],
      playerName: 'Ada, Berta',
      playerNumber: 7,
      kind: 'point',
      category: 'Block',
      occurredAt: DateTime(2026, 10, 1, 18),
    );
    final restored = MatchEvent.fromJson(event.toJson());

    expect(restored.scorerIds, [1, 2]);
    final match = MatchGame(
      id: 42,
      createdAt: DateTime(2026, 10, 1),
      location: '',
      opponentTeam: 'Team Blau',
      matchDateTime: DateTime(2026, 10, 1, 18),
      matchTag: '',
      matchType: 'Liga',
      players: const [
        MatchPlayer(id: 1, name: 'Ada', number: 7),
        MatchPlayer(id: 2, name: 'Berta', number: 8),
        MatchPlayer(id: 3, name: 'Cara', number: 10),
      ],
      events: [restored],
    );
    final combined = combineMatchesForStatistics([match]);

    expect(combined.events, hasLength(1));
    expect(combined.events.single.scorerIds, [1, 2]);
  });

  test('substitution events retain both player identities', () {
    final event = MatchEvent(
      id: 3,
      playerId: 2,
      playerName: 'Berta',
      playerNumber: 8,
      kind: 'substitution',
      category: 'Spielerwechsel',
      occurredAt: DateTime(2026, 10, 1, 18),
      rotationPosition: 3,
      replacedPlayerId: 1,
      replacedPlayerName: 'Ada',
      replacedPlayerNumber: 7,
    );
    final restored = MatchEvent.fromJson(event.toJson());
    final match = MatchGame(
      id: 43,
      createdAt: DateTime(2026, 10, 1),
      location: '',
      opponentTeam: 'Team Blau',
      matchDateTime: DateTime(2026, 10, 1, 18),
      matchTag: '',
      matchType: 'Liga',
      players: const [
        MatchPlayer(id: 1, name: 'Ada', number: 7),
        MatchPlayer(id: 2, name: 'Berta', number: 8),
        MatchPlayer(id: 3, name: 'Cara', number: 10),
      ],
      events: [restored],
    );

    expect(restored.replacedPlayerId, 1);
    expect(restored.replacedPlayerName, 'Ada');
    expect(restored.replacedPlayerNumber, 7);
    final combined = combineMatchesForStatistics([match]);
    expect(combined.events.single.replacedPlayerName, 'Ada');
    expect(combined.events.single.replacedPlayerNumber, 7);
  });

  testWidgets(
      'Match statistics page allows creating a match and recording a point', (
    WidgetTester tester,
  ) async {
    final database = await databaseFactoryMemory.openDatabase('test4.db');
    await tester
        .pumpWidget(MaterialApp(home: MatchStatsPage(database: database)));
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await _pumpUi(tester);

    await tester.enterText(
      find.byKey(const ValueKey('match-location-input')),
      'Halle A',
    );
    await tester.enterText(
      find.byKey(const ValueKey('match-opponent-input')),
      'Team B',
    );
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await _pumpUi(tester);
    await tester.tap(find.text('Spielbericht'));
    await _pumpUi(tester);
    final matchReport = find.byKey(const ValueKey('match-report-input'));
    await tester.enterText(matchReport, 'Starker Auftakt, hart umkämpft.');
    await _pumpUi(tester);
    await tester.tap(find.byTooltip('Zur Spielübersicht'));
    await _pumpUi(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
    await _pumpUi(tester);
    expect(find.text('Export'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
    await _pumpUi(tester);
    await tester.tap(find.text('Punktewertung'));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('scoring-more-menu')));
    await _pumpUi(tester);
    await tester.tap(find.text('Spielbericht'));
    await _pumpUi(tester);
    expect(
      tester.widget<TextField>(matchReport).controller?.text,
      'Starker Auftakt, hart umkämpft.',
    );
    await tester.tap(find.byTooltip('Zur Punktewertung'));
    await _pumpUi(tester);
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await _pumpUi(tester);
    await tester.tap(find.text('Spielinfos'));
    await _pumpUi(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
    await _pumpUi(tester);

    await tester.enterText(
      find.byKey(const ValueKey('player-name-input')),
      'Ada',
    );
    await tester.enterText(
      find.byKey(const ValueKey('player-number-input')),
      '7',
    );
    await tester.tap(find.byKey(const ValueKey('add-player-button')));
    await _pumpUi(tester);
    final editPlayerButton = find.byTooltip('Spieler bearbeiten');
    await tester.ensureVisible(editPlayerButton);
    await tester.tap(editPlayerButton);
    await _pumpUi(tester);
    await tester.enterText(
      find.byKey(const ValueKey('player-name-input')),
      'Ada Neu',
    );
    await tester.enterText(
      find.byKey(const ValueKey('player-number-input')),
      '9',
    );
    await tester.tap(find.byKey(const ValueKey('add-player-button')));
    await _pumpUi(tester);
    expect(find.text('Ada Neu'), findsOneWidget);
    expect(find.text('Trikot 9'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await _pumpUi(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
    await _pumpUi(tester);
    await tester.tap(find.text('Punktewertung'));
    await _pumpUi(tester);

    final rotationSetupButton =
        find.byKey(const ValueKey('match-rotation-setup-button'));
    await tester.ensureVisible(rotationSetupButton);
    await tester.tap(rotationSetupButton);
    await _pumpUi(tester);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -500));
    await _pumpUi(tester);
    final lineupServeLabel = find.text('Wer hat Aufschlag?');
    await tester.ensureVisible(lineupServeLabel);
    await _pumpUi(tester);
    final lineupServeSelector =
        find.byKey(const ValueKey('rotation-serving-side-select'));
    expect(
      find.descendant(
        of: lineupServeSelector,
        matching: find.text('Gegner'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: lineupServeSelector, matching: find.text('Rot')),
      findsNothing,
    );
    tester
        .widget<SegmentedButton<int>>(lineupServeSelector)
        .onSelectionChanged!({0});
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('save-rotation-setup')));
    await tester.pumpAndSettle();
    expect(find.byType(RotationSetupPage), findsNothing);
    expect(find.byKey(const ValueKey('record-point-button')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('match-history-appbar-button')));
    await _pumpUi(tester);
    expect(find.text('Startaufstellung'), findsOneWidget);
    expect(find.textContaining('Pos. 1: Ada Neu · 9'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final recordPoint = find.byKey(const ValueKey('record-point-button'));
    await tester.ensureVisible(recordPoint);
    await tester.tap(recordPoint);
    await _pumpUi(tester);
    expect(find.text('Wer hat Aufschlag?'), findsNothing);
    expect(find.text('Punktart auswählen'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('select-category-Aufschlag')),
    );
    await _pumpUi(tester);
    expect(
        find.byKey(const ValueKey('serving-player-highlight')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('select-player-1')));
    await _pumpUi(tester);
    await tester.tap(
      find.byKey(const ValueKey('select-category-Aufschlag-Ass')),
    );
    await _pumpUi(tester);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('match-rotation-serve-number')),
          )
          .data,
      '2',
    );

    await tester.tap(find.byKey(const ValueKey('record-error-button')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-category-Aufschlag')));
    await _pumpUi(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('select-player-1')),
        matching: find.byKey(const ValueKey('serving-player-highlight')),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Zur Hauptkategorie'));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-category-Annahme')));
    await _pumpUi(tester);
    expect(
        find.byKey(const ValueKey('serving-player-highlight')), findsNothing);
    await tester.tap(find.byTooltip('Zur Hauptkategorie'));
    await _pumpUi(tester);
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('add-timeline-note')));
    await _pumpUi(tester);
    await tester.enterText(
      find.byKey(const ValueKey('timeline-note-input')),
      'Satzbeginn',
    );
    await tester.tap(find.byKey(const ValueKey('save-timeline-note')));
    await _pumpUi(tester);

    expect(find.byKey(const ValueKey('player-name-input')), findsNothing);
    final redoButton = tester.widget<IconButton>(
      find.byKey(const ValueKey('redo-last-match-action')),
    );
    expect(redoButton.onPressed, isNull);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _pumpUi(tester);
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('redo-last-match-action')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _pumpUi(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('redo-last-match-action')));
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);
    expect(
      find.byKey(const ValueKey('category-booking-count-Aufschlag')),
      findsNothing,
    );
    expect(find.text('Schon 1-mal gebucht'), findsNothing);
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-category-Block')));
    await tester.pump(const Duration(seconds: 7));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('record-error-button')));
    await _pumpUi(tester);
    await tester.tap(
      find.byKey(const ValueKey('select-category-Annahme')),
    );
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-player-1')));
    await _pumpUi(tester);
    await tester.tap(
      find.byKey(const ValueKey('select-category-Annahme-Zugeschaut')),
    );
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('quick-match-stats-button')));
    await _pumpUi(tester);
    expect(find.text('Schnellstatistik · aktueller Satz'), findsOneWidget);
    expect(find.text('Ada Neu'), findsNWidgets(2));
    expect(find.text('1 P - 1 F'), findsOneWidget);
    final quickStatsText = tester.widget<Text>(
      find.byKey(const ValueKey('quick-match-stats-count-1')),
    );
    final quickStatsSpans = (quickStatsText.textSpan! as TextSpan).children!;
    expect(quickStatsSpans[0].style?.color, AppPalette.green);
    expect(quickStatsSpans[2].style?.color, AppPalette.red);
    expect(find.text('Häufigster Fehler: Annahme'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('record-error-button')));
    await _pumpUi(tester);
    await tester.tap(
      find.byKey(const ValueKey('select-category-Annahme')),
    );
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-scorer-team')));
    await _pumpUi(tester);
    await tester.tap(
      find.byKey(
        const ValueKey('select-category-Annahme-Absprache'),
      ),
    );
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-category-Sonstiges')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-player-1')));
    await _pumpUi(tester);
    await tester.enterText(find.byType(TextField).last, 'Punkt nach Abwehr');
    await tester.tap(find.text('Weiter'));
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-category-Sonstiges')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-player-1')));
    await _pumpUi(tester);
    final recentDetail = find.byKey(
      const ValueKey('recent-other-detail-Punkt nach Abwehr'),
    );
    expect(recentDetail, findsOneWidget);
    await tester.tap(recentDetail);
    await _pumpUi(tester);
    expect(find.text('Sonstiges beschreiben'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('record-error-button')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-category-Aufschlag')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-scorer-team')));
    await _pumpUi(tester);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -500));
    await _pumpUi(tester);
    await tester.tap(
      find.byKey(const ValueKey('select-category-Aufschlag-Sonstiges')),
    );
    await _pumpUi(tester);
    expect(find.text('Sonstiges beschreiben'), findsOneWidget);
    await tester.enterText(
        find.byType(TextField).last, 'Fehler beim Aufschlag');
    await tester.tap(find.text('Weiter'));
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('record-error-button')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-category-Zuspiel')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-scorer-team')));
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('select-category-Zuspiel-Absprache')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('select-category-Zuspiel-Unteres Zuspiel')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('select-category-Zuspiel-Oberes Zuspiel')),
        findsOneWidget);
    await tester.tap(
        find.byKey(const ValueKey('select-category-Zuspiel-Oberes Zuspiel')));
    await _pumpUi(tester);

    final finishSet = find.byKey(const ValueKey('finish-set-button'));
    await tester.ensureVisible(finishSet);
    await tester.tap(finishSet);
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('match-history-appbar-button')));
    await _pumpUi(tester);

    expect(find.text('Verlauf'), findsOneWidget);
    expect(
      find.text('Mannschaft  •  Zuspiel · Oberes Zuspiel'),
      findsOneWidget,
    );
    expect(find.text('Ada Neu  •  Annahme · Zugeschaut'), findsOneWidget);
    expect(find.text('1 abgeschlossene Sätze'), findsOneWidget);
    expect(find.text('Satzende'), findsOneWidget);
    final editPoint = find.byKey(const ValueKey('edit-match-event-2'));
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -350));
    await _pumpUi(tester);
    await tester.ensureVisible(editPoint);
    await tester.tap(editPoint);
    await _pumpUi(tester);
    await tester.enterText(
      find.byType(TextField).last,
      'Aufschlag · Scharf',
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await _pumpUi(tester);
    await tester.tap(find.text('Mannschaft').last);
    await _pumpUi(tester);
    await tester.tap(find.text('Speichern'));
    await _pumpUi(tester);
    expect(
      find.text('Mannschaft  •  Aufschlag · Scharf'),
      findsOneWidget,
    );

    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('edit-last-booking')));
    await _pumpUi(tester);
    await tester.enterText(
      find.byType(TextField).last,
      'Letzte Buchung angepasst',
    );
    await tester.tap(find.text('Speichern'));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('match-history-appbar-button')));
    await _pumpUi(tester);
    expect(
        find.text('Mannschaft  •  Letzte Buchung angepasst'), findsOneWidget);
    expect(find.text('Notiz  •  Satzbeginn'), findsOneWidget);

    final historyFilter = find.byKey(const ValueKey('history-filter'));
    await tester.enterText(historyFilter, 'ada neu');
    await _pumpUi(tester);
    expect(find.text('Ada Neu  •  Annahme · Zugeschaut'), findsOneWidget);
    expect(find.text('Notiz  •  Satzbeginn'), findsNothing);

    await tester.enterText(historyFilter, 'notizen');
    await _pumpUi(tester);
    expect(find.text('Notiz  •  Satzbeginn'), findsOneWidget);
    expect(find.text('Mannschaft  •  Letzte Buchung angepasst'), findsNothing);
    await tester.tap(find.byTooltip('Filter löschen'));
    await _pumpUi(tester);
    expect(tester.widget<TextField>(historyFilter).controller?.text, '');
    expect(
        find.text('Mannschaft  •  Letzte Buchung angepasst'), findsOneWidget);

    final deleteNote = find.byKey(const ValueKey('delete-match-event-3'));
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -500));
    await _pumpUi(tester);
    await tester.ensureVisible(deleteNote);
    await tester.tap(deleteNote);
    await _pumpUi(tester);
    expect(find.text('Verlaufseintrag löschen?'), findsOneWidget);
    await tester.tap(find.text('Löschen').last);
    await _pumpUi(tester);
    expect(find.text('Notiz  •  Satzbeginn'), findsNothing);
  });

  testWidgets('next set with rotation does not reopen lineup', (tester) async {
    final database =
        await databaseFactoryMemory.openDatabase('next-set-no-lineup.db');
    addTearDown(database.close);
    final start = DateTime(2026, 12, 1, 18);
    const rotation = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(),
      right: RotationTeamState(),
      servingSide: 0,
    );
    MatchEvent event(int id, String kind) => MatchEvent(
          id: id,
          playerId: null,
          playerName: '',
          playerNumber: 0,
          kind: kind,
          category: '',
          occurredAt: start.add(Duration(seconds: id)),
        );
    await tester.runAsync(() => MatchStatsRepository(database).save(
          MatchStatsState(matches: [
            MatchGame(
              id: 1,
              createdAt: start,
              location: '',
              opponentTeam: 'Gegner',
              matchDateTime: start,
              matchTag: '',
              matchType: 'Liga',
              rotationSetup: rotation,
              players: const [],
              events: [event(1, 'point'), event(2, 'manual_set_end')],
            ),
          ]),
        ));
    await tester.pumpWidget(MaterialApp(
      home: MatchStatsPage(
          database: database, initialMatchId: 1, initialSection: 'scoring'),
    ));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);
    expect(find.byType(RotationSetupPage), findsNothing);
    expect(find.text('Wer hat Aufschlag?'), findsOneWidget);
  });

  testWidgets('starting the clock asks for an unselected serving side', (
    WidgetTester tester,
  ) async {
    final database = await databaseFactoryMemory.openDatabase('clock-serve.db');
    addTearDown(database.close);
    await tester
        .pumpWidget(MaterialApp(home: MatchStatsPage(database: database)));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await _pumpUi(tester);
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await _pumpUi(tester);
    await tester.tap(find.text('Punktewertung'));
    await _pumpUi(tester);
    await tester.tap(find.text('Stoppuhr'));
    await _pumpUi(tester);
    expect(find.text('Wer hat Aufschlag?'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.byKey(
              const ValueKey('confirm-starting-serve'),
            ))
            .onPressed,
        isNull);
    await tester.tap(find.text('Eigenes Team'));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('confirm-starting-serve')));
    await _pumpUi(tester);
    expect(find.byIcon(Icons.pause_circle_filled), findsOneWidget);
    expect(find.text('Aufschlag: Eigenes Team · 1. Aufschlag'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);
    expect(find.text('Wer hat Aufschlag?'), findsNothing);
    expect(find.text('Punktart auswählen'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('select-category-Block')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-scorer-unknown')));
    await _pumpUi(tester);
    final finishSet = find.byKey(const ValueKey('finish-set-button'));
    await tester.ensureVisible(finishSet);
    await tester.tap(finishSet);
    await _pumpUi(tester);
    await tester
        .ensureVisible(find.byKey(const ValueKey('record-point-button')));
    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);
    expect(find.byType(RotationSetupPage), findsNothing);
    expect(find.text('Wer hat Aufschlag?'), findsOneWidget);
  });

  testWidgets('first scoring action asks who serves without rotation setup', (
    WidgetTester tester,
  ) async {
    final database =
        await databaseFactoryMemory.openDatabase('first-serve-prompt.db');
    await tester.pumpWidget(
      MaterialApp(home: MatchStatsPage(database: database)),
    );
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await _pumpUi(tester);
    await tester.enterText(
      find.byKey(const ValueKey('match-opponent-input')),
      'Team Blau',
    );
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await _pumpUi(tester);
    await tester.tap(find.text('Punktewertung'));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);

    expect(find.text('Wer hat Aufschlag?'), findsOneWidget);
    expect(
      tester
          .widget<SegmentedButton<int>>(
            find.byKey(const ValueKey('starting-serve-selection')),
          )
          .selected,
      isEmpty,
    );
    await tester.tap(find.text('Gegner'));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('confirm-starting-serve')));
    await _pumpUi(tester);
    expect(find.text('Punktart auswählen'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('select-category-Aufschlag')), findsNothing);
    expect(
        find.byKey(const ValueKey('select-category-Angriff')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('record-error-button')));
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('select-category-Aufschlag')),
        findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);
    final opponentError =
        find.byKey(const ValueKey('select-category-Gegnerfehler'));
    await tester.scrollUntilVisible(
      opponentError,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(opponentError);
    await _pumpUi(tester);
    await tester.tap(find.byKey(
      const ValueKey('select-category-Gegnerfehler-Aufschlagfehler'),
    ));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('select-category-Aufschlag')),
        findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('match-history-appbar-button')));
    await _pumpUi(tester);
    expect(find.text('Aufschlagteam'), findsOneWidget);
  });

  test('serve prompt defaults to the side saved in the starting lineup', () {
    final start = DateTime(2026, 9, 1, 12);
    const rotation = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(
        name: 'Eigenes Team',
        players: [
          RotationPlayer(id: 'match-1', name: 'Ada', number: 7),
          RotationPlayer(id: 'match-2', name: 'Berta', number: 8),
          RotationPlayer(id: 'match-3', name: 'Cara', number: 9),
        ],
        positions: ['match-1', 'match-2', 'match-3'],
      ),
      right: RotationTeamState(name: 'Gegner'),
      servingSide: 1,
    );
    final match = MatchGame(
      id: 1,
      createdAt: start,
      location: '',
      opponentTeam: 'Team Blau',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      league: 'U13',
      rotationSetup: rotation,
      players: const [
        MatchPlayer(id: 1, name: 'Ada', number: 7),
        MatchPlayer(id: 2, name: 'Berta', number: 8),
        MatchPlayer(id: 3, name: 'Cara', number: 9),
      ],
      events: [
        MatchEvent(
          id: 1,
          playerId: null,
          playerName: 'Aufstellung',
          playerNumber: 0,
          kind: 'lineup',
          category: 'Startaufstellung',
          occurredAt: start,
          rotationState: rotation,
        ),
      ],
    );
    expect(matchNeedsStartingServeChoice(match), isFalse);
    expect(startingServeSideForMatch(match), 1);

    final confirmedMatch = match.copyWith(
      events: [
        ...match.events,
        MatchEvent(
          id: 2,
          playerId: null,
          playerName: 'Eigenes Team',
          playerNumber: 0,
          kind: 'serving_side',
          category: 'Eigenes Team',
          occurredAt: start.add(const Duration(seconds: 1)),
          rotationState: rotation.copyWith(servingSide: 0),
        ),
      ],
    );
    expect(matchNeedsStartingServeChoice(confirmedMatch), isFalse);
    expect(startingServeSideForMatch(confirmedMatch), 0);
    expect(rotationAfterMatchEvents(confirmedMatch)?.servingSide, 0);
    expect(
      rotationAfterMatchEvents(confirmedMatch)?.left.positions.first,
      'match-1',
    );
  });

  test('next-set lineup is required until a new setup event is saved', () {
    const rotation = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(positions: ['match-1', 'match-2', 'match-3']),
      right: RotationTeamState(),
      servingSide: 0,
    );
    final start = DateTime(2026, 9, 1, 12);
    final baseEvent = MatchEvent(
      id: 1,
      playerId: null,
      playerName: 'Aufstellung',
      playerNumber: 0,
      kind: 'lineup',
      category: 'Startaufstellung',
      occurredAt: start,
      rotationState: rotation,
    );
    final match = MatchGame(
      id: 1,
      createdAt: start,
      location: '',
      opponentTeam: '',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      rotationSetup: rotation,
      players: const [],
      events: [
        baseEvent,
        MatchEvent(
          id: 2,
          playerId: null,
          playerName: 'Mannschaft',
          playerNumber: 0,
          kind: 'point',
          category: 'Block',
          occurredAt: start.add(const Duration(minutes: 1)),
        ),
        MatchEvent(
          id: 3,
          playerId: null,
          playerName: 'Satzende',
          playerNumber: 0,
          kind: 'manual_set_end',
          category: 'Manuell',
          occurredAt: start.add(const Duration(minutes: 2)),
        ),
      ],
    );

    expect(matchNeedsNextSetLineup(match), isTrue);
    expect(
      matchNeedsNextSetLineup(
        match.copyWith(
          events: [
            ...match.events,
            MatchEvent(
              id: 4,
              playerId: null,
              playerName: 'Aufstellung',
              playerNumber: 0,
              kind: 'lineup',
              category: 'Startaufstellung',
              occurredAt: start.add(const Duration(minutes: 3)),
              rotationState: rotation,
            ),
          ],
        ),
      ),
      isFalse,
    );
  });

  test('next-set lineup includes the full match roster', () {
    const rotation = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(
        players: [RotationPlayer(id: 'match-1', name: 'Ada', number: 7)],
        positions: ['match-1', null, null],
      ),
      right: RotationTeamState(),
      servingSide: 0,
    );
    final match = MatchGame(
      id: 1,
      createdAt: DateTime(2026),
      location: '',
      opponentTeam: '',
      matchDateTime: DateTime(2026),
      matchTag: '',
      matchType: 'Liga',
      players: const [
        MatchPlayer(id: 1, name: 'Ada', number: 7),
        MatchPlayer(id: 2, name: 'Dani', number: 10),
      ],
      events: const [],
    );

    final updated = rotationWithMatchRoster(
      rotation,
      match,
      displayPlayerName: (player) => player.name,
    );

    expect(updated.left.positions, ['match-1', null, null]);
    expect(updated.left.players.map((player) => player.name), ['Ada', 'Dani']);
    expect(updated.left.players.last.number, 10);
  });

  testWidgets('match scoring has no voice button and rotation can be cancelled',
      (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database =
        await databaseFactoryMemory.openDatabase('voice-rotation.db');
    addTearDown(database.close);
    final start = DateTime(2026, 11, 30, 18);
    await tester.runAsync(() => MatchStatsRepository(database).save(
          MatchStatsState(matches: [
            MatchGame(
              id: 78,
              createdAt: start,
              location: 'Halle',
              opponentTeam: 'Team Rot',
              matchDateTime: start,
              matchTag: '',
              matchType: 'Liga',
              players: const [],
              events: const [],
            ),
          ]),
        ));
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: MatchStatsPage(
        database: database,
        initialMatchId: 78,
        initialSection: 'scoring',
      ),
    ));
    await _pumpUi(tester);

    expect(find.byKey(const ValueKey('toggle-voice-control')), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('match-rotation-setup-button')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('match-rotation-setup-button')),
    );
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('cancel-rotation-setup')), findsOneWidget);
    expect(find.byTooltip('Seiten tauschen'), findsNothing);
    await tester.drag(
        find
            .descendant(
                of: find.byType(RotationSetupPage),
                matching: find.byType(Scrollable))
            .first,
        const Offset(0, -900));
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('rotation-bank-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('rotation-bank-1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('cancel-rotation-setup')));
    await _pumpUi(tester);
    expect(find.text('Punktewertung'), findsOneWidget);
  });

  testWidgets(
      'scoreboard voice button is visible on Android in both orientations',
      (WidgetTester tester) async {
    final database = await databaseFactoryMemory.openDatabase('voice-board.db');
    addTearDown(database.close);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(640, 360));
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: ScoreboardPage(database: database),
    ));
    await _pumpUi(tester);
    final button = find.byKey(const ValueKey('toggle-voice-control'));
    expect(button, findsOneWidget);
    expect(tester.getRect(button).overlaps(const Rect.fromLTWH(0, 0, 640, 360)),
        isTrue);
    final landscapeVoiceRect = tester.getRect(button);
    final landscapeRotationRect =
        tester.getRect(find.byKey(const ValueKey('rotation-setup-button')));
    expect(landscapeVoiceRect.top, lessThan(60));
    expect(landscapeRotationRect.top, lessThan(60));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.binding.setSurfaceSize(const Size(360, 640));
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: MediaQuery(
        data: const MediaQueryData(size: Size(360, 640)),
        child: ScoreboardPage(database: database),
      ),
    ));
    await _pumpUi(tester);
    expect(button, findsOneWidget);
    expect(tester.getRect(button).overlaps(const Rect.fromLTWH(0, 0, 360, 640)),
        isTrue);
    expect(landscapeVoiceRect.size, tester.getRect(button).size);
    final portraitRotationRect =
        tester.getRect(find.byKey(const ValueKey('rotation-setup-button')));
    expect(landscapeRotationRect.width,
        greaterThanOrEqualTo(portraitRotationRect.width));
    expect(landscapeRotationRect.height, portraitRotationRect.height);
    expect(landscapeRotationRect.width, greaterThanOrEqualTo(48));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('scoreboard voice commands follow colors and stop on disable',
      (WidgetTester tester) async {
    const voiceChannel = MethodChannel('be.heister.volleyace/voice');
    const speechChannel = MethodChannel('plugin.csdcorp.com/speech_to_text');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(voiceChannel, (call) async => true);
    messenger.setMockMethodCallHandler(speechChannel, (call) async {
      calls.add(call);
      if (call.method == 'initialize' || call.method == 'listen') return true;
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(voiceChannel, null);
      messenger.setMockMethodCallHandler(speechChannel, null);
    });
    final database =
        await databaseFactoryMemory.openDatabase('voice-points.db');
    addTearDown(database.close);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: ScoreboardPage(database: database),
    ));
    await _pumpUi(tester);
    expect(calls, isEmpty);
    await tester.tap(find.byKey(const ValueKey('voice-input-selection')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tablet-Mikrofon'));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('toggle-voice-control')));
    await _pumpUi(tester);
    expect(calls.where((call) => call.method == 'initialize'), hasLength(1));
    expect(
        (calls.singleWhere((call) => call.method == 'initialize').arguments
            as Map)['noBluetooth'],
        isTrue);
    final listen = calls.lastWhere((call) => call.method == 'listen');
    expect((listen.arguments as Map)['onDevice'], isTrue);
    expect((listen.arguments as Map)['pauseFor'], isNull);

    Future<void> notify(String method, String argument) async {
      await messenger.handlePlatformMessage(
          speechChannel.name,
          const StandardMethodCodec()
              .encodeMethodCall(MethodCall(method, argument)),
          (_) {});
      await tester.pump();
    }

    Future<void> result(String words, {double confidence = 0.9}) => notify(
        'textRecognition',
        jsonEncode({
          'alternates': [
            {'recognizedWords': words, 'confidence': confidence}
          ],
          'resultType': 2,
        }));

    await notify('notifyStatus', 'listening');
    await notify(
        'notifyError',
        jsonEncode({
          'errorMsg': 'error_no_match',
          'permanent': true,
        }));
    await _pumpUi(tester);
    expect(find.text('Sprachbefehl nicht erkannt'), findsOneWidget);
    await notify(
        'notifyError',
        jsonEncode({
          'errorMsg': 'error_speech_timeout',
          'permanent': true,
        }));
    await tester.pump(const Duration(milliseconds: 600));
    expect(calls.where((call) => call.method == 'listen'), hasLength(1));
    await notify('notifyStatus', 'notListening');
    await notify('notifyStatus', 'doneNoResult');
    await tester.pump(const Duration(milliseconds: 600));
    expect(calls.where((call) => call.method == 'listen'), hasLength(2));
    expect(calls.where((call) => call.method == 'cancel'), isEmpty);
    await notify('notifyStatus', 'listening');
    await notify('notifyStatus', 'notListening');
    await notify('notifyStatus', 'doneNoResult');
    await tester.pump(const Duration(milliseconds: 600));
    expect(calls.where((call) => call.method == 'listen'), hasLength(2));
    await result('Punkt Rot', confidence: -1);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('rot-score-panel')),
            matching: find.text('1')),
        findsOneWidget);
    await result('Punkt Rot');
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('rot-score-panel')),
            matching: find.text('1')),
        findsOneWidget);
    await notify('notifyStatus', 'done');
    await tester.pump(const Duration(milliseconds: 600));
    expect(calls.where((call) => call.method == 'listen'), hasLength(3));
    expect(calls.where((call) => call.method == 'cancel'), isEmpty);
    await tester.fling(find.byKey(const ValueKey('set-score-area')),
        const Offset(300, 0), 1000);
    await _pumpUi(tester);
    await notify('notifyStatus', 'listening');
    await notify(
        'textRecognition',
        jsonEncode({
          'alternates': [
            {'recognizedWords': 'Punkt Blau', 'confidence': 0.9},
            {'recognizedWords': 'Punkt Rot', 'confidence': 0.88},
          ],
          'resultType': 2,
        }));
    await _pumpUi(tester);
    expect(find.text('Nicht gebucht: Punkt Blau'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('blau-score-panel')),
            matching: find.text('0')),
        findsOneWidget);
    await notify('notifyStatus', 'done');
    await tester.pump(const Duration(milliseconds: 600));
    await notify('notifyStatus', 'listening');
    await notify(
        'textRecognition',
        jsonEncode({
          'alternates': [
            {'recognizedWords': 'Punkt Blau.', 'confidence': -1},
            {'recognizedWords': 'Punkt Rot', 'confidence': -1},
          ],
          'resultType': 2,
        }));
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('blau-score-panel')),
            matching: find.text('1')),
        findsOneWidget);
    expect(find.text('Punkt Blau gebucht'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('toggle-voice-control')));
    await _pumpUi(tester);
    await result('Punkt Rot');
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('rot-score-panel')),
            matching: find.text('1')),
        findsOneWidget);
    expect(calls.any((call) => call.method == 'cancel'), isTrue);
    await tester.tap(find.byKey(const ValueKey('toggle-voice-control')));
    await _pumpUi(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _pumpUi(tester);
    await result('Punkt Rot');
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('rot-score-panel')),
            matching: find.text('1')),
        findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.tap(find.byKey(const ValueKey('toggle-voice-control')));
    await _pumpUi(tester);
    await notify('notifyStatus', 'listening');
    await notify(
        'notifyError',
        jsonEncode({
          'errorMsg': 'error_client',
          'permanent': true,
        }));
    var listenCount = calls.where((call) => call.method == 'listen').length;
    await notify('notifyStatus', 'notListening');
    await notify('notifyStatus', 'doneNoResult');
    await tester.pump(const Duration(seconds: 1));
    expect(
        calls.where((call) => call.method == 'listen'), hasLength(listenCount));
    await tester.pump(const Duration(milliseconds: 1100));
    expect(calls.where((call) => call.method == 'listen'),
        hasLength(++listenCount));
    await notify('notifyStatus', 'listening');
    await notify('notifyError',
        jsonEncode({'errorMsg': 'error_client', 'permanent': true}));
    await notify('notifyStatus', 'notListening');
    await notify('notifyStatus', 'doneNoResult');
    await tester.pump(const Duration(seconds: 3));
    expect(
        calls.where((call) => call.method == 'listen'), hasLength(listenCount));
    await tester.pump(const Duration(milliseconds: 1100));
    expect(calls.where((call) => call.method == 'listen'),
        hasLength(++listenCount));
    await notify('notifyStatus', 'listening');
    await notify('notifyError',
        jsonEncode({'errorMsg': 'error_client', 'permanent': true}));
    await _pumpUi(tester);
    expect(
        find.text(
            'Spracherkennung wurde von Android beendet. Bitte erneut einschalten.'),
        findsOneWidget);
    await notify('notifyStatus', 'doneNoResult');
    await tester.pump(const Duration(seconds: 1));
    expect(
        calls.where((call) => call.method == 'listen'), hasLength(listenCount));
    await tester.tap(find.byKey(const ValueKey('toggle-voice-control')));
    await _pumpUi(tester);
    await notify('notifyStatus', 'listening');
    await notify('notifyError',
        jsonEncode({'errorMsg': 'error_client', 'permanent': true}));
    await notify('notifyStatus', 'notListening');
    await notify('notifyStatus', 'doneNoResult');
    listenCount = calls.where((call) => call.method == 'listen').length;
    await tester.tap(find.byKey(const ValueKey('toggle-voice-control')));
    await tester.pump(const Duration(seconds: 3));
    expect(
        calls.where((call) => call.method == 'listen'), hasLength(listenCount));
    await tester.tap(find.byKey(const ValueKey('toggle-voice-control')));
    await _pumpUi(tester);
    await notify('notifyStatus', 'listening');
    await notify('notifyError',
        jsonEncode({'errorMsg': 'error_client', 'permanent': true}));
    await notify('notifyStatus', 'notListening');
    await notify('notifyStatus', 'doneNoResult');
    await tester.pump(const Duration(milliseconds: 2100));
    await notify('notifyStatus', 'listening');
    await result('Punkt Rot', confidence: -1);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('rot-score-panel')),
            matching: find.text('2')),
        findsOneWidget);
    await _pumpUi(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpUi(tester);
  });

  testWidgets(
      'large score overlay opens in portrait and landscape and closes on tap', (
    WidgetTester tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = await databaseFactoryMemory.openDatabase('large-score.db');
    addTearDown(database.close);
    final start = DateTime(2026, 11, 30, 18);
    await tester.runAsync(() => MatchStatsRepository(database).save(
          MatchStatsState(matches: [
            MatchGame(
              id: 77,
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
                  playerName: 'Gegner',
                  playerNumber: 0,
                  kind: 'error',
                  category: 'Aufschlag',
                  occurredAt: start.add(const Duration(minutes: 1)),
                ),
              ],
            ),
          ]),
        ));
    await tester.pumpWidget(MaterialApp(
      home: MatchStatsPage(
        database: database,
        initialMatchId: 77,
        initialSection: 'scoring',
      ),
    ));
    await _pumpUi(tester);

    for (final size in [const Size(600, 1200), const Size(1200, 600)]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pump();
      await tester
          .ensureVisible(find.byKey(const ValueKey('open-large-score')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('open-large-score')));
      await tester.pump();
      expect(find.byKey(const ValueKey('large-score-overlay')), findsOneWidget);
      expect(find.byKey(const ValueKey('large-score-left')), findsOneWidget);
      expect(find.byKey(const ValueKey('large-score-right')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('large-score-overlay')));
      await tester.pump();
      expect(find.byKey(const ValueKey('large-score-overlay')), findsNothing);
    }
  });

  testWidgets('statistics export button is named Export', (
    WidgetTester tester,
  ) async {
    final database = await databaseFactoryMemory.openDatabase('pdf-option.db');
    await tester.pumpWidget(
      MaterialApp(home: MatchStatsPage(database: database)),
    );
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await _pumpUi(tester);
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await _pumpUi(tester);
    await tester.tap(find.text('Statistik'));
    await _pumpUi(tester);
    final exportButton = tester.widget<IconButton>(
      find.byKey(const ValueKey('export-match-stats-pdf')),
    );
    expect(exportButton.tooltip, 'Export');
    expect(exportButton.onPressed, isNotNull);
    expect(find.text('Hochformat'), findsNothing);
    expect(find.text('Querformat'), findsNothing);
    expect(find.text('Fortlaufend im Querformat'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('export-match-stats-pdf')));
    await _pumpUi(tester);
    expect(find.text('PDF-Layout'), findsOneWidget);
    expect(find.text('Endlos (Bildschirm)'), findsOneWidget);
    expect(find.text('DIN A4 hoch (Druck)'), findsOneWidget);
    expect(find.text('DIN A4 Kachel (zum Kleben)'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await _pumpUi(tester);
    expect(find.text('PDF-Layout'), findsNothing);
  });

  testWidgets(
      'Point scoring can choose opponent-error subcategory without player credit',
      (
    WidgetTester tester,
  ) async {
    final database = await databaseFactoryMemory.openDatabase('test5.db');
    await tester
        .pumpWidget(MaterialApp(home: MatchStatsPage(database: database)));
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('new-game-button')));
    await _pumpUi(tester);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await _pumpUi(tester);
    await tester.tap(find.text('Punktewertung'));
    await _pumpUi(tester);

    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);
    expect(find.text('Wer hat Aufschlag?'), findsOneWidget);
    await tester.tap(find.text('Eigenes Team'));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('confirm-starting-serve')));
    await _pumpUi(tester);
    final opponentErrorCategory =
        find.byKey(const ValueKey('select-category-Gegnerfehler'));
    await tester.scrollUntilVisible(
      opponentErrorCategory,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(opponentErrorCategory);
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('select-player-1')), findsNothing);
    expect(find.byKey(const ValueKey('select-scorer-unknown')), findsNothing);
    expect(
      find.byKey(
          const ValueKey('select-category-Gegnerfehler-Aufschlagfehler')),
      findsOneWidget,
    );
    await tester.tap(find
        .byKey(const ValueKey('select-category-Gegnerfehler-Aufschlagfehler')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('match-history-appbar-button')));
    await _pumpUi(tester);
    expect(
        find.text('Gegner  •  Gegnerfehler · Aufschlagfehler'), findsOneWidget);
  });

  testWidgets('comparison trend renders on phone and desktop', (tester) async {
    final matches = List.generate(2, (index) {
      final time = DateTime(2026, 6, index + 1, 18);
      return MatchGame(
        id: index,
        createdAt: time,
        location: '',
        opponentTeam: 'Team mit einem sehr langen Namen $index',
        matchDateTime: time,
        matchTag: '',
        matchType: 'Liga',
        players: const [],
        events: [
          MatchEvent(
            id: 1,
            playerId: null,
            playerName: '',
            playerNumber: 0,
            kind: index == 0 ? 'point' : 'error',
            category: 'Block',
            occurredAt: time,
          ),
        ],
      );
    });
    for (final width in [320.0, 900.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MatchStatsTrendChart(
            title: 'Spielvergleich',
            samples: matchComparisonTrendSamples(matches),
            timeoutMarkers: const [],
            matchRanges: matchTimeRangesFor(matches),
            comparisonMode: true,
            matchLabels: matches.map((match) => match.opponentTeam).toList(),
            height: 220,
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('Spielvergleich'), findsOneWidget);
      expect(find.text('Fehler'), findsOneWidget);
      for (final entry in {
        'Punkte': Colors.greenAccent,
        'Fehler': const Color(0xFFe57373),
        'Gegnerfehler': const Color(0xFF64B5F6),
      }.entries) {
        final legend = find
            .ancestor(
              of: find.text(entry.key),
              matching: find.byType(Row),
            )
            .first;
        final swatch = tester.widget<Container>(find.descendant(
          of: legend,
          matching: find.byType(Container),
        ));
        expect(swatch.color, entry.value);
      }
      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(null);
  });

  test('multiselect trend charts allow more time-axis expansion', () {
    expect(trendChartMaxTimeScale(2), 16);
    expect(trendChartMaxTimeScale(100), 25);
    expect(trendChartMaxTimeScale(1000), 64);
  });

  test('multiselect trend timeline removes gaps between match ranges', () {
    final firstStart = DateTime(2026, 9, 1, 18);
    final firstEnd = DateTime(2026, 9, 1, 18, 30);
    final secondStart = DateTime(2026, 9, 8, 22);
    final secondEnd = DateTime(2026, 9, 8, 22, 45);
    final ranges = [
      MatchTimeRange(start: firstStart, end: firstEnd),
      MatchTimeRange(start: secondStart, end: secondEnd),
    ];

    expect(
      compressedMatchTimelinePosition(firstEnd, ranges),
      compressedMatchTimelinePosition(secondStart, ranges),
    );
    expect(
      compressedMatchTimelinePosition(secondEnd, ranges) -
          compressedMatchTimelinePosition(firstStart, ranges),
      const Duration(minutes: 75).inMilliseconds,
    );
  });

  test('multiselect player trend stays flat during matches they did not score',
      () {
    MatchEvent point(int id, int playerId, DateTime time) => MatchEvent(
          id: id,
          playerId: playerId,
          playerName: playerId == 1 ? 'Ada' : 'Berta',
          playerNumber: playerId == 1 ? 7 : 8,
          kind: 'point',
          category: 'Block',
          occurredAt: time,
        );
    MatchGame match({
      required int id,
      required DateTime date,
      required List<MatchPlayer> players,
      required List<MatchEvent> events,
    }) =>
        MatchGame(
          id: id,
          createdAt: date,
          location: '',
          opponentTeam: 'Team $id',
          matchDateTime: date,
          matchTag: '',
          matchType: 'Liga',
          players: players,
          events: events,
        );

    final firstMatchTime = DateTime(2026, 10, 1, 18);
    final secondMatchTime = DateTime(2026, 10, 8, 20);
    final matches = [
      match(
        id: 1,
        date: firstMatchTime,
        players: const [MatchPlayer(id: 1, name: 'Ada', number: 7)],
        events: [point(1, 1, firstMatchTime)],
      ),
      match(
        id: 2,
        date: secondMatchTime,
        players: const [MatchPlayer(id: 2, name: 'Berta', number: 8)],
        events: [point(1, 2, secondMatchTime)],
      ),
    ];
    final combined = combineMatchesForStatistics(matches);
    final ada = combined.players.singleWhere((player) => player.name == 'Ada');

    final samples = matchPlayerTrendSamples(combined, matches, ada.id);

    expect(samples, hasLength(6));
    expect(samples.map((sample) => sample.points), [0, 1, 1, 1, 1, 1]);
    expect(samples.map((sample) => sample.matchIndex), [0, 0, 0, 1, 1, 1]);
    expect(samples.map((sample) => sample.beginsMatch), [
      true,
      false,
      false,
      true,
      false,
      false,
    ]);
    expect(samples[3].time, secondMatchTime);
    expect(samples[3].playerOnCourt, isFalse);
    expect(samples[3].playerInMatchRoster, isFalse);
    expect(samples.last.time, secondMatchTime.add(const Duration(minutes: 1)));
  });

  test('legacy receive error categories load without the word error', () {
    final event = MatchEvent.fromJson({
      'id': 1,
      'playerId': 1,
      'playerName': 'Ada',
      'playerNumber': 7,
      'kind': 'error',
      'category': 'Annahmefehler · Obere Annahme',
      'occurredAtMillis': DateTime(2026).millisecondsSinceEpoch,
    });

    expect(event.category, 'Annahme · Obere Annahme');
  });

  test('match set results include auto, manual, and ongoing sets', () {
    var eventId = 0;
    final events = <MatchEvent>[];
    void addScoringEvents(String kind, int count) {
      for (var index = 0; index < count; index++) {
        eventId++;
        events.add(
          MatchEvent(
            id: eventId,
            playerId: null,
            playerName: '',
            playerNumber: 0,
            kind: kind,
            category: '',
            occurredAt: DateTime(2026, 10, 1).add(
              Duration(seconds: eventId),
            ),
          ),
        );
      }
    }

    addScoringEvents('error', 20);
    addScoringEvents('point', 25);
    addScoringEvents('error', 19);
    addScoringEvents('point', 15);
    eventId++;
    events.add(
      MatchEvent(
        id: eventId,
        playerId: null,
        playerName: 'Satzende',
        playerNumber: 0,
        kind: 'manual_set_end',
        category: 'Manuell',
        occurredAt: DateTime(2026, 10, 1).add(Duration(seconds: eventId)),
      ),
    );
    addScoringEvents('error', 1);
    addScoringEvents('point', 4);
    final match = MatchGame(
      id: 61,
      createdAt: DateTime(2026, 10, 1),
      location: 'Halle',
      opponentTeam: 'Team Beispiel',
      matchDateTime: DateTime(2026, 10, 1, 18),
      matchTag: '',
      matchType: 'Liga',
      players: const [],
      events: events,
    );

    final sets = computeMatchSetResults(match);

    expect(sets.map((set) => '${set.us}:${set.opponent}'), [
      '25:20',
      '15:19',
      '4:1',
    ]);
    expect(sets.map((set) => set.isFinished), [true, true, false]);
    expect(
      sets.where((set) => set.isFinished && set.us > set.opponent).length,
      1,
    );
    expect(
      sets.where((set) => set.isFinished && set.opponent > set.us).length,
      1,
    );
    final displaySets = matchScoringDisplaySets(
      sets.where((set) => set.isFinished).toList(),
    );
    expect(displaySets.last.us, 0);
    expect(displaySets.last.opponent, 0);
    expect(displaySets.last.isFinished, isFalse);
    expect(matchScoringDisplaySets(const []).single.us, 0);
  });

  test('recent Other details are deduplicated and newest first', () {
    MatchEvent otherDetail(int id, String detail, int minute) => MatchEvent(
          id: id,
          playerId: -1,
          playerName: 'Unbekannt',
          playerNumber: 0,
          kind: 'point',
          category: 'Sonstiges: $detail',
          occurredAt: DateTime(2026, 9, 1, 12, minute),
        );
    MatchGame game(List<MatchEvent> events) => MatchGame(
          id: 1,
          createdAt: DateTime(2026, 9, 1),
          location: '',
          opponentTeam: '',
          matchDateTime: DateTime(2026, 9, 1),
          matchTag: '',
          matchType: 'Liga',
          players: const [],
          events: events,
        );

    final recent = recentOtherCategoryDetails([
      game([
        otherDetail(1, 'Erster Ball', 1),
        otherDetail(2, 'Kurzer Ball', 2),
        MatchEvent(
          id: 5,
          playerId: -1,
          playerName: 'Unbekannt',
          playerNumber: 0,
          kind: 'point',
          category: 'Angriff · Sonstiges: Glück',
          occurredAt: DateTime(2026, 9, 1, 12, 5),
        ),
      ]),
      game([
        otherDetail(3, 'erster ball', 3),
        otherDetail(4, 'Punkt nach Rally', 4),
      ]),
    ]);

    expect(recent, ['Glück', 'Punkt nach Rally', 'erster ball', 'Kurzer Ball']);

    final lastTen = recentOtherCategoryDetails([
      game([
        for (var minute = 0; minute < 12; minute++)
          otherDetail(minute, 'Text $minute', minute),
      ]),
    ]);
    expect(lastTen, hasLength(10));
    expect(lastTen.first, 'Text 11');
    expect(lastTen.last, 'Text 2');
  });

  test('match timeout counts reset for a new set', () {
    MatchEvent timeout(int id, String side) => MatchEvent(
          id: id,
          playerId: null,
          playerName: side,
          playerNumber: 0,
          kind: 'timeout',
          category: side,
          occurredAt: DateTime(2026, 9, 1, 12, id),
        );
    final match = MatchGame(
      id: 1,
      createdAt: DateTime(2026, 9, 1),
      location: '',
      opponentTeam: '',
      matchDateTime: DateTime(2026, 9, 1),
      matchTag: '',
      matchType: 'Liga',
      players: const [],
      events: [
        timeout(1, 'Team'),
        timeout(2, 'Gegner'),
        MatchEvent(
          id: 3,
          playerId: null,
          playerName: 'Satzende',
          playerNumber: 0,
          kind: 'manual_set_end',
          category: 'Manuell',
          occurredAt: DateTime(2026, 9, 1, 12, 3),
        ),
        timeout(4, 'Team'),
      ],
    );

    expect(currentSetTimeoutCounts(match), (team: 1, opponent: 0));
  });

  test('quick player statistics show only the current set', () {
    final match = MatchGame(
      id: 1,
      createdAt: DateTime(2026, 9, 1),
      location: '',
      opponentTeam: '',
      matchDateTime: DateTime(2026, 9, 1),
      matchTag: '',
      matchType: 'Liga',
      players: const [
        MatchPlayer(id: 1, name: 'Ada', number: 7),
        MatchPlayer(id: 2, name: 'Berta', number: 4),
      ],
      events: [
        MatchEvent(
          id: 1,
          playerId: 1,
          playerName: 'Ada',
          playerNumber: 7,
          kind: 'error',
          category: 'Annahme · Tusch',
          occurredAt: DateTime(2026, 9, 1, 12, 1),
        ),
        MatchEvent(
          id: 2,
          playerId: null,
          playerName: 'Satzende',
          playerNumber: 0,
          kind: 'manual_set_end',
          category: 'Manuell',
          occurredAt: DateTime(2026, 9, 1, 12, 2),
        ),
        MatchEvent(
          id: 3,
          playerId: 2,
          playerName: 'Berta',
          playerNumber: 4,
          kind: 'error',
          category: 'Aufschlag · Netz',
          occurredAt: DateTime(2026, 9, 1, 12, 3),
        ),
      ],
    );

    final stats = quickMatchPlayerStats(match);

    expect(stats.first.player.name, 'Berta');
    expect(stats.first.errors, 1);
    expect(stats.first.mostCommonError, 'Aufschlag');
    expect(stats.last.player.name, 'Ada');
    expect(stats.last.errors, 0);
    expect(stats.last.mostCommonError, isNull);
  });

  test('Match stores selected team players with match-specific numbers', () {
    final match = MatchGame(
      id: 1,
      createdAt: DateTime(2026),
      location: '',
      opponentTeam: '',
      matchDateTime: DateTime(2026),
      matchTag: '',
      matchType: 'Liga',
      matchReport: 'Starker Start, knappes Ende.',
      teamId: 3,
      coaches: const [
        MatchCoach(id: 5, name: 'Mara Mustermann'),
        MatchCoach(id: 6, name: 'Kai Beispiel'),
      ],
      players: const [
        MatchPlayer(
          id: 1,
          name: 'Ada',
          number: 12,
          teamPlayerId: 4,
          sourceTeamId: 3,
        ),
        MatchPlayer(id: 2, name: 'Manuell', number: 9),
      ],
      events: const [],
    );

    final restored = MatchGame.fromJson(match.toJson());

    expect(restored.teamId, 3);
    expect(restored.matchReport, 'Starker Start, knappes Ende.');
    expect(restored.coaches.map((coach) => coach.id), [5, 6]);
    expect(restored.coaches.map((coach) => coach.name), [
      'Mara Mustermann',
      'Kai Beispiel',
    ]);
    expect(restored.players[0].number, 12);
    expect(restored.players[0].teamPlayerId, 4);
    expect(restored.players[0].sourceTeamId, 3);
    expect(restored.players[1].teamPlayerId, isNull);
  });

  test('Match persists its starting rotation setup', () {
    final match = MatchGame(
      id: 2,
      createdAt: DateTime(2026),
      location: '',
      opponentTeam: '',
      matchDateTime: DateTime(2026),
      matchTag: '',
      matchType: 'Liga',
      league: 'U13',
      rotationIsOnLeft: false,
      players: const [],
      events: const [],
      rotationSetup: const ScoreboardRotationState(
        league: 'U13',
        left: RotationTeamState(
          players: [RotationPlayer(id: 'match-1', name: 'Ada', number: 7)],
          positions: ['match-1', null, null],
        ),
        right: RotationTeamState(),
        servingSide: 1,
      ),
    );

    final restored = MatchGame.fromJson(match.toJson());

    expect(restored.rotationSetup?.league, 'U13');
    expect(restored.rotationSetup?.left.positions, ['match-1', null, null]);
    expect(restored.rotationSetup?.servingSide, 1);
    expect(restored.rotationIsOnLeft, isFalse);
  });

  test('manual rotation, serving side, and next-set lineup replay from events',
      () {
    final start = DateTime(2026, 10, 1, 12);
    const initialRotation = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(
        players: [
          RotationPlayer(id: 'match-1', name: 'Ada'),
          RotationPlayer(id: 'match-2', name: 'Berta'),
          RotationPlayer(id: 'match-3', name: 'Mara'),
        ],
        positions: ['match-1', 'match-2', 'match-3'],
      ),
      right: RotationTeamState(),
      servingSide: 1,
    );
    final lineup = initialRotation.copyWith(
      left: initialRotation.left.copyWith(
        positions: const ['match-3', 'match-1', 'match-2'],
      ),
      servingSide: 0,
    );
    final match = MatchGame(
      id: 8,
      createdAt: start,
      location: '',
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
          kind: 'manual_rotation',
          category: 'Manuelle Rotation',
          occurredAt: start,
          rotationState: initialRotation.rotate(0),
        ),
        MatchEvent(
          id: 2,
          playerId: null,
          playerName: 'Eigenes Team',
          playerNumber: 0,
          kind: 'serving_side',
          category: 'Eigenes Team',
          occurredAt: start.add(const Duration(seconds: 1)),
          rotationState: initialRotation.rotate(0).copyWith(
                servingSide: 0,
                consecutiveServePoints: 0,
              ),
        ),
        MatchEvent(
          id: 3,
          playerId: null,
          playerName: 'Aufstellung',
          playerNumber: 0,
          kind: 'lineup',
          category: 'Startaufstellung',
          occurredAt: start.add(const Duration(seconds: 2)),
          rotationState: lineup,
        ),
      ],
      rotationSetup: initialRotation,
    );

    final restored = MatchGame.fromJson(match.toJson());
    final current = rotationAfterMatchEvents(restored);

    expect(current?.left.positions, ['match-3', 'match-1', 'match-2']);
    expect(current?.servingSide, 0);
    expect(
      rotationHistoryDescription(restored.events[0]),
      contains('Manuelle Rotation · Eigenes Team: Pos. 1: Berta'),
    );
    expect(
      rotationHistoryDescription(restored.events[1]),
      contains('Aufschlag korrigiert'),
    );
    final lineupHistory = restored.events.last;
    expect(
      rotationHistoryDescription(lineupHistory),
      contains('Pos. 1: Mara'),
    );
    expect(
      rotationAfterMatchEvents(undoLastMatchAction(restored))?.left.positions,
      ['match-2', 'match-3', 'match-1'],
    );
  });

  test('scoring only offers players currently on court', () {
    final match = MatchGame(
      id: 9,
      createdAt: DateTime(2026),
      location: '',
      opponentTeam: '',
      matchDateTime: DateTime(2026),
      matchTag: '',
      matchType: 'Liga',
      league: 'U13',
      players: const [
        MatchPlayer(id: 1, name: 'Ada', number: 7),
        MatchPlayer(id: 2, name: 'Berta', number: 4),
        MatchPlayer(id: 3, name: 'Mara', number: 5),
        MatchPlayer(id: 4, name: 'Eva', number: 12),
      ],
      events: const [],
      rotationSetup: const ScoreboardRotationState(
        league: 'U13',
        left: RotationTeamState(
          players: [
            RotationPlayer(id: 'match-1', name: 'Ada', number: 7),
            RotationPlayer(id: 'match-2', name: 'Berta', number: 4),
            RotationPlayer(id: 'match-3', name: 'Mara', number: 5),
            RotationPlayer(id: 'match-4', name: 'Eva', number: 12),
          ],
          positions: ['match-1', 'match-2', 'match-3'],
        ),
        right: RotationTeamState(),
        servingSide: 0,
      ),
    );

    expect(fieldPlayersForScoring(match).map((player) => player.id), [1, 2, 3]);
  });

  testWidgets(
      'serve errors do not highlight our player when the opponent serves', (
    WidgetTester tester,
  ) async {
    final database =
        await databaseFactoryMemory.openDatabase('opponent-serve-error.db');
    addTearDown(database.close);
    final start = DateTime(2026, 12, 1, 18);
    final match = MatchGame(
      id: 1,
      createdAt: start,
      location: '',
      opponentTeam: 'Gegner',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      players: const [MatchPlayer(id: 1, name: 'Ada', number: 7)],
      events: const [],
      rotationSetup: const ScoreboardRotationState(
        league: 'U13',
        left: RotationTeamState(
          players: [RotationPlayer(id: 'match-1', name: 'Ada', number: 7)],
          positions: ['match-1', null, null],
        ),
        right: RotationTeamState(),
        servingSide: 1,
      ),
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
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('record-error-button')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-category-Aufschlag')));
    await _pumpUi(tester);

    expect(find.byKey(const ValueKey('select-player-1')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('serving-player-highlight')), findsNothing);
  });

  testWidgets('scoring marks the current serving player', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MatchScorerSelectionView(
          players: const [MatchPlayer(id: 7, name: 'Ada', number: 9)],
          countdownProgress: 0,
          displayPlayerName: (player) => player.name,
          onBack: () {},
          onBookUnknown: () {},
          onSelectSpecial: (_) {},
          onSelectPlayer: (_) {},
          onSelectPlayers: (_) {},
          onMultiSelectStarted: () {},
          highlightedPlayerId: 7,
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('serving-player-highlight')),
      findsOneWidget,
    );
    expect(find.text('Aufschlag'), findsOneWidget);
  });

  testWidgets('scoring highlights setters and offers the server first', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final (league, setterId) in [('U13', 2), ('U15', 3), ('U12', null)]) {
      final database =
          await databaseFactoryMemory.openDatabase('scorer-suggestion-$league');
      addTearDown(database.close);
      final start = DateTime(2026, 12, 1, 18);
      final currentRotation = ScoreboardRotationState(
        league: league,
        left: const RotationTeamState(
          players: [
            RotationPlayer(id: 'match-1', name: 'Ada', number: 1),
            RotationPlayer(id: 'match-2', name: 'Berta', number: 2),
            RotationPlayer(id: 'match-3', name: 'Clara', number: 3),
            RotationPlayer(id: 'match-4', name: 'Dora', number: 4),
          ],
          positions: ['match-1', 'match-2', 'match-3', 'match-4'],
        ),
        right: const RotationTeamState(),
        servingSide: 0,
      );
      final match = MatchGame(
        id: 1,
        createdAt: start,
        location: '',
        opponentTeam: 'Gegner',
        matchDateTime: start,
        matchTag: '',
        matchType: 'Liga',
        league: league,
        players: const [
          MatchPlayer(id: 2, name: 'Berta', number: 2),
          MatchPlayer(id: 3, name: 'Clara', number: 3),
          MatchPlayer(id: 4, name: 'Dora', number: 4),
          MatchPlayer(id: 1, name: 'Ada', number: 1),
        ],
        events: [
          MatchEvent(
            id: 1,
            playerId: null,
            playerName: 'Mannschaft',
            playerNumber: 0,
            kind: 'manual_rotation',
            category: 'Manuelle Rotation',
            occurredAt: start,
            rotationState: currentRotation,
          ),
        ],
        rotationSetup: currentRotation.rotate(0),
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
      await _pumpUi(tester);
      await tester.tap(find.byKey(const ValueKey('record-error-button')));
      await _pumpUi(tester);
      await tester.tap(find.byKey(const ValueKey('select-category-Zuspiel')));
      await _pumpUi(tester);
      if (setterId == null) {
        expect(find.byKey(const ValueKey('setter-player-highlight')), findsNothing);
      } else {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('select-player-$setterId')),
            matching: find.byKey(const ValueKey('setter-player-highlight')),
          ),
          findsOneWidget,
        );
      }
      await tester.tap(find.byTooltip('Zur Hauptkategorie'));
      await _pumpUi(tester);
      await tester.tap(find.byKey(const ValueKey('select-category-Aufschlag')));
      await _pumpUi(tester);
      expect(find.byKey(const ValueKey('serving-player-highlight')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('select-player-1'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('select-player-2'))).dy),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpUi(tester);
    }
  });

  testWidgets('other description timeout restarts on typing and saves text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database =
        await databaseFactoryMemory.openDatabase('other-description-timeout');
    addTearDown(database.close);
    final start = DateTime(2026, 12, 1, 18);
    final match = MatchGame(
      id: 1,
      createdAt: start,
      location: '',
      opponentTeam: 'Gegner',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      players: const [MatchPlayer(id: 1, name: 'Ada', number: 1)],
      events: const [],
      rotationSetup: const ScoreboardRotationState(
        league: 'U13',
        left: RotationTeamState(
          players: [RotationPlayer(id: 'match-1', name: 'Ada', number: 1)],
          positions: ['match-1', null, null],
        ),
        right: RotationTeamState(),
        servingSide: 0,
      ),
    );
    final repository = MatchStatsRepository(database);
    await tester.runAsync(
        () => repository.save(MatchStatsState(matches: [match])));
    await tester.pumpWidget(MaterialApp(
      home: MatchStatsPage(
        database: database,
        initialMatchId: match.id,
        initialSection: 'scoring',
      ),
    ));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('record-point-button')));
    await _pumpUi(tester);
    final other = find.byKey(const ValueKey('select-category-Sonstiges'));
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
    await _pumpUi(tester);
    await tester.tap(other);
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-player-1')));
    await _pumpUi(tester);
    expect(find.text('Sonstiges beschreiben'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.enterText(find.byType(TextField).last, 'Guter');
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Sonstiges beschreiben'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Guter Ball');
    await tester.pump(const Duration(milliseconds: 6900));
    expect(find.text('Sonstiges beschreiben'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await _pumpUi(tester);
    expect(find.text('Sonstiges beschreiben'), findsNothing);
    final saved = (await tester.runAsync(repository.load))!.matches.single;
    expect(saved.events.last.category, 'Sonstiges: Guter Ball');

    await tester.tap(find.byKey(const ValueKey('record-error-button')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-category-Aufschlag')));
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('select-player-1')));
    await _pumpUi(tester);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
    await _pumpUi(tester);
    await tester.tap(
        find.byKey(const ValueKey('select-category-Aufschlag-Sonstiges')));
    await _pumpUi(tester);
    await tester.pump(const Duration(seconds: 7));
    await _pumpUi(tester);
    expect(find.text('Sonstiges beschreiben'), findsNothing);
    final afterEmpty = (await tester.runAsync(repository.load))!.matches.single;
    expect(afterEmpty.events.last.category, 'Aufschlag');
    expect(afterEmpty.events.length, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('rotation panel exposes manual correction controls', (
    WidgetTester tester,
  ) async {
    var rotationChanges = 0;
    var servingSideChanges = 0;
    const rotation = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(
        players: [
          RotationPlayer(id: 'one', name: 'Ada'),
          RotationPlayer(id: 'two', name: 'Berta'),
          RotationPlayer(id: 'three', name: 'Mara'),
        ],
        positions: ['one', 'two', 'three'],
      ),
      right: RotationTeamState(),
      servingSide: 0,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MatchRotationView(
            rotation: rotation,
            teamName: 'Eigenes Team',
            onManualRotate: () => rotationChanges++,
            onServingSideChanged: () => servingSideChanges++,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('match-manual-rotate-button')));
    await tester.tap(find.byKey(const ValueKey('match-serving-side-button')));

    expect(rotationChanges, 1);
    expect(servingSideChanges, 1);
  });

  test('team jersey number sync updates match and rotation roster', () {
    final match = MatchGame(
      id: 10,
      createdAt: DateTime(2026),
      location: '',
      opponentTeam: '',
      matchDateTime: DateTime(2026),
      matchTag: '',
      matchType: 'Liga',
      teamId: 3,
      players: const [
        MatchPlayer(
          id: 1,
          name: 'Ada',
          number: 7,
          teamPlayerId: 4,
          sourceTeamId: 3,
        ),
        MatchPlayer(id: 2, name: 'Manual', number: 9),
      ],
      events: const [],
      rotationSetup: const ScoreboardRotationState(
        league: 'U13',
        left: RotationTeamState(
          players: [
            RotationPlayer(id: 'match-1', name: 'Ada', number: 7),
            RotationPlayer(id: 'match-2', name: 'Manual', number: 9),
          ],
          positions: ['match-1', 'match-2', null],
        ),
        right: RotationTeamState(),
        servingSide: 0,
      ),
    );
    const team = Team(
      id: 3,
      name: 'Team',
      players: [
        TeamPlayer(
          id: 4,
          name: 'Ada',
          number: 15,
          birthDate: null,
          position: '',
          profile: '',
        ),
      ],
      coaches: [],
    );

    final synced = syncMatchPlayerNumbersFromTeam(match, team);

    expect(synced.players.map((player) => player.number), [15, 9]);
    expect(synced.rotationSetup?.left.players.first.number, 15);
    expect(synced.rotationSetup?.left.players.last.number, 9);
  });

  test('match statistics export builds a PDF with chart data', () async {
    final match = MatchGame(
      id: 7,
      createdAt: DateTime(2026, 6, 1),
      location: 'Halle',
      opponentTeam: 'Team Rot',
      matchDateTime: DateTime(2026, 6, 1, 18),
      matchTag: '',
      matchType: 'Liga',
      matchReport: 'Schneller Start und starke Abwehr.',
      players: const [MatchPlayer(id: 1, name: 'Ada', number: 7)],
      events: [
        MatchEvent(
          id: 1,
          playerId: 1,
          playerName: 'Ada',
          playerNumber: 7,
          kind: 'point',
          category: 'Aufschlag · Ass',
          occurredAt: DateTime(2026, 6, 1, 18),
        ),
        MatchEvent(
          id: 2,
          playerId: 1,
          playerName: 'Ada',
          playerNumber: 7,
          kind: 'error',
          category: 'Annahme · Zugeschaut',
          occurredAt: DateTime(2026, 6, 1, 18, 5),
        ),
        MatchEvent(
          id: 3,
          playerId: 1,
          playerName: 'Ada',
          playerNumber: 7,
          kind: 'point',
          category: 'Angriff',
          occurredAt: DateTime(2026, 6, 1, 18, 6),
        ),
        MatchEvent(
          id: 4,
          playerId: 1,
          playerName: 'Ada',
          playerNumber: 7,
          kind: 'error',
          category: 'Aufschlag · Ball ins Netz',
          occurredAt: DateTime(2026, 6, 1, 18, 7),
        ),
      ],
    );
    final secondMatch = MatchGame(
      id: 8,
      createdAt: DateTime(2026, 6, 2),
      location: 'Halle B',
      opponentTeam: 'Team Blau',
      matchDateTime: DateTime(2026, 6, 2, 19),
      matchTag: '',
      matchType: 'Turnier',
      matchReport: 'Entscheidung im letzten Satz.',
      players: const [MatchPlayer(id: 2, name: 'Berta', number: 8)],
      events: [
        MatchEvent(
          id: 1,
          playerId: null,
          playerName: 'Gegner',
          playerNumber: 0,
          kind: 'point',
          category: 'Gegnerfehler',
          occurredAt: DateTime(2026, 6, 2, 19),
        ),
      ],
    );
    final selectedMatches = [secondMatch, match];
    final combinedMatch = combineMatchesForStatistics(selectedMatches);
    final comparison = matchComparisonTrendSamples(selectedMatches);
    final firstSamples =
        comparison.where((sample) => sample.matchIndex == 0).toList();
    final secondSamples =
        comparison.where((sample) => sample.matchIndex == 1).toList();
    expect(firstSamples.first.time, match.matchDateTime);
    for (final samples in [firstSamples, secondSamples]) {
      expect(samples.first.beginsMatch, isTrue);
      expect(samples.first.points, 0);
      expect(samples.first.errors, 0);
      expect(samples.first.opponentErrors, 0);
      expect(samples.last.endsMatch, isTrue);
    }
    expect(firstSamples.last.points, 2);
    expect(firstSamples.last.errors, 2);
    expect(secondSamples.last.points, 1);
    expect(secondSamples.last.errors, 0);
    expect(secondSamples.last.opponentErrors, 1);
    final emptyComparison = matchComparisonTrendSamples([
      secondMatch.copyWith(events: const []),
    ]);
    expect(emptyComparison, hasLength(2));
    expect(emptyComparison.every((sample) => sample.points == 0), isTrue);
    expect(
      AppBackupService.matchExportFileName(selectedMatches, extension: 'pdf'),
      '2026-06-01_18-00_halle_team-rot_team-blau.pdf',
    );
    expect(
      AppBackupService.matchExportFileName([secondMatch, match, secondMatch],
          extension: 'vace'),
      '2026-06-01_18-00_halle_team-rot_team-blau.vace',
    );
    expect(
      AppBackupService.matchExportFileName([
        match.copyWith(
            location: 'München / Süd: Halle', opponentTeam: 'Äußere'),
      ], extension: 'pdf', suffix: 'statistik_a4-hoch'),
      '2026-06-01_18-00_muenchen-sued-halle_aeussere_statistik_a4-hoch.pdf',
    );
    expect(
      AppBackupService.matchExportFileName([
        match.copyWith(location: '', opponentTeam: ''),
      ], extension: 'pdf'),
      '2026-06-01_18-00_ort-offen_gegner-offen.pdf',
    );

    final bytes = await AppBackupService.buildMatchStatsPdf(
      combinedMatch,
      title: 'Statistik · 2 Spiele',
      sourceMatches: selectedMatches,
    );
    final summaryOnlyBytes = await AppBackupService.buildMatchStatsPdf(
      combinedMatch,
      title: 'Statistik · 2 Spiele',
    );

    expect(bytes.length, greaterThan(1000));
    expect(bytes.take(5).toList(), [0x25, 0x50, 0x44, 0x46, 0x2D]);
    final exportedMatches =
        AppBackupService.buildMatchesBackup(selectedMatches)['matches'] as List;
    expect(
      exportedMatches
          .map((entry) => (entry as Map<String, dynamic>)['opponentTeam']),
      ['Team Rot', 'Team Blau'],
    );
    int pageCount(List<int> pdfBytes) => RegExp(r'/Type\s*/Page\b')
        .allMatches(String.fromCharCodes(pdfBytes))
        .length;
    expect(pageCount(bytes), greaterThan(pageCount(summaryOnlyBytes)));
    final continuousBytes = await AppBackupService.buildMatchStatsPdf(
      combinedMatch,
      title: 'Statistik · 2 Spiele',
      sourceMatches: selectedMatches,
      landscape: true,
      continuous: true,
    );
    expect(pageCount(continuousBytes), 1);
    final continuousPageBox = RegExp(
      r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]',
    ).firstMatch(String.fromCharCodes(continuousBytes));
    expect(continuousPageBox, isNotNull);
    expect(
      double.parse(continuousPageBox!.group(1)!),
      greaterThan(800),
    );
    expect(
      double.parse(continuousPageBox.group(2)!),
      greaterThan(double.parse(continuousPageBox.group(1)!)),
    );

    final tiledBytes = await AppBackupService.buildMatchStatsPdf(
      combinedMatch,
      title: 'Statistik · 2 Spiele',
      sourceMatches: selectedMatches,
      tiled: true,
    );
    final tiledPageBoxes = RegExp(
      r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]',
    ).allMatches(String.fromCharCodes(tiledBytes));
    expect(tiledPageBoxes.length, greaterThan(1));
    for (final pageBox in tiledPageBoxes) {
      expect(double.parse(pageBox.group(1)!), closeTo(595.28, 1));
      expect(double.parse(pageBox.group(2)!), closeTo(841.89, 1));
    }
    final previewDirectory = Platform.environment['VOLLEYACE_PDF_PREVIEW_DIR'];
    if (previewDirectory != null) {
      await Directory(previewDirectory).create(recursive: true);
      await File('$previewDirectory/tiled.pdf').writeAsBytes(tiledBytes);
    }

    final singleMatchBytes = await AppBackupService.buildMatchStatsPdf(
      match,
      title: 'Statistik · Team Rot',
    );
    expect(singleMatchBytes.take(5).toList(), [0x25, 0x50, 0x44, 0x46, 0x2D]);
    final landscapeBytes = await AppBackupService.buildMatchStatsPdf(
      match,
      title: 'Statistik · Team Rot',
      landscape: true,
    );
    expect(landscapeBytes.take(5).toList(), [0x25, 0x50, 0x44, 0x46, 0x2D]);
    expect(landscapeBytes.length, greaterThan(1000));

    final historyMatch = match.copyWith(
      matchReport: 'Starker Auftakt, hart umkämpft.',
      events: [
        ...match.events,
        MatchEvent(
          id: 5,
          playerId: 2,
          playerName: 'Berta',
          playerNumber: 8,
          kind: 'substitution',
          category: 'Spielerwechsel',
          occurredAt: DateTime(2026, 6, 1, 18, 8),
          rotationPosition: 3,
          replacedPlayerId: 1,
          replacedPlayerName: 'Ada',
          replacedPlayerNumber: 7,
        ),
        MatchEvent(
          id: 6,
          playerId: null,
          playerName: 'Punktestand',
          playerNumber: 0,
          kind: matchScoreCorrectionKind,
          category: '3:1 → 25:20',
          correctedUs: 25,
          correctedOpponent: 20,
          occurredAt: DateTime(2026, 6, 1, 18, 9),
        ),
      ],
    );
    final historyBytes =
        await AppBackupService.buildMatchHistoryPdf(historyMatch);
    expect(historyBytes.take(5).toList(), [0x25, 0x50, 0x44, 0x46, 0x2D]);
    expect(historyBytes.length, greaterThan(1000));
    expect(pageCount(historyBytes), 1);
    final historyPageBox = RegExp(
      r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]',
    ).firstMatch(String.fromCharCodes(historyBytes));
    expect(historyPageBox, isNotNull);
    expect(
      double.parse(historyPageBox!.group(1)!),
      greaterThan(double.parse(historyPageBox.group(2)!)),
    );
    final completeBytes = await AppBackupService.buildMatchStatsPdf(
      historyMatch,
      title: 'Gesamtexport · Team Rot',
      includeFullMatchDetails: true,
      landscape: true,
      continuous: true,
    );
    final continuousStatsBytes = await AppBackupService.buildMatchStatsPdf(
      match,
      title: 'Statistik · Team Rot',
      landscape: true,
      continuous: true,
    );
    final shortPageBox = RegExp(
      r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]',
    ).firstMatch(String.fromCharCodes(continuousStatsBytes));
    expect(shortPageBox, isNotNull);
    expect(double.parse(shortPageBox!.group(2)!), lessThan(2200));
    expect(completeBytes.take(5).toList(), [0x25, 0x50, 0x44, 0x46, 0x2D]);
    expect(completeBytes.length, greaterThan(continuousStatsBytes.length));
    expect(pageCount(completeBytes), 1);
    final completeMultiBytes = await AppBackupService.buildMatchStatsPdf(
      combinedMatch,
      title: 'Gesamtexport · 2 Spiele',
      sourceMatches: selectedMatches,
      includeFullMatchDetails: true,
      landscape: true,
      continuous: true,
    );
    expect(pageCount(completeMultiBytes), 1);
    expect(completeMultiBytes.length, greaterThan(continuousBytes.length));

    void expectPortraitA4(List<int> bytes) {
      final boxes = RegExp(
        r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]',
      ).allMatches(String.fromCharCodes(bytes));
      expect(boxes, isNotEmpty);
      for (final box in boxes) {
        expect(double.parse(box.group(1)!), closeTo(595.28, 0.1));
        expect(double.parse(box.group(2)!), closeTo(841.89, 0.1));
      }
    }

    final printableComplete = await AppBackupService.buildMatchStatsPdf(
      combinedMatch,
      title: 'Gesamtexport Druck',
      sourceMatches: selectedMatches,
      includeFullMatchDetails: true,
      landscape: true,
    );
    expect(pageCount(printableComplete), greaterThan(1));
    expectPortraitA4(printableComplete);

    final longHistory = match.copyWith(
        events: List.generate(
      70,
      (index) => MatchEvent(
        id: index + 1,
        playerId: 1,
        playerName: 'Ada',
        playerNumber: 7,
        kind: index.isEven ? 'point' : 'error',
        category: 'Kategorie $index',
        occurredAt: DateTime(2026, 6, 1, 18, index),
      ),
    ));
    final printableHistory = await AppBackupService.buildMatchHistoryPdf(
      longHistory,
      continuous: false,
    );
    expect(pageCount(printableHistory), greaterThan(1));
    expectPortraitA4(printableHistory);
    final printableCategories = await AppBackupService.buildMatchStatsPdf(
      longHistory,
      title: 'Viele Kategorien',
      landscape: true,
    );
    expectPortraitA4(printableCategories);
  });

  test('portrait PDF places at most three player charts on each page',
      () async {
    final match = MatchGame(
      id: 51,
      createdAt: DateTime(2026, 10, 27),
      location: 'Sporthalle',
      opponentTeam: 'Team Rot',
      matchDateTime: DateTime(2026, 10, 27, 18, 30),
      matchTag: '',
      matchType: 'Liga',
      players: List.generate(
          8,
          (index) => MatchPlayer(
                id: index + 1,
                name: 'Spieler ${index + 1}',
                number: index + 1,
              )),
      events: List.generate(
          80,
          (index) => MatchEvent(
                id: index + 1,
                playerId: index % 8 + 1,
                playerName: 'Spieler ${index % 8 + 1}',
                playerNumber: index % 8 + 1,
                kind: index % 8 != 7 && index % 3 == 0 ? 'error' : 'point',
                category: [
                  'Aufschlag',
                  'Angriff',
                  'Block',
                  'Sonstiges'
                ][index % 4],
                occurredAt: DateTime(2026, 10, 27, 18, 30 + index),
              )),
    );
    final portrait = await AppBackupService.buildMatchStatsPdf(
      match,
      title: 'Statistik',
    );
    final endless = await AppBackupService.buildMatchStatsPdf(
      match,
      title: 'Statistik',
      landscape: true,
      continuous: true,
    );
    int pages(List<int> bytes) => RegExp(r'/Type\s*/Page\b')
        .allMatches(String.fromCharCodes(bytes))
        .length;
    expect(pages(portrait), 7);
    expect(pages(endless), 1);
    final output = Platform.environment['VOLLEYACE_PDF_PREVIEW_DIR'];
    if (output != null) {
      await Directory(output).create(recursive: true);
      await File('$output/portrait.pdf').writeAsBytes(portrait);
      await File('$output/endless.pdf').writeAsBytes(endless);
    }
  });

  test('match rotation follows scored point events', () {
    final match = MatchGame(
      id: 4,
      createdAt: DateTime(2026),
      location: 'Halle',
      opponentTeam: 'Team Rot',
      matchDateTime: DateTime(2026),
      matchTag: '',
      matchType: 'Liga',
      league: 'U13',
      players: const [
        MatchPlayer(id: 1, name: 'Ada', number: 7),
        MatchPlayer(id: 2, name: 'Berta', number: 4),
        MatchPlayer(id: 3, name: 'Mara', number: 5),
      ],
      events: [
        MatchEvent(
          id: 1,
          playerId: 1,
          playerName: 'Ada',
          playerNumber: 7,
          kind: 'point',
          category: 'Ass',
          occurredAt: DateTime(2026, 1, 1, 12),
        ),
      ],
      rotationSetup: const ScoreboardRotationState(
        league: 'U13',
        left: RotationTeamState(
          name: 'Eigenes Team',
          players: [
            RotationPlayer(id: 'match-1', name: 'Ada', number: 7),
            RotationPlayer(id: 'match-2', name: 'Berta', number: 4),
            RotationPlayer(id: 'match-3', name: 'Mara', number: 5),
          ],
          positions: ['match-1', 'match-2', 'match-3'],
        ),
        right: RotationTeamState(),
        servingSide: 1,
      ),
    );
    final currentRotation = rotationAfterMatchEvents(match);

    expect(currentRotation?.left.positions, [
      'match-2',
      'match-3',
      'match-1',
    ]);
    expect(currentRotation?.servingSide, 0);
  });

  test('undo replays match points and substitutions back to prior rotation',
      () {
    final match = MatchGame(
      id: 8,
      createdAt: DateTime(2026),
      location: '',
      opponentTeam: 'Team Rot',
      matchDateTime: DateTime(2026),
      matchTag: '',
      matchType: 'Liga',
      league: 'U13',
      players: const [],
      events: [
        MatchEvent(
          id: 1,
          playerId: 1,
          playerName: 'Ada',
          playerNumber: 7,
          kind: 'point',
          category: 'Ass',
          occurredAt: DateTime(2026, 7, 1, 12),
        ),
        MatchEvent(
          id: 2,
          playerId: 4,
          playerName: 'Eva',
          playerNumber: 12,
          kind: 'substitution',
          category: 'Spielerwechsel',
          occurredAt: DateTime(2026, 7, 1, 12, 1),
          rotationPosition: 0,
        ),
      ],
      rotationSetup: const ScoreboardRotationState(
        league: 'U13',
        left: RotationTeamState(
          players: [
            RotationPlayer(id: 'match-1', name: 'Ada', number: 7),
            RotationPlayer(id: 'match-2', name: 'Berta', number: 4),
            RotationPlayer(id: 'match-3', name: 'Mara', number: 5),
            RotationPlayer(id: 'match-4', name: 'Eva', number: 12),
          ],
          positions: ['match-1', 'match-2', 'match-3'],
        ),
        right: RotationTeamState(),
        servingSide: 1,
      ),
    );

    final afterSubstitution = rotationAfterMatchEvents(match);
    final afterUndoSubstitution =
        rotationAfterMatchEvents(undoLastMatchAction(match));
    final afterUndoPoint = rotationAfterMatchEvents(
        undoLastMatchAction(undoLastMatchAction(match)));

    expect(afterSubstitution?.left.positions, [
      'match-4',
      'match-3',
      'match-1',
    ]);
    expect(afterUndoSubstitution?.left.positions, [
      'match-2',
      'match-3',
      'match-1',
    ]);
    expect(afterUndoPoint?.left.positions, ['match-1', 'match-2', 'match-3']);
    expect(undoLastMatchAction(undoLastMatchAction(match)).events, isEmpty);
  });

  testWidgets('match rotation view mirrors its single team court', (
    WidgetTester tester,
  ) async {
    const teamColor = Color(0xFF008577);
    const rotation = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(
        players: [
          RotationPlayer(id: 'one', name: 'Ada', number: 7),
          RotationPlayer(id: 'two', name: 'Berta', number: 4),
          RotationPlayer(id: 'three', name: 'Mara', number: 5),
        ],
        positions: ['one', 'two', 'three'],
      ),
      right: RotationTeamState(),
      servingSide: 0,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 600,
              child: MatchRotationView(
                rotation: rotation,
                teamName: 'SV Beispiel',
                teamColor: teamColor,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('match-rotation-court')), findsOneWidget);
    final courtSize = tester.getSize(
      find.byKey(const ValueKey('match-rotation-court')),
    );
    expect(courtSize.width, courtSize.height);
    expect(find.byKey(const ValueKey('match-rotation-position-0')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('match-rotation-position-1')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('match-rotation-position-2')),
        findsOneWidget);
    final playerDecoration = tester
        .widget<Container>(
          find.byKey(const ValueKey('match-rotation-player-0')),
        )
        .decoration as BoxDecoration;
    expect(playerDecoration.shape, BoxShape.circle);
    expect(playerDecoration.color, teamColor);
    expect(
      (tester
              .widget<Container>(
                find.byKey(const ValueKey('match-rotation-position-badge-0')),
              )
              .decoration as BoxDecoration)
          .color,
      teamColor,
    );
    final courtRect = tester.getRect(
      find.byKey(const ValueKey('match-rotation-court')),
    );
    final positionTwoBefore = tester.getCenter(
      find.byKey(const ValueKey('match-rotation-player-1')),
    );
    expect(positionTwoBefore.dx,
        greaterThan(courtRect.left + courtRect.width * 2 / 3));
    final playerBefore = tester.getCenter(
      find.byKey(const ValueKey('match-rotation-player-0')),
    );

    await tester.tap(find.text('Rechts'));
    await tester.pump();
    final playerAfter = tester.getCenter(
      find.byKey(const ValueKey('match-rotation-player-0')),
    );
    expect(
      (playerBefore.dx + playerAfter.dx) / 2,
      closeTo(courtRect.center.dx, 1),
    );
    expect(playerBefore.dy, greaterThan(courtRect.center.dy));
    expect(playerAfter.dy, lessThan(courtRect.center.dy));
    final positionTwoAfter = tester.getCenter(
      find.byKey(const ValueKey('match-rotation-player-1')),
    );
    expect(positionTwoAfter.dx, lessThan(courtRect.left + courtRect.width / 3));
    expect(find.byKey(const ValueKey('match-rotation-court')), findsOneWidget);
  });

  testWidgets('rotation marks position one only when our team serves', (
    WidgetTester tester,
  ) async {
    const rotation = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(
        players: [RotationPlayer(id: 'one', name: 'Ada', number: 7)],
        positions: ['one', null, null],
      ),
      right: RotationTeamState(),
      servingSide: 0,
    );
    Widget view(ScoreboardRotationState state, int number) => MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MatchRotationView(
                rotation: state,
                teamName: 'Team',
                serveNumber: number,
              ),
            ),
          ),
        );

    await tester.pumpWidget(view(rotation, 1));
    expect(find.byKey(const ValueKey('match-rotation-server-indicator')),
        findsOneWidget);
    expect(find.text('1'), findsWidgets);
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey('match-rotation-serve-number')))
          .data,
      '1',
    );
    await tester.pumpWidget(view(rotation, 2));
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey('match-rotation-serve-number')))
          .data,
      '2',
    );
    await tester.pumpWidget(view(rotation.copyWith(servingSide: 1), 1));
    expect(find.byKey(const ValueKey('match-rotation-server-indicator')),
        findsNothing);
    await tester.pumpWidget(view(rotation.copyWith(servingSide: -1), 1));
    expect(find.byKey(const ValueKey('match-rotation-server-indicator')),
        findsNothing);
  });

  testWidgets('match rotation view supports drag and drop position swaps', (
    WidgetTester tester,
  ) async {
    const rotation = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(
        players: [
          RotationPlayer(id: 'one', name: 'Ada', number: 7),
          RotationPlayer(id: 'two', name: 'Berta', number: 4),
          RotationPlayer(id: 'three', name: 'Mara', number: 5),
        ],
        positions: ['one', 'two', 'three'],
      ),
      right: RotationTeamState(),
      servingSide: 0,
    );
    (int, int)? swappedPositions;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 600,
              child: MatchRotationView(
                rotation: rotation,
                teamName: 'SV Beispiel',
                onPositionSwap: (first, second) {
                  swappedPositions = (first, second);
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.drag(
      find.byKey(const ValueKey('drag-rotation-position-0')),
      tester.getCenter(find.byKey(const ValueKey('drop-rotation-position-2'))) -
          tester.getCenter(
              find.byKey(const ValueKey('drag-rotation-position-0'))),
    );
    await tester.pumpAndSettle();

    expect(swappedPositions, (0, 2));
  });

  test('selected matches combine player and event totals', () {
    final matches = [
      MatchGame(
        id: 1,
        createdAt: DateTime(2026, 5, 1),
        location: 'Halle A',
        opponentTeam: 'Team Eins',
        matchDateTime: DateTime(2026, 5, 1),
        matchTag: '',
        matchType: 'Liga',
        players: const [MatchPlayer(id: 1, name: 'Ada', number: 7)],
        events: [
          MatchEvent(
            id: 1,
            playerId: 1,
            playerName: 'Ada',
            playerNumber: 7,
            kind: 'point',
            category: 'Ass',
            occurredAt: DateTime(2026, 5, 1, 12),
          ),
        ],
      ),
      MatchGame(
        id: 2,
        createdAt: DateTime(2026, 5, 2),
        location: 'Halle B',
        opponentTeam: 'Team Zwei',
        matchDateTime: DateTime(2026, 5, 2),
        matchTag: '',
        matchType: 'Turnier',
        players: const [MatchPlayer(id: 1, name: 'Ada', number: 7)],
        events: [
          MatchEvent(
            id: 1,
            playerId: 1,
            playerName: 'Ada',
            playerNumber: 7,
            kind: 'error',
            category: 'Aufschlag',
            occurredAt: DateTime(2026, 5, 2, 12),
          ),
        ],
      ),
    ];
    final combined = combineMatchesForStatistics(matches);

    expect(combined.opponentTeam, '2 Spiele');
    expect(combined.players, hasLength(1));
    expect(combined.players.single.name, 'Ada');
    expect(combined.events, hasLength(2));
    expect(combined.events.map((event) => event.kind), ['point', 'error']);
    expect(combined.events.map((event) => event.playerId), [1, 1]);

    final backup = AppBackupService.buildMatchesBackup(matches);
    expect(backup['type'], 'matches');
    expect(backup['matches'], hasLength(2));

    final unrelated = MatchGame(
      id: 3,
      createdAt: DateTime(2026, 4, 1),
      location: '',
      opponentTeam: 'Unverändert',
      matchDateTime: DateTime(2026, 4, 1),
      matchTag: '',
      matchType: 'Liga',
      players: const [],
      events: const [],
    );
    final merged = AppBackupService.mergeMatchesById(
      [unrelated, matches.first.copyWith(opponentTeam: 'Alter Stand')],
      matches,
    );
    expect(merged, hasLength(3));
    expect(
        merged.firstWhere((match) => match.id == 1).opponentTeam, 'Team Eins');
    expect(merged.firstWhere((match) => match.id == 3).opponentTeam,
        'Unverändert');
  });

  test('Unknown and team scorers stay separate in combined statistics', () {
    MatchGame matchWithScorers(int id) => MatchGame(
          id: id,
          createdAt: DateTime(2026, 8, id),
          location: '',
          opponentTeam: 'Team $id',
          matchDateTime: DateTime(2026, 8, id),
          matchTag: '',
          matchType: 'Liga',
          players: const [],
          events: [
            MatchEvent(
              id: 1,
              playerId: -1,
              playerName: 'Unbekannt',
              playerNumber: 0,
              kind: 'point',
              category: 'Sonstiges',
              occurredAt: DateTime(2026, 8, id, 12),
            ),
            MatchEvent(
              id: 2,
              playerId: -2,
              playerName: 'Mannschaft',
              playerNumber: 0,
              kind: 'point',
              category: 'Gegnerfehler',
              occurredAt: DateTime(2026, 8, id, 12, 1),
            ),
          ],
        );

    final combined = combineMatchesForStatistics([
      matchWithScorers(1),
      matchWithScorers(2),
    ]);

    expect(combined.players.map((player) => player.name), [
      'Unbekannt',
      'Mannschaft',
    ]);
    expect(combined.events.map((event) => event.playerId), [1, 2, 1, 2]);
  });

  test('match list ordering uses scheduled game date and time', () {
    MatchGame match(int id, DateTime createdAt, DateTime matchDateTime) =>
        MatchGame(
          id: id,
          createdAt: createdAt,
          location: '',
          opponentTeam: 'Team $id',
          matchDateTime: matchDateTime,
          matchTag: '',
          matchType: 'Liga',
          players: const [],
          events: const [],
        );

    final newerGame = match(
      1,
      DateTime(2026, 5, 1),
      DateTime(2026, 6, 10, 20),
    );
    final laterCreated = match(
      2,
      DateTime(2026, 6, 12),
      DateTime(2026, 6, 10, 18),
    );

    expect(compareMatchesByGameTime(newerGame, laterCreated), lessThan(0));
    expect(compareMatchesByGameTime(laterCreated, newerGame), greaterThan(0));
  });

  test(
      'match overview free-text filter searches opponent, location, and player',
      () {
    final start = DateTime(2026, 10, 1, 18);
    MatchGame match({
      required int id,
      required String opponent,
      required String location,
      required String player,
    }) =>
        MatchGame(
          id: id,
          createdAt: start,
          location: location,
          opponentTeam: opponent,
          matchDateTime: start,
          matchTag: '',
          matchType: 'Liga',
          players: [MatchPlayer(id: id, name: player, number: id)],
          events: const [],
        );
    final matches = [
      match(
        id: 1,
        opponent: 'Team Rot',
        location: 'Halle Nord',
        player: 'Ada',
      ),
      match(
        id: 2,
        opponent: 'Team Blau',
        location: 'Halle Süd',
        player: 'Berta',
      ),
    ];

    expect(
      filterMatchesForOverview(matches, opponent: 'rot')
          .map((match) => match.id),
      [1],
    );
    expect(
      filterMatchesForOverview(matches, location: 'SÜD')
          .map((match) => match.id),
      [2],
    );
    expect(
      filterMatchesForOverview(matches, player: 'ada').map((match) => match.id),
      [1],
    );
    expect(
      filterMatchesForOverview(matches, query: 'Halle Nord')
          .map((match) => match.id),
      [1],
    );
    expect(
      filterMatchesForOverview(matches, query: 'Berta')
          .map((match) => match.id),
      [2],
    );
  });

  test('player trend marks court presence and set changes', () {
    final start = DateTime(2026, 10, 1, 18);
    MatchEvent event(
      int id,
      String kind,
      int? playerId,
      int minute, {
      int? replacedPlayerId,
    }) =>
        MatchEvent(
          id: id,
          playerId: playerId,
          playerName: playerId == 1 ? 'Ada' : 'Berta',
          playerNumber: playerId ?? 0,
          kind: kind,
          category: kind == 'manual_set_end' ? 'Manuell' : 'Block',
          occurredAt: start.add(Duration(minutes: minute)),
          replacedPlayerId: replacedPlayerId,
        );
    final match = MatchGame(
      id: 1,
      createdAt: start,
      location: 'Halle',
      opponentTeam: 'Team Rot',
      matchDateTime: start,
      matchTag: '',
      matchType: 'Liga',
      players: const [
        MatchPlayer(id: 1, name: 'Ada', number: 7),
        MatchPlayer(id: 2, name: 'Berta', number: 8),
        MatchPlayer(id: 3, name: 'Cara', number: 10),
        MatchPlayer(id: 4, name: 'Dora', number: 11),
      ],
      events: [
        event(1, 'point', 1, 0),
        event(2, 'substitution', 2, 5, replacedPlayerId: 1),
        event(3, 'point', 2, 10),
        event(4, 'manual_set_end', null, 20),
        event(5, 'substitution', 1, 21, replacedPlayerId: 2),
        event(6, 'point', 1, 30),
      ],
      rotationSetup: const ScoreboardRotationState(
        league: 'U13',
        left: RotationTeamState(
          players: [
            RotationPlayer(id: 'match-1', name: 'Ada'),
            RotationPlayer(id: 'match-2', name: 'Berta'),
            RotationPlayer(id: 'match-3', name: 'Cara', number: 10),
          ],
          positions: ['match-1', 'match-2', null],
        ),
        right: RotationTeamState(),
        servingSide: 0,
      ),
    );

    final samples = matchPlayerTrendSamples(match, [match], 1);

    expect(samples.first.playerOnCourt, isTrue);
    expect(samples[2].playerOnCourt, isFalse);
    expect(samples[2].playerInMatchRoster, isTrue);
    expect(samples[4].endsSet, isTrue);
    expect(samples[4].setNumber, 1);
    expect(samples[5].playerOnCourt, isFalse);
    expect(samples[5].playerInMatchRoster, isTrue);
    expect(samples[5].setNumber, 2);
    expect(samples[6].playerOnCourt, isTrue);
    expect(samples.last.playerOnCourt, isTrue);
    expect(samples.last.endsMatch, isTrue);

    final unusedPlayerSamples = matchPlayerTrendSamples(match, [match], 3);
    expect(unusedPlayerSamples.first.playerInMatchRoster, isTrue);
    expect(unusedPlayerSamples.first.playerOnCourt, isFalse);
    final absentPlayerSamples = matchPlayerTrendSamples(match, [match], 4);
    expect(absentPlayerSamples.first.playerInMatchRoster, isFalse);
    expect(absentPlayerSamples.first.playerOnCourt, isFalse);
  });

  testWidgets('player trend chart shows status colors and boundary legends', (
    WidgetTester tester,
  ) async {
    final start = DateTime(2026, 10, 1, 18);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MatchStatsTrendChart(
            title: 'Ada',
            samples: [
              MatchTrendSample(
                time: start,
                points: 0,
                errors: 0,
                opponentErrors: 0,
                playerOnCourt: true,
                playerInMatchRoster: true,
                setNumber: 1,
              ),
              MatchTrendSample(
                time: start.add(const Duration(minutes: 5)),
                points: 1,
                errors: 0,
                opponentErrors: 0,
                playerOnCourt: false,
                playerInMatchRoster: true,
                setNumber: 1,
                endsSet: true,
              ),
              MatchTrendSample(
                time: start.add(const Duration(minutes: 20)),
                points: 1,
                errors: 0,
                opponentErrors: 0,
                playerOnCourt: false,
                playerInMatchRoster: false,
                setNumber: 2,
                endsMatch: true,
              ),
            ],
            timeoutMarkers: const [],
            height: 180,
          ),
        ),
      ),
    );

    expect(find.text('Auf dem Feld'), findsOneWidget);
    expect(find.text('Bank · gespielt'), findsOneWidget);
    expect(find.text('Nicht eingesetzt'), findsOneWidget);
    expect(find.text('Satzende'), findsOneWidget);
    expect(find.text('Spielende'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('trend-chart-content-Ada')), findsOneWidget);
  });

  testWidgets('team scoring opens with a removable team identity filter',
      (WidgetTester tester) async {
    final database =
        await databaseFactoryMemory.openDatabase('team-score-filter.db');
    addTearDown(database.close);
    final date = DateTime(2026, 12, 1, 18);
    MatchGame match(int id, int teamId) => MatchGame(
          id: id,
          createdAt: date,
          location: 'Halle',
          opponentTeam: 'Gegner $id',
          matchDateTime: date,
          matchTag: '',
          matchType: 'Liga',
          teamId: teamId,
          players: const [],
          events: const [],
        );
    await tester.runAsync(() async {
      await TeamsRepository(database).save(const [
        Team(id: 1, name: 'Team A', players: [], coaches: []),
        Team(id: 2, name: 'Team B', players: [], coaches: []),
      ]);
      await MatchStatsRepository(database).save(MatchStatsState(matches: [
        match(1, 1),
        match(2, 2),
      ]));
    });
    await tester.pumpWidget(MaterialApp(
      home: TeamsPage(database: database, initialTeamId: 1),
    ));
    await _pumpUi(tester);
    await tester.tap(find.text('Punktewertungen'));
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('match-team-filter')), findsOneWidget);
    expect(find.byKey(const ValueKey('match-row-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('match-row-2')), findsNothing);
    expect(find.text('Team A • Liga • 18:00 • Halle'), findsOneWidget);
    tester
        .widget<InputChip>(find.byKey(const ValueKey('match-team-filter')))
        .onDeleted!();
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('match-row-2')), findsOneWidget);
  });

  testWidgets('match overview filters and multi-statistics show match details',
      (
    WidgetTester tester,
  ) async {
    final database =
        await databaseFactoryMemory.openDatabase('match-overview.db');
    final firstStart = DateTime(2026, 10, 4, 18);
    final secondStart = DateTime(2026, 10, 5, 20);
    MatchEvent scoreEvent(
      int id,
      int playerId,
      String playerName,
      String kind,
      DateTime time,
    ) =>
        MatchEvent(
          id: id,
          playerId: playerId,
          playerName: playerName,
          playerNumber: playerId == 1 ? 7 : 8,
          kind: kind,
          category: 'Block',
          occurredAt: time,
        );
    final firstMatch = MatchGame(
      id: 1,
      createdAt: firstStart,
      location: 'Halle Nord',
      opponentTeam: 'Team Rot',
      matchDateTime: firstStart,
      matchTag: 'Heimspiel',
      matchType: 'Liga',
      coaches: const [MatchCoach(id: 1, name: 'Coach Mara')],
      players: const [MatchPlayer(id: 1, name: 'Ada', number: 7)],
      events: [scoreEvent(1, 1, 'Ada', 'point', firstStart)],
      rotationSetup: const ScoreboardRotationState(
        league: 'U13',
        left: RotationTeamState(
          name: 'SV Nord',
          players: [
            RotationPlayer(id: 'team-4-101', name: 'Ada', number: 7),
          ],
          positions: ['team-4-101', null, null],
        ),
        right: RotationTeamState(),
        servingSide: 0,
      ),
    );
    final secondMatch = MatchGame(
      id: 2,
      createdAt: secondStart,
      location: 'Halle Süd',
      opponentTeam: 'Team Blau',
      matchDateTime: secondStart,
      matchTag: '',
      matchType: 'Turnier',
      players: const [MatchPlayer(id: 2, name: 'Berta', number: 8)],
      events: [scoreEvent(1, 2, 'Berta', 'error', secondStart)],
    );
    final combinedMatches = combineMatchesForStatistics(
      [firstMatch, secondMatch],
    );
    final adaTrendSamples = matchPlayerTrendSamples(
      combinedMatches,
      [firstMatch, secondMatch],
      combinedMatches.players.singleWhere((player) => player.name == 'Ada').id,
    );
    expect(adaTrendSamples.first.playerInMatchRoster, isTrue);
    await tester.runAsync(
      () => MatchStatsRepository(database).save(
        MatchStatsState(matches: [firstMatch, secondMatch]),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: MatchStatsPage(database: database)),
    );
    await _pumpUi(tester);

    expect(find.byKey(const ValueKey('match-date-group-2026-10-4')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('match-date-group-2026-10-5')),
        findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('match-row-2')),
        matching: find.text('Turnier • 20:00 • Halle Süd'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Ohne Stichwort'), findsNothing);
    final matchFilter = find.byKey(const ValueKey('match-filter'));
    await tester.enterText(matchFilter, 'rot');
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('match-row-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('match-row-2')), findsNothing);
    await tester.enterText(matchFilter, 'süd');
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('match-row-1')), findsNothing);
    expect(find.byKey(const ValueKey('match-row-2')), findsOneWidget);
    await tester.enterText(matchFilter, 'ada');
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('match-row-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('match-row-2')), findsNothing);
    await tester.tap(find.byTooltip('Filter löschen'));
    await _pumpUi(tester);
    expect(tester.widget<TextField>(matchFilter).controller?.text, '');
    expect(find.byKey(const ValueKey('match-row-2')), findsOneWidget);

    final firstRow = find.byKey(const ValueKey('match-row-1'));
    await tester.ensureVisible(firstRow);
    await tester.longPress(firstRow);
    await _pumpUi(tester);
    await tester.tap(find.byKey(const ValueKey('match-row-2')));
    await _pumpUi(tester);
    await tester.tap(
      find.byKey(const ValueKey('multi-match-statistics-button')),
    );
    await _pumpUi(tester);

    expect(
        find.byKey(const ValueKey('selected-match-summary-1')), findsOneWidget);
    expect(find.textContaining('Spielort: Halle Nord'), findsOneWidget);
    expect(find.textContaining('Stichwort: Heimspiel'), findsOneWidget);
    expect(find.textContaining('Eigenes Team: SV Nord'), findsOneWidget);
    expect(find.textContaining('Trainer: Coach Mara'), findsOneWidget);
    expect(find.textContaining('Spieler: Ada · 7'), findsOneWidget);
    expect(find.textContaining('Sätze: 1:0'), findsOneWidget);
  });

  testWidgets('Teams with players and coaches are persisted', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = await databaseFactoryMemory.openDatabase('teams.db');
    await tester.pumpWidget(MaterialApp(home: TeamsPage(database: database)));
    await _pumpUi(tester);
    expect(find.byKey(const ValueKey('import-single-team')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('new-team-button')));
    await _pumpUi(tester);
    await tester.enterText(
      find.byKey(const ValueKey('team-name-input')),
      'SV Beispiel',
    );
    await _pumpUi(tester);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await _pumpUi(tester);
    await tester.tap(find.text('Spieler'));
    await _pumpUi(tester);
    await tester.enterText(
      find.byKey(const ValueKey('team-player-name-input')),
      'Ada',
    );
    await tester.enterText(
      find.byKey(const ValueKey('team-player-number-input')),
      '7',
    );
    await tester.enterText(
      find.byKey(const ValueKey('team-player-profile-input')),
      'Schnelle Mittelblockerin.',
    );
    await tester.tap(find.byKey(const ValueKey('add-team-player-button')));
    await _pumpUi(tester);
    expect(find.textContaining('Trikot 7'), findsOneWidget);

    await tester.ensureVisible(find.byTooltip('Spieler bearbeiten'));
    await tester.tap(find.byTooltip('Spieler bearbeiten'));
    await _pumpUi(tester);
    await tester.ensureVisible(
      find.byKey(const ValueKey('team-player-number-input')),
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('team-player-number-input')),
          )
          .controller
          ?.text,
      '7',
    );
    await tester.enterText(
      find.byKey(const ValueKey('team-player-number-input')),
      '9',
    );
    await tester.tap(find.byKey(const ValueKey('add-team-player-button')));
    await _pumpUi(tester);
    expect(find.textContaining('Trikot 9'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await _pumpUi(tester);
    await tester.tap(find.text('Trainer'));
    await _pumpUi(tester);
    await tester.enterText(
      find.byKey(const ValueKey('team-coach-name-input')),
      'Mara',
    );
    await tester.enterText(
      find.byKey(const ValueKey('team-coach-position-input')),
      'Cheftrainerin',
    );
    await tester.enterText(
      find.byKey(const ValueKey('team-coach-profile-input')),
      'Trainiert die Mittelblocker.',
    );
    await tester.tap(find.byKey(const ValueKey('add-team-coach-button')));
    await _pumpUi(tester);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpUi(tester);
    await tester.pumpWidget(MaterialApp(home: TeamsPage(database: database)));
    await _pumpUi(tester);

    expect(find.text('SV Beispiel'), findsOneWidget);
    expect(find.text('1 Spieler • 1 Trainer'), findsOneWidget);
    expect(find.byTooltip('Team mit Daten teilen'), findsNothing);
    await tester.tap(find.text('SV Beispiel'));
    await _pumpUi(tester);
    expect(find.text('Team teilen'), findsOneWidget);
    await tester.tap(find.text('Spieler'));
    await _pumpUi(tester);
    expect(find.textContaining('Ada'), findsOneWidget);
    expect(find.textContaining('Trikot 9'), findsOneWidget);
    expect(find.textContaining('Schnelle Mittelblockerin.'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await _pumpUi(tester);
    await tester.tap(find.text('Trainer'));
    await _pumpUi(tester);
    expect(find.textContaining('Mara'), findsOneWidget);
    expect(find.textContaining('Trainiert die Mittelblocker.'), findsOneWidget);
    expect(find.textContaining('Cheftrainerin'), findsOneWidget);
  });

  test('player statistics maps linked games and trend events', () {
    const team = Team(
      id: 7,
      name: 'SV Beispiel',
      players: [
        TeamPlayer(
          id: 1,
          name: 'Ada',
          number: 7,
          birthDate: null,
          position: 'Zuspiel',
          profile: '',
          personId: 100,
        ),
      ],
      coaches: [],
    );
    const linkedTeam = Team(
      id: 8,
      name: 'SV Beispiel U18',
      players: [
        TeamPlayer(
          id: 2,
          name: 'Ada',
          number: 3,
          birthDate: null,
          position: 'Zuspiel',
          profile: '',
          personId: 100,
        ),
      ],
      coaches: [],
    );
    MatchGame match(int id, int teamId, int teamPlayerId, int scorerId) =>
        MatchGame(
          id: id,
          createdAt: DateTime(2026, 6, id),
          location: 'Halle',
          opponentTeam: 'Team $id',
          matchDateTime: DateTime(2026, 6, id, 18),
          matchTag: '',
          matchType: 'Liga',
          teamId: teamId,
          players: [
            MatchPlayer(
              id: scorerId,
              name: 'Ada',
              number: 7,
              teamPlayerId: teamPlayerId,
              sourceTeamId: teamId,
            ),
          ],
          events: [
            MatchEvent(
              id: 1,
              playerId: scorerId,
              playerName: 'Ada',
              playerNumber: 7,
              kind: 'point',
              category: 'Angriff',
              occurredAt: DateTime(2026, 6, id, 18, 1),
            ),
          ],
        );

    final matches = playerMatchRecordsForTeamPlayer(
      matches: [match(1, 7, 1, 22), match(2, 8, 2, 33), match(3, 9, 3, 44)],
      team: team,
      player: team.players.single,
      linkedTeams: [team, linkedTeam],
    );
    final combined = combineMatchesForStatistics(matches);
    final samples = matchPlayerTrendSamples(combined, matches, 1);

    expect(matches.map((entry) => entry.id), [1, 2]);
    expect(matches.every((entry) => entry.players.single.teamPlayerId == 1),
        isTrue);
    expect(samples.last.points, 2);
  });

  testWidgets('Training shows team attendance matrix sorted by display name', (
    WidgetTester tester,
  ) async {
    final database = await databaseFactoryMemory.openDatabase('training.db');
    final teamsRepository = TeamsRepository(database);
    await tester.runAsync(
      () => teamsRepository.save([
        const Team(
          id: 1,
          name: 'SV Beispiel',
          coaches: [
            TeamCoach(
              id: 1,
              name: 'Mara',
              profile: '',
              birthDate: null,
              position: 'Trainerin',
            ),
          ],
          players: [
            TeamPlayer(
              id: 1,
              name: 'Ada',
              number: 12,
              birthDate: null,
              position: '',
              profile: '',
            ),
            TeamPlayer(
              id: 2,
              name: 'Berta',
              number: 3,
              birthDate: null,
              position: '',
              profile: '',
            ),
          ],
        ),
      ]),
    );
    final savedTeams = await tester.runAsync(() => teamsRepository.load());
    expect(savedTeams?.single.name, 'SV Beispiel');

    await tester
        .pumpWidget(MaterialApp(home: TrainingPage(database: database)));
    await _pumpUi(tester);

    expect(find.text('Noch keine Trainings angelegt.'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('new-training-content-button')),
    );
    await _pumpUi(tester);

    expect(find.text('Trainingsinfo'), findsOneWidget);
    expect(find.text('Team auswählen'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
    await _pumpUi(tester);
    expect(find.text('SV Beispiel'), findsOneWidget);
    await tester.tap(find.text('SV Beispiel'));
    await _pumpUi(tester);
    await tester.tap(find.byTooltip('Zurück'));
    await _pumpUi(tester);
    await tester.tap(find.text('Training').last);
    await _pumpUi(tester);
    await tester.tap(find.text('Teilnahme'));
    await _pumpUi(tester);

    expect(find.text('Trainer'), findsOneWidget);
    expect(find.text('Spieler'), findsOneWidget);
    final bertaName = find.text('Berta  3', findRichText: true);
    final adaName = find.text('Ada  12', findRichText: true);
    expect(bertaName, findsOneWidget);
    expect(adaName, findsOneWidget);
    expect(find.byIcon(Icons.add_circle_outline), findsOneWidget);
    expect(find.byIcon(Icons.circle_outlined), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);

    final guestNameInput = find.byKey(const ValueKey('guest-name-input'));
    await tester.ensureVisible(guestNameInput);
    await tester.enterText(
      guestNameInput,
      'Gast Anna',
    );
    await tester.tap(find.byKey(const ValueKey('add-guest-button')));
    await _pumpUi(tester);
    expect(find.text('Gäste'), findsOneWidget);
    expect(
        find.textContaining('Gast Anna', findRichText: true), findsOneWidget);

    final guestParticipation = find.byKey(
      const ValueKey('attendance-guest:0-participating'),
    );
    await tester.tap(guestParticipation);
    await _pumpUi(tester);
    expect(tester.widget<Checkbox>(guestParticipation).value, isTrue);

    final adaPosition = tester.getTopLeft(adaName);
    final bertaPosition = tester.getTopLeft(bertaName);
    expect(adaPosition.dy, lessThan(bertaPosition.dy));

    final bertaParticipation = find.byKey(
      const ValueKey('attendance-player:2-participating'),
    );
    await tester.tap(bertaParticipation);
    await _pumpUi(tester);
    expect(tester.widget<Checkbox>(bertaParticipation).value, isTrue);

    await tester.tap(find.byTooltip('Zurück'));
    await _pumpUi(tester);
    await tester.tap(find.byTooltip('Zurück'));
    await _pumpUi(tester);
    await tester.tap(
      find.byKey(const ValueKey('new-training-content-button')),
    );
    await _pumpUi(tester);
    expect(find.text('Trainingsinfo'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 20)));

  testWidgets(
      'Training attendance deduplicates teams and marks newly added players',
      (tester) async {
    final database = await databaseFactoryMemory.openDatabase(
      'training-roster-sync.db',
    );
    final teamsRepository = TeamsRepository(database);
    final peopleRepository = PeopleRepository(database);
    final trainingRepository = TrainingRepository(database);
    await tester.runAsync(() async {
      await teamsRepository.save([
        const Team(
          id: 1,
          name: 'Team A',
          coaches: [
            TeamCoach(
              id: 1,
              name: 'Mara',
              profile: '',
              birthDate: null,
              position: 'Trainerin',
              personId: 21,
            ),
          ],
          players: [
            TeamPlayer(
              id: 1,
              name: 'Ada',
              number: 12,
              birthDate: null,
              position: '',
              profile: '',
              personId: 11,
              memberNumber: 101,
            ),
            TeamPlayer(
              id: 2,
              name: 'Berta',
              number: 3,
              birthDate: null,
              position: '',
              profile: '',
              personId: 12,
              memberNumber: 102,
            ),
          ],
        ),
        const Team(
          id: 2,
          name: 'Team B',
          coaches: [
            TeamCoach(
              id: 2,
              name: 'Mara in Team B',
              profile: '',
              birthDate: null,
              position: 'Trainerin',
              personId: 21,
            ),
          ],
          players: [
            TeamPlayer(
              id: 3,
              name: 'Ada in Team B',
              number: 12,
              birthDate: null,
              position: '',
              profile: '',
              personId: 11,
              memberNumber: 101,
            ),
            TeamPlayer(
              id: 4,
              name: 'Cora',
              number: 7,
              birthDate: null,
              position: '',
              profile: '',
              personId: 13,
              memberNumber: 103,
            ),
          ],
        ),
      ]);
      await peopleRepository.save([
        const LocalPerson(
          id: 11,
          memberNumber: 101,
          name: 'Ada',
          displayName: 'Zelda',
          isPlayer: true,
        ),
        const LocalPerson(
          id: 12,
          memberNumber: 102,
          name: 'Berta',
          displayName: 'Alpha',
          isPlayer: true,
        ),
        const LocalPerson(
          id: 13,
          memberNumber: 103,
          name: 'Cora',
          displayName: 'Gamma',
          isPlayer: true,
        ),
        const LocalPerson(
          id: 21,
          memberNumber: 201,
          name: 'Mara',
          displayName: 'Coach Mara',
          isCoach: true,
        ),
      ]);
      await trainingRepository.save([
        TrainingSession(
          id: 1,
          name: 'Existing Training',
          teamId: 1,
          teamIds: const [1, 2],
          date: DateTime(2026, 12, 1),
          location: '',
          duration: '',
          description: '',
          exercises: const [],
          attendance: const {
            'coach:2': TrainingAttendance.excused,
            'player:3': TrainingAttendance.participating,
          },
          comments: const {'player:3': 'existing note'},
          attendancePlayerRoster: const ['person:11', 'person:12'],
          attendanceRosterInitialized: true,
        ),
      ]);
    });

    await tester.pumpWidget(
      MaterialApp(home: TrainingPage(database: database)),
    );
    await _pumpUi(tester);
    await tester.tap(find.text('Existing Training'));
    await _pumpUi(tester);
    await tester.tap(find.text('Teilnahme'));
    await _pumpUi(tester);

    final coachName = find.textContaining('Coach Mara', findRichText: true);
    final adaName = find.textContaining('Zelda', findRichText: true);
    final bertaName = find.textContaining('Alpha', findRichText: true);
    final coraName = find.textContaining('Gamma', findRichText: true);
    expect(coachName, findsOneWidget);
    expect(adaName, findsOneWidget);
    expect(bertaName, findsOneWidget);
    expect(coraName, findsOneWidget);
    expect(
      tester.getTopLeft(bertaName).dy,
      lessThan(tester.getTopLeft(coraName).dy),
    );
    expect(
      tester.getTopLeft(coraName).dy,
      lessThan(tester.getTopLeft(adaName).dy),
    );
    expect(
      tester
          .widget<Checkbox>(
            find.byKey(
              const ValueKey('attendance-player:1-participating'),
            ),
          )
          .value,
      isTrue,
    );
    expect(
      tester
          .widget<Checkbox>(
            find.byKey(const ValueKey('attendance-coach:1-excused')),
          )
          .value,
      isTrue,
    );
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('attendance-comment-player:1')),
          )
          .initialValue,
      'existing note',
    );
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('attendance-comment-player:4')),
          )
          .initialValue,
      'neu angelegter Spieler',
    );
    await database.close();
  });
}
