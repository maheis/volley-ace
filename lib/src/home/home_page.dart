import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:sembast/sembast.dart';
import 'package:window_manager/window_manager.dart';

import '../analytics/match_stats_page.dart';
import '../backup/app_backup_service.dart';
import '../training/training_page.dart';

enum _TrainingDisplayState { upcoming, active, completed }

class _DisplayedTraining {
  const _DisplayedTraining(this.session, this.state);

  final TrainingSession session;
  final _TrainingDisplayState state;
}

enum _MatchDisplayState { active, upcoming, open }

class _DisplayedMatch {
  const _DisplayedMatch(this.match, this.state);

  final MatchGame match;
  final _MatchDisplayState state;
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.database,
    this.initialVaceContent,
    required this.onOpenSettings,
    required this.onOpenArcade,
    required this.onOpenScoreboard,
    required this.onOpenMatchStats,
    required this.onOpenTeams,
    this.onOpenCloud,
    this.onOpenPlayers,
    required this.onOpenTactics,
    required this.onOpenTraining,
    required this.onOpenTrainingSession,
    required this.onOpenMatchSession,
  });

  final Database database;
  final Uint8List? initialVaceContent;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenArcade;
  final VoidCallback onOpenScoreboard;
  final Future<void> Function() onOpenMatchStats;
  final VoidCallback onOpenTeams;
  final VoidCallback? onOpenCloud;
  final VoidCallback? onOpenPlayers;
  final VoidCallback onOpenTactics;
  final Future<void> Function() onOpenTraining;
  final Future<void> Function(TrainingSession session) onOpenTrainingSession;
  final Future<void> Function(MatchGame match) onOpenMatchSession;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WindowListener {
  static const MethodChannel _vaceChannel =
      MethodChannel('be.heister.volleyace/vace');
  late final TrainingRepository _trainingRepository =
      TrainingRepository(widget.database);
  late final MatchStatsRepository _matchRepository =
      MatchStatsRepository(widget.database);
  final List<_DisplayedTraining> _displayedTrainings = <_DisplayedTraining>[];
  final List<_DisplayedMatch> _displayedMatches = <_DisplayedMatch>[];
  Timer? _trainingRefreshTimer;
  bool _isFullscreen = false;

  bool get _supportsLinuxFullscreen =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  @override
  void initState() {
    super.initState();
    if (_supportsLinuxFullscreen) {
      windowManager.addListener(this);
      unawaited(_syncFullscreenState());
    }
    _vaceChannel.setMethodCallHandler(_handleVaceMethodCall);
    _loadFeaturedContent();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.initialVaceContent != null) {
        unawaited(_importVaceContent(widget.initialVaceContent!));
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        unawaited(_takeInitialVaceFile());
      }
    });
    _trainingRefreshTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _loadFeaturedContent(),
    );
  }

  @override
  void dispose() {
    _trainingRefreshTimer?.cancel();
    if (_supportsLinuxFullscreen) windowManager.removeListener(this);
    _vaceChannel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _syncFullscreenState() async {
    try {
      final isFullscreen = await windowManager.isFullScreen();
      if (mounted && isFullscreen != _isFullscreen) {
        setState(() => _isFullscreen = isFullscreen);
      }
    } on MissingPluginException {
      return;
    }
  }

  Future<void> _toggleFullscreen() async {
    final nextState = !_isFullscreen;
    try {
      await windowManager.setFullScreen(nextState);
      if (mounted) setState(() => _isFullscreen = nextState);
    } on MissingPluginException {
      return;
    }
  }

  Future<void> _importFullBackup() async {
    final imported =
        await AppBackupService.importFullBackup(context, widget.database);
    if (imported && mounted) await _loadFeaturedContent();
  }

  @override
  void onWindowEnterFullScreen() {
    if (mounted && !_isFullscreen) setState(() => _isFullscreen = true);
  }

  @override
  void onWindowLeaveFullScreen() {
    if (mounted && _isFullscreen) setState(() => _isFullscreen = false);
  }

  Future<void> _takeInitialVaceFile() async {
    try {
      final payload = await _vaceChannel.invokeMapMethod<Object?, Object?>(
        'takeInitialVaceFile',
      );
      if (payload != null) await _importVacePayload(payload);
    } on MissingPluginException {
      return;
    } catch (error) {
      _showVaceImportError(error);
    }
  }

  Future<void> _handleVaceMethodCall(MethodCall call) async {
    if (call.method != 'openVaceFile' || call.arguments is! Map) return;
    await _importVacePayload(
      Map<Object?, Object?>.from(call.arguments as Map),
    );
  }

  Future<void> _importVacePayload(Map<Object?, Object?> payload) async {
    final content = payload['content'];
    if (content is! Uint8List) {
      _showVaceImportError('Die geöffnete Datei konnte nicht gelesen werden.');
      return;
    }
    await _importVaceContent(content);
  }

  Future<void> _importVaceContent(Uint8List content) async {
    try {
      await AppBackupService.importVaceBytes(
        context,
        widget.database,
        content,
      );
    } catch (error) {
      _showVaceImportError(error);
    }
  }

  void _showVaceImportError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Import der .vace-Datei fehlgeschlagen: $error')),
    );
  }

  Future<void> _loadFeaturedContent() async {
    final results = await Future.wait<Object?>([
      _trainingRepository.load(),
      _matchRepository.load(),
    ]);
    final sessions = results[0] as List<TrainingSession>;
    final matchState = results[1] as MatchStatsState;
    final now = DateTime.now();
    final displayedTrainings = <_DisplayedTraining>[];
    for (final session in sessions) {
      final duration = _durationInMinutes(session.duration);
      if (session.date.isAfter(now)) {
        displayedTrainings.add(
          _DisplayedTraining(session, _TrainingDisplayState.upcoming),
        );
        continue;
      }
      if (duration == null) continue;
      final endsAt = session.date.add(Duration(minutes: duration));
      final displayUntil = endsAt.add(const Duration(minutes: 30));
      if (now.isBefore(endsAt)) {
        displayedTrainings.add(
          _DisplayedTraining(session, _TrainingDisplayState.active),
        );
      } else if (now.isBefore(displayUntil)) {
        displayedTrainings.add(
          _DisplayedTraining(session, _TrainingDisplayState.completed),
        );
      }
    }
    final active = displayedTrainings
        .where((training) => training.state == _TrainingDisplayState.active)
        .toList()
      ..sort(
          (first, second) => first.session.date.compareTo(second.session.date));
    final completed = displayedTrainings
        .where((training) => training.state == _TrainingDisplayState.completed)
        .toList()
      ..sort(
          (first, second) => second.session.date.compareTo(first.session.date));
    final upcoming = displayedTrainings
        .where((training) => training.state == _TrainingDisplayState.upcoming)
        .toList()
      ..sort(
          (first, second) => first.session.date.compareTo(second.session.date));
    final selected = active.isNotEmpty
        ? active
        : completed.isNotEmpty
            ? completed
            : upcoming.isEmpty
                ? <_DisplayedTraining>[]
                : <_DisplayedTraining>[upcoming.first];
    final displayedMatches = matchState.matches
        .where((match) => !matchIsEnded(match))
        .map((match) => _DisplayedMatch(
              match,
              match.stopwatchRunning
                  ? _MatchDisplayState.active
                  : match.matchDateTime.isAfter(now)
                      ? _MatchDisplayState.upcoming
                      : _MatchDisplayState.open,
            ))
        .toList()
      ..sort((first, second) {
        final stateComparison = first.state.index.compareTo(second.state.index);
        return stateComparison != 0
            ? stateComparison
            : second.match.matchDateTime.compareTo(first.match.matchDateTime);
      });
    if (!mounted) return;
    setState(() {
      _displayedTrainings
        ..clear()
        ..addAll(selected);
      _displayedMatches
        ..clear()
        ..addAll(displayedMatches);
    });
  }

  int? _durationInMinutes(String value) {
    final match = RegExp(
      r'^(\d+)\s*(?:min|m|minutes?|minuten?)?$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  @override
  Widget build(BuildContext context) {
    final highlightColor = Theme.of(context).iconTheme.color;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 95,
        leadingWidth: MediaQuery.sizeOf(context).width < 600 ? 56 : 100,
        leading: Padding(
          padding: MediaQuery.sizeOf(context).width < 600
              ? const EdgeInsets.all(8)
              : const EdgeInsets.only(left: 16, top: 16, right: 4, bottom: 4),
          child: SvgPicture.asset(
            'assets/icons/white_transparent_icon.svg',
            width: 75,
            height: 75,
            colorFilter: ColorFilter.mode(
              Theme.of(context).colorScheme.primary,
              BlendMode.srcIn,
            ),
          ),
        ),
        title: const Text('VolleyAce'),
        actions: [
          if (widget.onOpenCloud != null)
            IconButton(
              key: const ValueKey('main-header-cloud'),
              tooltip: 'Cloud',
              onPressed: widget.onOpenCloud,
              icon: const Icon(Icons.cloud_outlined),
            ),
          IconButton(
            key: const ValueKey('export-full-backup'),
            tooltip: 'Komplettbackup exportieren',
            onPressed: () => AppBackupService.shareFullBackup(
              context,
              widget.database,
            ),
            icon: const Icon(Icons.share_outlined),
          ),
          IconButton(
            key: const ValueKey('import-full-backup'),
            tooltip: 'Komplettbackup importieren',
            onPressed: _importFullBackup,
            icon: const Icon(Icons.upload_outlined),
          ),
          if (_supportsLinuxFullscreen)
            IconButton(
              key: const ValueKey('toggle-linux-fullscreen'),
              tooltip: _isFullscreen ? 'Vollbild verlassen' : 'Vollbild',
              onPressed: _toggleFullscreen,
              icon: Icon(
                _isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
              ),
            ),
          IconButton(
            tooltip: 'Einstellungen',
            onPressed: widget.onOpenSettings,
            icon: const Icon(Icons.settings),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_displayedTrainings.isNotEmpty) ...[
            for (final displayedTraining in _displayedTrainings)
              Card(
                child: ListTile(
                  leading:
                      Icon(Icons.event_note_outlined, color: highlightColor),
                  title: Text(_trainingTitle(displayedTraining.state)),
                  subtitle: Text(
                    '${displayedTraining.session.name}\n${_formatSession(displayedTraining.session)}',
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await widget.onOpenTrainingSession(
                      displayedTraining.session,
                    );
                    await _loadFeaturedContent();
                  },
                ),
              ),
            const Divider(height: 28),
          ],
          if (_displayedMatches.isNotEmpty) ...[
            for (final displayedMatch in _displayedMatches)
              Card(
                child: ListTile(
                  leading:
                      Icon(Icons.analytics_outlined, color: highlightColor),
                  title: Text(_matchTitle(displayedMatch.state)),
                  subtitle: Text(
                    '${displayedMatch.match.opponentTeam.isEmpty ? 'Punktewertung' : 'vs. ${displayedMatch.match.opponentTeam}'}\n${_formatMatch(displayedMatch.match)}',
                  ),
                  isThreeLine: true,
                  onTap: () async {
                    await widget.onOpenMatchSession(displayedMatch.match);
                    await _loadFeaturedContent();
                  },
                  trailing: const Icon(Icons.chevron_right),
                ),
              ),
            const Divider(height: 28),
          ],
          Card(
            child: ListTile(
              leading: Icon(Icons.scoreboard, color: highlightColor),
              title: const Text('Punktetafel'),
              subtitle: const Text('Volleyball-Spielstand erfassen.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: widget.onOpenScoreboard,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Icon(Icons.sports_volleyball, color: highlightColor),
              title: const Text('Taktiktafel'),
              subtitle: const Text('Aufstellungen und Laufwege zeichnen.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: widget.onOpenTactics,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              key: const ValueKey('main-menu-players'),
              leading: Icon(Icons.people_outline, color: highlightColor),
              title: const Text('Spieler / Trainer'),
              subtitle: const Text('Personen und Teamzugehörigkeit verwalten.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: widget.onOpenPlayers,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Icon(Icons.groups_outlined, color: highlightColor),
              title: const Text('Teams'),
              subtitle: const Text('Teams, Spieler und Trainer verwalten.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: widget.onOpenTeams,
            ),
          ),
          if (widget.onOpenCloud != null) ...[
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                key: const ValueKey('main-menu-cloud'),
                leading: Icon(Icons.cloud_outlined, color: highlightColor),
                title: const Text('Cloud'),
                trailing: const Icon(Icons.chevron_right),
                onTap: widget.onOpenCloud,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Icon(Icons.fact_check_outlined, color: highlightColor),
              title: const Text('Training'),
              subtitle: const Text('Training verwalten.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await widget.onOpenTraining();
                await _loadFeaturedContent();
              },
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Icon(Icons.analytics_outlined, color: highlightColor),
              title: const Text('Punktewertung'),
              subtitle: const Text('Spieler anlegen und Statistiken erfassen.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await widget.onOpenMatchStats();
                await _loadFeaturedContent();
              },
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              enabled: false,
              leading: const Icon(Icons.sports_esports),
              title: const Text('Volley-Arcade'),
              subtitle: const Text('Work in progress...'),
            ),
          ),
        ],
      ),
    );
  }

  String _formatSession(TrainingSession session) {
    final date = session.date;
    final dateText =
        '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
    final timeText =
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')} Uhr';
    return '$dateText, $timeText';
  }

  String _trainingTitle(_TrainingDisplayState state) => switch (state) {
        _TrainingDisplayState.upcoming => 'Nächstes Training',
        _TrainingDisplayState.active => 'Laufendes Training',
        _TrainingDisplayState.completed => 'Abgeschlossenes Training',
      };

  String _matchTitle(_MatchDisplayState state) => switch (state) {
        _MatchDisplayState.upcoming => 'Nächste Punktewertung',
        _MatchDisplayState.active => 'Laufende Punktewertung',
        _MatchDisplayState.open => 'Offene Punktewertung',
      };

  String _formatMatch(MatchGame match) {
    final date = match.matchDateTime;
    final dateText =
        '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
    final timeText =
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')} Uhr';
    return '$dateText, $timeText';
  }
}
