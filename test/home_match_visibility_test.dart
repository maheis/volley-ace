import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:volleyace/src/analytics/match_stats_page.dart';
import 'package:volleyace/src/home/home_page.dart';
import 'package:volleyace/src/teams/teams_page.dart';

void main() {
  testWidgets('home shows every match until explicitly ended', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final windowCalls = <MethodCall>[];
    const windowChannel = MethodChannel('window_manager');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, (call) async {
      windowCalls.add(call);
      if (call.method == 'isFullScreen') return false;
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, null));
    final database = await databaseFactoryMemory.openDatabase('home-matches');
    addTearDown(database.close);
    final now = DateTime.now();
    MatchGame match(
      int id,
      String opponent, {
      DateTime? date,
      bool running = false,
      bool ended = false,
    }) =>
        MatchGame(
          id: id,
          createdAt: date ?? now,
          location: 'Halle',
          opponentTeam: opponent,
          matchDateTime: date ?? now,
          matchTag: '',
          matchType: 'Liga',
          players: const [],
          events: [
            if (ended)
              MatchEvent(
                id: 1,
                playerId: null,
                playerName: 'Spiel beendet',
                playerNumber: 0,
                kind: 'match_end',
                category: 'Manuell',
                occurredAt: date ?? now,
              ),
          ],
          stopwatchRunning: running,
        );

    final pastOpen = match(
      1,
      'Vergangen und offen',
      date: now.subtract(const Duration(days: 3)),
    );
    final upcoming = match(
      2,
      'Zukünftig',
      date: now.add(const Duration(days: 2)),
    );
    final active = match(3, 'Läuft', running: true);
    final finished = match(4, 'Beendet', ended: true);
    await tester.runAsync(() async {
      await MatchStatsRepository(database).save(MatchStatsState(
        matches: [pastOpen, upcoming, active, finished],
      ));
      await StoreRef<String, Map<String, dynamic>>('home')
          .record('state')
          .put(database, {
        'hiddenMatchIds': [pastOpen.id],
      });
    });

    await tester.pumpWidget(MaterialApp(
      home: HomePage(
        database: database,
        onOpenSettings: () {},
        onOpenArcade: () {},
        onOpenScoreboard: () {},
        onOpenMatchStats: () async {},
        onOpenTeams: () {},
        onOpenTactics: () {},
        onOpenTraining: () async {},
        onOpenTrainingSession: (_) async {},
        onOpenMatchSession: (_) async {},
      ),
    ));
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byTooltip('Vollbild'), findsOneWidget);
    expect(find.byTooltip('Komplettbackup exportieren'), findsOneWidget);
    expect(find.byTooltip('Komplettbackup importieren'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('toggle-linux-fullscreen')));
    await tester.pumpAndSettle();
    expect(
      windowCalls.any((call) =>
          call.method == 'setFullScreen' &&
          (call.arguments as Map)['isFullScreen'] == true),
      isTrue,
    );
    expect(find.byTooltip('Vollbild verlassen'), findsOneWidget);

    expect(find.text('Offene Punktewertung'), findsOneWidget);
    expect(find.text('Nächste Punktewertung'), findsOneWidget);
    expect(find.text('Laufende Punktewertung'), findsOneWidget);
    expect(find.textContaining('Vergangen und offen'), findsOneWidget);
    expect(find.textContaining('Zukünftig'), findsOneWidget);
    expect(find.textContaining('Läuft'), findsOneWidget);
    expect(find.textContaining('Beendet'), findsNothing);
    expect(find.byTooltip('Von Startseite entfernen'), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('teams page offers only single-team import', (tester) async {
    final database =
        await databaseFactoryMemory.openDatabase('teams-single-import');
    addTearDown(database.close);

    await tester.pumpWidget(MaterialApp(
      home: TeamsPage(database: database),
    ));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Einzelnes Team importieren'), findsOneWidget);
    expect(find.byTooltip('Komplettbackup exportieren'), findsNothing);
    expect(find.byTooltip('Komplettbackup importieren'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
