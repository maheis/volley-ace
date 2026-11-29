import 'package:flutter_test/flutter_test.dart';
import 'package:volleyace/src/scoreboard/scoreboard_state.dart';
import 'package:volleyace/src/scoreboard/rotation_state.dart';

void main() {
  test('U14 and U15 four-player court positions use center-back position 1',
      () {
    for (final league in const ['U14', 'U15']) {
      final positions = rotationCourtPositions(league);
      expect(positions, hasLength(4));
      expect(positions[0].lateral, 0.5);
      expect(positions[0].depth, 0.76);
      expect(positions[1].lateral, 0.82);
      expect(positions[1].depth, 0.62);
      expect(positions[2].lateral, 0.5);
      expect(positions[2].depth, 0.22);
      expect(positions[3].lateral, 0.18);
      expect(positions[3].depth, 0.62);
    }
  });

  test('rotation swaps two players without changing the other team', () {
    const initial = ScoreboardRotationState(
      league: 'U13',
      left: RotationTeamState(positions: ['a', 'b', 'c']),
      right: RotationTeamState(positions: ['x', 'y', 'z']),
      servingSide: 0,
    );

    final updated = initial.swapPositions(
      side: 0,
      firstPosition: 0,
      secondPosition: 2,
    );

    expect(updated.left.positions, ['c', 'b', 'a']);
    expect(updated.right.positions, ['x', 'y', 'z']);
    expect(
      updated.swapPositions(side: 0, firstPosition: 0, secondPosition: 8),
      same(updated),
    );
  });

  for (final leftWon in [true, false]) {
    test(
        'completing a set resets points and timeouts and pauses stopwatch; '
        'leftWon=$leftWon', () {
      final wonAt = DateTime(2026, 10, 26, 12);
      final stopwatchAt = const Duration(minutes: 8, seconds: 12);
      final initial = ScoreboardState.fromJson({
        ...ScoreboardState.initial.toJson(),
        'leftPoints': 25,
        'rightPoints': 22,
        'leftSets': 1,
        'rightSets': 2,
        'leftTimeouts': 0,
        'rightTimeouts': 1,
        'stopwatchElapsedMillis': 2000,
        'stopwatchRunning': true,
        'stopwatchStartedAtMillis': wonAt.millisecondsSinceEpoch,
        'timeoutSide': 1,
        'timeoutStartedAtMillis': wonAt.millisecondsSinceEpoch,
      });

      final next = initial.completeSet(
        leftWon: leftWon,
        wonAt: wonAt,
        stopwatchAt: stopwatchAt,
      );

      expect(next.leftPoints, 0);
      expect(next.rightPoints, 0);
      expect(next.leftSets, leftWon ? 2 : 1);
      expect(next.rightSets, leftWon ? 2 : 3);
      expect(next.leftTimeouts, 2);
      expect(next.rightTimeouts, 2);
      expect(next.timeoutSide, isNull);
      expect(next.timeoutStartedAt, isNull);
      expect(next.stopwatchRunning, isFalse);
      expect(next.stopwatchElapsed, stopwatchAt);
      expect(next.stopwatchStartedAt, isNull);
      expect(next.completedSets, hasLength(1));
      expect(next.completedSets.single.leftPoints, 25);
      expect(next.completedSets.single.rightPoints, 22);
      expect(next.completedSets.single.winnerColor,
          leftWon ? initial.leftColor : initial.rightColor);
      expect(next.completedSets.single.stopwatchAt, stopwatchAt);
    });
  }
}
