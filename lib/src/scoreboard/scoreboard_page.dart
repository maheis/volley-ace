import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:sembast/sembast.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../backup/app_backup_service.dart';
import 'scoreboard_repository.dart';
import 'rotation_setup_page.dart';
import 'rotation_state.dart';
import 'scoreboard_state.dart';
import '../theme/app_palette.dart';

enum VoicePointSide { red, blue }

VoicePointSide? parseVoicePointCommand(String text, {double confidence = 1}) {
  if (!confidence.isFinite ||
      (confidence != -1 && confidence != 0 && confidence < 0.65)) {
    return null;
  }
  var normalized = text
      .toLowerCase()
      .trim()
      .replaceAll(RegExp(r'[.!?,]+$'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
  if (RegExp(r'^\.+\s*(rot|blau)$').hasMatch(normalized)) {
    normalized = normalized.replaceFirst(RegExp(r'^\.+\s*'), 'punkt ');
  }
  if (normalized == 'punkt rot') return VoicePointSide.red;
  if (normalized == 'punkt blau') return VoicePointSide.blue;
  return null;
}

class _VoiceDispatcher {
  static final SpeechToText speech = SpeechToText();
  static void Function(String)? onStatus;
  static void Function(SpeechRecognitionError)? onError;
  static bool? initializedWithBluetoothHeadset;

  static Future<bool> initialize({required bool useBluetoothHeadset}) async {
    final available = await speech.initialize(
        onStatus: (status) => onStatus?.call(status),
        onError: (error) => onError?.call(error),
        options: useBluetoothHeadset
            ? null
            : <SpeechConfigOption>[SpeechToText.androidNoBluetooth],
      );
    if (available) initializedWithBluetoothHeadset = useBluetoothHeadset;
    return available;
  }
}

class ScoreboardPage extends StatefulWidget {
  const ScoreboardPage({super.key, required this.database});

  final Database database;

  @override
  State<ScoreboardPage> createState() => _ScoreboardPageState();
}

class _ScoreSnapshot {
  const _ScoreSnapshot({
    required this.leftPoints,
    required this.rightPoints,
    required this.leftSets,
    required this.rightSets,
    required this.leftTimeouts,
    required this.rightTimeouts,
    required this.leftColor,
    required this.rightColor,
    required this.completedSets,
    required this.stopwatchElapsed,
    required this.stopwatchRunning,
    required this.stopwatchStartedAt,
    required this.timeoutSide,
    required this.timeoutStartedAt,
    required this.rotationState,
  });

  final int leftPoints;
  final int rightPoints;
  final int leftSets;
  final int rightSets;
  final int leftTimeouts;
  final int rightTimeouts;
  final Color leftColor;
  final Color rightColor;
  final List<SetResult> completedSets;
  final Duration stopwatchElapsed;
  final bool stopwatchRunning;
  final DateTime? stopwatchStartedAt;
  final int? timeoutSide;
  final DateTime? timeoutStartedAt;
  final ScoreboardRotationState? rotationState;
}

class _ScoreboardPageState extends State<ScoreboardPage>
    with WidgetsBindingObserver {
  static const Color _blue = AppPalette.blue;
  static const Color _red = AppPalette.red;
  static final StoreRef<String, Map<String, dynamic>> _voiceSettingsStore =
      StoreRef<String, Map<String, dynamic>>('settings');

  int _leftPoints = 0;
  int _rightPoints = 0;
  int _leftSets = 0;
  int _rightSets = 0;
  int _leftTimeouts = 2;
  int _rightTimeouts = 2;
  Color _leftColor = _blue;
  Color _rightColor = _red;
  final List<_ScoreSnapshot> _history = <_ScoreSnapshot>[];
  DateTime _now = DateTime.now();
  Timer? _clockTimer;
  bool _stopwatchRunning = false;
  Duration _stopwatchElapsed = Duration.zero;
  DateTime? _stopwatchStartedAt;
  int? _timeoutSide;
  DateTime? _timeoutStartedAt;
  List<SetResult> _completedSets = <SetResult>[];
  List<ScoreboardHistoryEntry> _historyEntries = <ScoreboardHistoryEntry>[];
  ScoreboardRotationState? _rotationState;
  late final ScoreboardRepository _repository = ScoreboardRepository(
    widget.database,
  );
  bool _isLoaded = false;
  bool _voiceEnabled = false;
  bool _voiceListening = false;
  bool _voiceStarting = false;
  bool _voiceBluetoothHeadset = true;
  bool _voiceInputLoaded = false;
  int _voiceGeneration = 0;
  Timer? _voiceRestartTimer;
  Timer? _voiceVisibilityTimer;
  bool _voiceResultHandled = false;
  bool _voiceFinalReceived = false;
  bool _voiceSessionHadError = false;
  bool _voiceRetryPending = false;
  int _voiceClientErrors = 0;

  Duration get _stopwatchDuration {
    if (_stopwatchRunning && _stopwatchStartedAt != null) {
      return _stopwatchElapsed + _now.difference(_stopwatchStartedAt!);
    }
    return _stopwatchElapsed;
  }

  String get _stopwatchText {
    final total = _stopwatchDuration;
    final mm = total.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = total.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  bool get _timeoutRunning => _timeoutSide != null && _timeoutStartedAt != null;

  Duration get _timeoutDuration {
    if (_timeoutRunning && _timeoutStartedAt != null) {
      final remaining =
          const Duration(seconds: 30) - _now.difference(_timeoutStartedAt!);
      return remaining.isNegative ? Duration.zero : remaining;
    }
    return Duration.zero;
  }

  String get _timeoutText {
    final total = _timeoutDuration;
    final mm = total.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = total.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  void _syncTimeoutState() {
    if (!_timeoutRunning || _timeoutStartedAt == null) return;
    if (_now.difference(_timeoutStartedAt!) >= const Duration(seconds: 30)) {
      _timeoutSide = null;
      _timeoutStartedAt = null;
    }
  }

  void _toggleStopwatch() {
    setState(() {
      if (_stopwatchRunning) {
        _stopwatchElapsed += _now.difference(_stopwatchStartedAt!);
        _stopwatchRunning = false;
        _stopwatchStartedAt = null;
      } else {
        _stopwatchStartedAt = DateTime.now();
        _stopwatchRunning = true;
      }
    });
    _persist();
  }

  Future<void> _resetStopwatch() async {
    final shouldReset = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Stoppuhr zurücksetzen?'),
        content: const Text('Die Stoppuhr wird auf 00:00 zurückgesetzt.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Zurücksetzen'),
          ),
        ],
      ),
    );

    if (shouldReset != true || !mounted) return;

    setState(() {
      _stopwatchRunning = false;
      _stopwatchElapsed = Duration.zero;
      _stopwatchStartedAt = null;
    });
    _persist();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _now = DateTime.now();
        _syncTimeoutState();
      });
    });
    unawaited(_loadPersistedState());
    unawaited(_loadVoiceInputPreference());
  }

  Future<void> _loadVoiceInputPreference() async {
    final settings =
        await _voiceSettingsStore.record('scoreboardVoice').get(widget.database);
    if (!mounted) return;
    setState(() {
      _voiceBluetoothHeadset = settings?['useBluetoothHeadset'] != false;
      _voiceInputLoaded = true;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) &&
        _voiceEnabled) {
      unawaited(_disableVoice());
    }
  }

  Future<void> _toggleVoice() async {
    if (_voiceEnabled) {
      await _disableVoice();
      return;
    }
    final initializedInput = _VoiceDispatcher.initializedWithBluetoothHeadset;
    if (initializedInput != null &&
        initializedInput != _voiceBluetoothHeadset) {
      _showVoiceInputRestartMessage();
      return;
    }
    final generation = ++_voiceGeneration;
    _voiceClientErrors = 0;
    setState(() {
      _voiceEnabled = true;
      _voiceStarting = true;
    });
    _VoiceDispatcher.onStatus = _onVoiceStatus;
    _VoiceDispatcher.onError = _onVoiceError;
    _voiceVisibilityTimer =
        Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent != true) {
        unawaited(_disableVoice());
      }
    });
    try {
      final localAvailable =
          await const MethodChannel('be.heister.volleyace/voice')
                  .invokeMethod<bool>('isOnDeviceRecognitionAvailable') ??
              false;
      if (!mounted || generation != _voiceGeneration) return;
      if (!localAvailable) {
        await _voiceFailure(
            'Offline-Spracherkennung ist auf diesem Gerät nicht verfügbar.');
        return;
      }
      if (_voiceBluetoothHeadset) {
        final bluetoothPermission =
            await const MethodChannel('be.heister.volleyace/voice')
                    .invokeMethod<bool>('requestBluetoothConnectPermission') ??
                false;
        if (!mounted || generation != _voiceGeneration) return;
        if (!bluetoothPermission) {
          await _voiceFailure(
              'Bluetooth-Berechtigung fehlt. Erlaube sie in Android oder wähle das Tablet-Mikrofon.');
          return;
        }
      }
      final available = await _VoiceDispatcher.initialize(
        useBluetoothHeadset: _voiceBluetoothHeadset,
      );
      if (!mounted || generation != _voiceGeneration) return;
      if (!available) {
        await _voiceFailure(
            'Sprachsteuerung nicht verfügbar. Mikrofonberechtigung und Offline-Spracherkennung prüfen.');
        return;
      }
      await _startVoiceListening(generation);
    } catch (_) {
      if (mounted && generation == _voiceGeneration) {
        await _voiceFailure(
            'Offline-Spracherkennung konnte nicht gestartet werden.');
      }
    }
  }

  Future<void> _disableVoice() async {
    ++_voiceGeneration;
    _voiceRestartTimer?.cancel();
    _voiceRetryPending = false;
    _voiceVisibilityTimer?.cancel();
    _VoiceDispatcher.onStatus = null;
    _VoiceDispatcher.onError = null;
    if (mounted) {
      setState(() {
        _voiceEnabled = false;
        _voiceListening = false;
        _voiceStarting = false;
      });
    }
    await _VoiceDispatcher.speech.cancel();
  }

  Future<void> _voiceFailure(String message) async {
    await _disableVoice();
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _onVoiceStatus(String status) {
    if (!mounted || !_voiceEnabled) return;
    setState(() {
      _voiceListening = status == SpeechToText.listeningStatus;
      _voiceStarting = false;
    });
    if (status == SpeechToText.doneStatus && !_voiceRetryPending) {
      _scheduleVoiceRestart();
    }
  }

  void _onVoiceError(SpeechRecognitionError error) {
    if (!mounted || !_voiceEnabled) return;
    _voiceSessionHadError = true;
    if (error.errorMsg == 'error_no_match') {
      _voiceClientErrors = 0;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          duration: Duration(seconds: 2),
          content: Text('Sprachbefehl nicht erkannt'),
        ));
      return;
    }
    if (error.errorMsg == 'error_speech_timeout') {
      _voiceClientErrors = 0;
      return;
    }
    if (error.errorMsg == 'error_client' && _voiceClientErrors < 2) {
      _voiceClientErrors++;
      _voiceRetryPending = true;
      _voiceRestartTimer?.cancel();
      final generation = _voiceGeneration;
      _voiceRestartTimer = Timer(Duration(seconds: _voiceClientErrors * 2), () {
        _voiceRetryPending = false;
        if (mounted && _voiceEnabled && generation == _voiceGeneration) {
          unawaited(_startVoiceListening(generation));
        }
      });
      return;
    }
    final message = error.errorMsg == 'error_client'
        ? 'Spracherkennung wurde von Android beendet. Bitte erneut einschalten.'
        : 'Sprachsteuerung beendet: ${error.errorMsg}';
    unawaited(_voiceFailure(message));
  }

  void _scheduleVoiceRestart() {
    _voiceRestartTimer?.cancel();
    final generation = _voiceGeneration;
    final delay = _voiceFinalReceived || _voiceSessionHadError
        ? const Duration(milliseconds: 500)
        : const Duration(seconds: 2);
    _voiceRestartTimer = Timer(delay, () {
      if (mounted && _voiceEnabled && generation == _voiceGeneration) {
        unawaited(_startVoiceListening(generation));
      }
    });
  }

  Future<void> _startVoiceListening(int generation) async {
    if (!mounted ||
        !_voiceEnabled ||
        generation != _voiceGeneration ||
        _VoiceDispatcher.speech.isListening) {
      return;
    }
    _voiceResultHandled = false;
    _voiceFinalReceived = false;
    _voiceSessionHadError = false;
    try {
      await _VoiceDispatcher.speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: 'de_DE',
          partialResults: false,
          onDevice: true,
          listenMode: ListenMode.confirmation,
          cancelOnError: false,
        ),
        onResult: (result) => _onVoiceResult(result, generation),
      );
    } catch (_) {
      if (mounted && generation == _voiceGeneration) {
        await _voiceFailure('Offline-Spracherkennung nicht verfügbar.');
      }
    }
  }

  void _onVoiceResult(SpeechRecognitionResult result, int generation) {
    if (!mounted ||
        !_voiceEnabled ||
        generation != _voiceGeneration ||
        ModalRoute.of(context)?.isCurrent != true ||
        !result.finalResult ||
        _voiceResultHandled) {
      return;
    }
    _voiceFinalReceived = true;
    _voiceClientErrors = 0;
    final side = parseVoicePointCommand(result.recognizedWords,
        confidence: result.confidence);
    final ambiguous = side != null &&
        result.confidence > 0 &&
        result.alternates.skip(1).any((alternative) {
          final other = parseVoicePointCommand(alternative.recognizedWords,
              confidence: alternative.confidence);
          return other != null &&
              other != side &&
              alternative.confidence > 0 &&
              alternative.confidence >= result.confidence - 0.05;
        });
    if (side == null || ambiguous) {
      final words = result.recognizedWords.trim();
      if (words.isNotEmpty) {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(SnackBar(
            duration: const Duration(seconds: 3),
            content: Text('Nicht gebucht: $words',
                maxLines: 2, overflow: TextOverflow.ellipsis),
          ));
      }
      return;
    }
    final color = side == VoicePointSide.red ? _red : _blue;
    if (_leftColor != color && _rightColor != color) return;
    _voiceResultHandled = true;
    _addPoint(left: _leftColor == color);
    unawaited(HapticFeedback.heavyImpact());
    unawaited(SystemSound.play(SystemSoundType.alert));
    final label = side == VoicePointSide.red ? 'Punkt Rot' : 'Punkt Blau';
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(
        backgroundColor: color,
        duration: const Duration(seconds: 2),
        content: Text('$label gebucht',
            style: const TextStyle(
                color: Colors.black,
                fontSize: 24,
                fontWeight: FontWeight.bold)),
      ));
  }

  Widget _voiceButton() => IconButton(
        key: const ValueKey('toggle-voice-control'),
        tooltip: _voiceEnabled ? 'Sprachsteuerung aus' : 'Sprachsteuerung ein',
        onPressed: _voiceInputLoaded ? _toggleVoice : null,
        icon: Icon(_voiceEnabled ? Icons.mic : Icons.mic_off,
            color: _voiceListening ? Colors.green : null),
        isSelected: _voiceEnabled || _voiceStarting,
      );

  Widget _voiceInputButton() => PopupMenuButton<bool>(
        key: const ValueKey('voice-input-selection'),
        tooltip: 'Mikrofon auswählen',
        enabled: _voiceInputLoaded,
        initialValue: _voiceBluetoothHeadset,
        onSelected: _setVoiceBluetoothHeadset,
        icon: Icon(_voiceBluetoothHeadset ? Icons.bluetooth_audio : Icons.mic),
        itemBuilder: (context) => const [
          PopupMenuItem<bool>(
            value: false,
            child: Text('Tablet-Mikrofon'),
          ),
          PopupMenuItem<bool>(
            value: true,
            child: Text('Bluetooth-Headset automatisch'),
          ),
        ],
      );

  Future<void> _setVoiceBluetoothHeadset(bool useBluetoothHeadset) async {
    await _voiceSettingsStore.record('scoreboardVoice').put(
      widget.database,
      <String, dynamic>{'useBluetoothHeadset': useBluetoothHeadset},
    );
    if (!mounted) return;
    setState(() => _voiceBluetoothHeadset = useBluetoothHeadset);
    final initializedInput = _VoiceDispatcher.initializedWithBluetoothHeadset;
    if (initializedInput != null &&
        initializedInput != useBluetoothHeadset) {
      _showVoiceInputRestartMessage();
    }
  }

  void _showVoiceInputRestartMessage() {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text(
            'Die Mikrofonwahl wird nach einem Neustart der App übernommen.'),
      ));
  }

  Future<void> _loadPersistedState() async {
    final state = await _repository.load();
    if (!mounted) return;
    setState(() {
      _leftPoints = state.leftPoints;
      _rightPoints = state.rightPoints;
      _leftSets = state.leftSets;
      _rightSets = state.rightSets;
      _leftTimeouts = state.leftTimeouts;
      _rightTimeouts = state.rightTimeouts;
      _leftColor = state.leftColor;
      _rightColor = state.rightColor;
      _stopwatchElapsed = state.stopwatchElapsed;
      _stopwatchRunning = state.stopwatchRunning;
      _stopwatchStartedAt = state.stopwatchStartedAt;
      _timeoutSide = state.timeoutSide;
      _timeoutStartedAt = state.timeoutStartedAt;
      _completedSets = state.completedSets;
      _historyEntries = state.historyEntries;
      _rotationState = state.rotationState;
      _isLoaded = true;
    });
  }

  void _recordHistory(String action, {Color? color}) {
    setState(() {
      _historyEntries = List<ScoreboardHistoryEntry>.from(_historyEntries)
        ..add(
          ScoreboardHistoryEntry(
            action: action,
            occurredAt: _now,
            stopwatchAt: _stopwatchDuration,
            color: color,
          ),
        );
    });
  }

  void _persist() {
    unawaited(
      _repository.save(
        ScoreboardState(
          leftPoints: _leftPoints,
          rightPoints: _rightPoints,
          leftSets: _leftSets,
          rightSets: _rightSets,
          leftTimeouts: _leftTimeouts,
          rightTimeouts: _rightTimeouts,
          leftColor: _leftColor,
          rightColor: _rightColor,
          stopwatchElapsed: _stopwatchElapsed,
          stopwatchRunning: _stopwatchRunning,
          stopwatchStartedAt: _stopwatchStartedAt,
          timeoutSide: _timeoutSide,
          timeoutStartedAt: _timeoutStartedAt,
          completedSets: _completedSets,
          historyEntries: _historyEntries,
          rotationState: _rotationState,
        ),
      ),
    );
  }

  ScoreboardState _currentState() {
    return ScoreboardState(
      leftPoints: _leftPoints,
      rightPoints: _rightPoints,
      leftSets: _leftSets,
      rightSets: _rightSets,
      leftTimeouts: _leftTimeouts,
      rightTimeouts: _rightTimeouts,
      leftColor: _leftColor,
      rightColor: _rightColor,
      stopwatchElapsed: _stopwatchElapsed,
      stopwatchRunning: _stopwatchRunning,
      stopwatchStartedAt: _stopwatchStartedAt,
      timeoutSide: _timeoutSide,
      timeoutStartedAt: _timeoutStartedAt,
      completedSets: _completedSets,
      historyEntries: _historyEntries,
      rotationState: _rotationState,
    );
  }

  void _applyState(ScoreboardState state) {
    _leftPoints = state.leftPoints;
    _rightPoints = state.rightPoints;
    _leftSets = state.leftSets;
    _rightSets = state.rightSets;
    _leftTimeouts = state.leftTimeouts;
    _rightTimeouts = state.rightTimeouts;
    _leftColor = state.leftColor;
    _rightColor = state.rightColor;
    _stopwatchElapsed = state.stopwatchElapsed;
    _stopwatchRunning = state.stopwatchRunning;
    _stopwatchStartedAt = state.stopwatchStartedAt;
    _timeoutSide = state.timeoutSide;
    _timeoutStartedAt = state.timeoutStartedAt;
    _completedSets = state.completedSets;
    _historyEntries = state.historyEntries;
    _rotationState = state.rotationState;
  }

  Future<void> _saveCurrentStateSnapshot() async {
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final controller = TextEditingController(
          text:
              'Stand ${_now.day.toString().padLeft(2, '0')}.${_now.month.toString().padLeft(2, '0')} ${_now.hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}',
        );
        return AlertDialog(
          title: const Text('Stand speichern'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: 'Name',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(controller.text),
              child: const Text('Speichern'),
            ),
          ],
        );
      },
    );

    if (name == null || name.trim().isEmpty || !mounted) return;

    await _repository.saveSnapshot(
      ScoreboardSnapshot(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: name.trim(),
        savedAt: DateTime.now(),
        state: _currentState(),
      ),
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Punktestand gespeichert.')),
    );
  }

  Future<void> _shareSnapshot(ScoreboardSnapshot snapshot) async {
    final pretty = const JsonEncoder.withIndent('  ').convert(
      <String, dynamic>{
        'type': 'scoreboard-snapshot',
        'id': snapshot.id,
        'savedAt': snapshot.savedAt.toIso8601String(),
        'name': snapshot.name,
        'state': snapshot.state.toJson(),
      },
    );
    await AppBackupService.shareOrSaveJson(
      context,
      suggestedName:
          'volleyace-punktetafel-${DateTime.now().millisecondsSinceEpoch}.json',
      jsonText: pretty,
      subject: 'VolleyAce Punktetafel-Stand',
      dialogTitle: 'Punktetafel speichern',
      vace: true,
    );
  }

  Future<void> _openSnapshotLoader() async {
    final snapshots = await _repository.loadSnapshots();
    if (!mounted) return;

    if (snapshots.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Keine gespeicherten Stände'),
          content:
              const Text('Es sind noch keine alten Punktestände vorhanden.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, sheetSetState) {
            if (snapshots.isEmpty) {
              return const SafeArea(
                child: SizedBox(
                  height: 128,
                  child: Center(
                    child: Text('Noch keine gespeicherten Stände.'),
                  ),
                ),
              );
            }

            return SafeArea(
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: snapshots.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final snapshot = snapshots[index];
                  final savedAt = snapshot.savedAt;
                  final subtitle =
                      '${savedAt.day.toString().padLeft(2, '0')}.${savedAt.month.toString().padLeft(2, '0')}.${savedAt.year} ${savedAt.hour.toString().padLeft(2, '0')}:${savedAt.minute.toString().padLeft(2, '0')} • ${snapshot.state.leftPoints}:${snapshot.state.rightPoints}';
                  return Card(
                    child: ListTile(
                      title: Text(snapshot.name),
                      subtitle: Text(subtitle),
                      leading: const Icon(Icons.history),
                      onTap: () async {
                        final shouldLoad = await showDialog<bool>(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            title: const Text('Stand laden?'),
                            content: Text(
                              '„${snapshot.name}“ wird wiederhergestellt.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(dialogContext).pop(false),
                                child: const Text('Abbrechen'),
                              ),
                              FilledButton(
                                onPressed: () =>
                                    Navigator.of(dialogContext).pop(true),
                                child: const Text('Laden'),
                              ),
                            ],
                          ),
                        );

                        if (shouldLoad != true || !mounted) return;
                        Navigator.of(sheetContext).pop();
                        setState(() {
                          _leftPoints = snapshot.state.leftPoints;
                          _rightPoints = snapshot.state.rightPoints;
                          _leftSets = snapshot.state.leftSets;
                          _rightSets = snapshot.state.rightSets;
                          _leftTimeouts = snapshot.state.leftTimeouts;
                          _rightTimeouts = snapshot.state.rightTimeouts;
                          _leftColor = snapshot.state.leftColor;
                          _rightColor = snapshot.state.rightColor;
                          _stopwatchElapsed = snapshot.state.stopwatchElapsed;
                          _stopwatchRunning = snapshot.state.stopwatchRunning;
                          _stopwatchStartedAt =
                              snapshot.state.stopwatchStartedAt;
                          _timeoutSide = snapshot.state.timeoutSide;
                          _timeoutStartedAt = snapshot.state.timeoutStartedAt;
                          _completedSets = snapshot.state.completedSets;
                          _historyEntries = snapshot.state.historyEntries;
                          _rotationState = snapshot.state.rotationState;
                        });
                        _persist();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('„${snapshot.name}“ geladen.'),
                          ),
                        );
                      },
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 40,
                            height: 40,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: 'Stand teilen',
                              icon: const Icon(Icons.share_outlined),
                              onPressed: () => _shareSnapshot(snapshot),
                            ),
                          ),
                          const SizedBox(width: 4),
                          SizedBox(
                            width: 40,
                            height: 40,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: 'Stand löschen',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                final shouldDelete = await showDialog<bool>(
                                  context: context,
                                  builder: (dialogContext) => AlertDialog(
                                    title: const Text('Stand löschen?'),
                                    content: Text(
                                      '„${snapshot.name}“ wird endgültig gelöscht.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.of(dialogContext)
                                                .pop(false),
                                        child: const Text('Abbrechen'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.of(dialogContext)
                                                .pop(true),
                                        style: FilledButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFFe57373),
                                        ),
                                        child: const Text('Löschen'),
                                      ),
                                    ],
                                  ),
                                );

                                if (shouldDelete != true || !mounted) return;
                                await _repository.deleteSnapshot(snapshot.id);
                                if (!mounted) return;
                                sheetSetState(() {
                                  snapshots.removeWhere(
                                    (entry) => entry.id == snapshot.id,
                                  );
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _importSnapshot() async {
    try {
      final result = await FilePicker.pickFiles(
        dialogTitle: 'Punktestand importieren',
        type: FileType.custom,
        allowedExtensions: const ['json', 'vace'],
      );
      if (result.isEmpty) return;
      final bytes = await result.single.readAsBytes();
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) {
        throw const FormatException('Ungültiges Punktetafel-Format.');
      }
      final data = Map<String, dynamic>.from(decoded);
      final state = data['state'];
      final snapshot = state is Map
          ? ScoreboardSnapshot(
              id: data['id'] is String
                  ? data['id'] as String
                  : '${DateTime.now().millisecondsSinceEpoch}-file',
              name: data['name'] is String
                  ? data['name'] as String
                  : 'Importierter Punktestand',
              savedAt: data['savedAtMillis'] is num
                  ? DateTime.fromMillisecondsSinceEpoch(
                      (data['savedAtMillis'] as num).toInt(),
                    )
                  : DateTime.tryParse(data['savedAt'] is String
                          ? data['savedAt'] as String
                          : '') ??
                      DateTime.now(),
              state: ScoreboardState.fromJson(Map<String, dynamic>.from(state)),
            )
          : null;
      if (snapshot == null) {
        throw const FormatException('Kein gültiger Punktestand gefunden.');
      }
      final imported = ScoreboardSnapshot(
        id: '${DateTime.now().millisecondsSinceEpoch}-import',
        name: '${snapshot.name} (Import)',
        savedAt: DateTime.now(),
        state: snapshot.state,
      );
      await _repository.saveSnapshot(imported);
      if (!mounted) return;
      setState(() {
        _leftPoints = imported.state.leftPoints;
        _rightPoints = imported.state.rightPoints;
        _leftSets = imported.state.leftSets;
        _rightSets = imported.state.rightSets;
        _leftTimeouts = imported.state.leftTimeouts;
        _rightTimeouts = imported.state.rightTimeouts;
        _leftColor = imported.state.leftColor;
        _rightColor = imported.state.rightColor;
        _stopwatchElapsed = imported.state.stopwatchElapsed;
        _stopwatchRunning = imported.state.stopwatchRunning;
        _stopwatchStartedAt = imported.state.stopwatchStartedAt;
        _timeoutSide = imported.state.timeoutSide;
        _timeoutStartedAt = imported.state.timeoutStartedAt;
        _completedSets = imported.state.completedSets;
        _historyEntries = imported.state.historyEntries;
        _rotationState = imported.state.rotationState;
      });
      _persist();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Punktestand importiert.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text('Punktestand konnte nicht importiert werden: $error')),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _voiceRestartTimer?.cancel();
    _voiceVisibilityTimer?.cancel();
    if (_voiceEnabled) {
      _VoiceDispatcher.onStatus = null;
      _VoiceDispatcher.onError = null;
      unawaited(_VoiceDispatcher.speech.cancel());
    }
    _clockTimer?.cancel();
    WakelockPlus.disable();
    super.dispose();
  }

  _ScoreSnapshot get _snapshot => _ScoreSnapshot(
        leftPoints: _leftPoints,
        rightPoints: _rightPoints,
        leftSets: _leftSets,
        rightSets: _rightSets,
        leftTimeouts: _leftTimeouts,
        rightTimeouts: _rightTimeouts,
        leftColor: _leftColor,
        rightColor: _rightColor,
        completedSets: List<SetResult>.from(_completedSets),
        stopwatchElapsed: _stopwatchElapsed,
        stopwatchRunning: _stopwatchRunning,
        stopwatchStartedAt: _stopwatchStartedAt,
        timeoutSide: _timeoutSide,
        timeoutStartedAt: _timeoutStartedAt,
        rotationState: _rotationState,
      );

  void _addPoint({required bool left}) {
    _history.add(_snapshot);
    final previousRotation = _rotationState;
    Color? finishedSetColor;
    setState(() {
      if (left) {
        _leftPoints++;
      } else {
        _rightPoints++;
      }
      if (!_stopwatchRunning && _leftPoints + _rightPoints == 1) {
        _stopwatchRunning = true;
        _stopwatchStartedAt = _now;
      }
      _rotationState = _rotationState?.afterPoint(left ? 0 : 1);
      finishedSetColor = _finishSetIfNeeded();
    });
    _recordHistory(
      (left ? _leftColor : _rightColor) == _blue ? 'Punkt blau' : 'Punkt rot',
      color: left ? _leftColor : _rightColor,
    );
    final currentRotation = _rotationState;
    if (previousRotation != null && currentRotation != null) {
      if (previousRotation.servingSide != currentRotation.servingSide) {
        _recordHistory(
          'Aufschlagwechsel zu ${currentRotation.servingSide == 0 ? 'blau' : 'rot'}',
          color: currentRotation.servingSide == 0 ? _leftColor : _rightColor,
        );
      }
      if (previousRotation.left.positions.join('|') !=
              currentRotation.left.positions.join('|') ||
          previousRotation.right.positions.join('|') !=
              currentRotation.right.positions.join('|')) {
        _recordHistory('Automatische Rotation');
      }
    }
    if (finishedSetColor != null) {
      _recordHistory(
        finishedSetColor == _leftColor
            ? 'Satz beendet blau'
            : 'Satz beendet rot',
        color: finishedSetColor,
      );
    }
    _persist();
  }

  void _undoPoint({required bool left}) {
    if (_history.isNotEmpty) {
      _restorePrevious();
      return;
    }

    setState(() {
      if (left && _leftPoints > 0) _leftPoints--;
      if (!left && _rightPoints > 0) _rightPoints--;
    });
    _recordHistory(
      left ? 'Punkt zurückgenommen blau' : 'Punkt zurückgenommen rot',
      color: left ? _leftColor : _rightColor,
    );
    _persist();
  }

  void _addSet({required bool left}) async {
    final side = left ? 'blau' : 'rot';
    final shouldFinish = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Satz beenden?'),
        content: Text('Möchtest du den Satz für $side wirklich beenden?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Satz beenden'),
          ),
        ],
      ),
    );

    if (shouldFinish != true || !mounted) return;

    _history.add(_snapshot);
    final nextState = _currentState().completeSet(
      leftWon: left,
      wonAt: DateTime.now(),
      stopwatchAt: _stopwatchDuration,
    );
    setState(() {
      _applyState(nextState);
    });
    _recordHistory(left ? 'Satz beendet blau' : 'Satz beendet rot',
        color: left ? _leftColor : _rightColor);
    _persist();
  }

  void _undoSet() {
    if (_history.isNotEmpty) _restorePrevious();
  }

  void _restorePrevious() {
    final previous = _history.removeLast();
    setState(() {
      _leftPoints = previous.leftPoints;
      _rightPoints = previous.rightPoints;
      _leftSets = previous.leftSets;
      _rightSets = previous.rightSets;
      _leftTimeouts = previous.leftTimeouts;
      _rightTimeouts = previous.rightTimeouts;
      _leftColor = previous.leftColor;
      _rightColor = previous.rightColor;
      _completedSets = previous.completedSets;
      _stopwatchElapsed = previous.stopwatchElapsed;
      _stopwatchRunning = previous.stopwatchRunning;
      _stopwatchStartedAt = previous.stopwatchStartedAt;
      _timeoutSide = previous.timeoutSide;
      _timeoutStartedAt = previous.timeoutStartedAt;
      _rotationState = previous.rotationState;
    });
    _persist();
  }

  void _startTimeout({required bool left}) {
    if (_timeoutRunning) return;

    final remaining = left ? _leftTimeouts : _rightTimeouts;
    if (remaining <= 0) return;

    setState(() {
      if (left) {
        _leftTimeouts--;
        _timeoutSide = 0;
      } else {
        _rightTimeouts--;
        _timeoutSide = 1;
      }
      _timeoutStartedAt = _now;
    });
    _recordHistory(left ? 'Auszeit gestartet blau' : 'Auszeit gestartet rot',
        color: left ? _leftColor : _rightColor);
    _persist();
  }

  void _toggleTimeout({required bool left}) {
    final side = left ? 0 : 1;

    if (_timeoutRunning) {
      if (_timeoutSide == side) {
        unawaited(_showActiveTimeoutDialog(left: left));
      }
      return;
    }

    _startTimeout(left: left);
  }

  Future<void> _showActiveTimeoutDialog({required bool left}) async {
    final side = left ? 0 : 1;
    if (!_timeoutRunning || _timeoutSide != side) return;

    final takeBackTimeout = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Auszeit beenden?'),
        content: const Text(
          'Du kannst die laufende Auszeit nur beenden oder sie vollständig zurücknehmen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Beenden'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Zurücknehmen'),
          ),
        ],
      ),
    );

    if (!mounted || takeBackTimeout == null) return;

    setState(() {
      if (takeBackTimeout) {
        if (left) {
          _leftTimeouts = math.min(2, _leftTimeouts + 1);
        } else {
          _rightTimeouts = math.min(2, _rightTimeouts + 1);
        }
      }
      _timeoutSide = null;
      _timeoutStartedAt = null;
    });
    _recordHistory(
      takeBackTimeout
          ? (left
              ? 'Auszeit zurückgenommen blau'
              : 'Auszeit zurückgenommen rot')
          : (left ? 'Auszeit beendet blau' : 'Auszeit beendet rot'),
      color: left ? _leftColor : _rightColor,
    );
    _persist();
  }

  void _resetTimeoutsForNewSet() {
    _leftTimeouts = 2;
    _rightTimeouts = 2;
    _timeoutSide = null;
    _timeoutStartedAt = null;
  }

  Color? _finishSetIfNeeded() {
    final leftWon = _leftPoints >= 25 && _leftPoints - _rightPoints >= 2;
    final rightWon = _rightPoints >= 25 && _rightPoints - _leftPoints >= 2;

    if (leftWon) {
      _applyState(_currentState().completeSet(
        leftWon: true,
        wonAt: DateTime.now(),
        stopwatchAt: _stopwatchDuration,
      ));
      return _leftColor;
    } else if (rightWon) {
      _applyState(_currentState().completeSet(
        leftWon: false,
        wonAt: DateTime.now(),
        stopwatchAt: _stopwatchDuration,
      ));
      return _rightColor;
    }
    return null;
  }

  void _swapSides() {
    setState(() {
      final points = _leftPoints;
      final sets = _leftSets;
      final color = _leftColor;
      _leftPoints = _rightPoints;
      _rightPoints = points;
      _leftSets = _rightSets;
      _rightSets = sets;
      _leftColor = _rightColor;
      _rightColor = color;
      _rotationState = _rotationState?.swapSides();
      _history.clear();
    });
    _persist();
  }

  Future<void> _reset() async {
    final shouldReset = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Punktetafel zurücksetzen?'),
        content: const Text(
          'Punkte, Sätze, Stoppuhr und die gespeicherte Spielaufstellung werden zurückgesetzt.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Zurücksetzen'),
          ),
        ],
      ),
    );

    if (shouldReset != true || !mounted) return;

    setState(() {
      _leftPoints = 0;
      _rightPoints = 0;
      _leftSets = 0;
      _rightSets = 0;
      _resetTimeoutsForNewSet();
      _leftColor = _blue;
      _rightColor = _red;
      _history.clear();
      _historyEntries = <ScoreboardHistoryEntry>[];
      _stopwatchRunning = false;
      _stopwatchElapsed = Duration.zero;
      _stopwatchStartedAt = null;
      _timeoutSide = null;
      _timeoutStartedAt = null;
      _completedSets = <SetResult>[];
      _rotationState = null;
    });
    _persist();
  }

  void _openHistoryPage() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => _SetHistoryPage(
          entries: List<ScoreboardHistoryEntry>.unmodifiable(_historyEntries),
          sets: List<SetResult>.unmodifiable(_completedSets),
        ),
      ),
    );
  }

  Future<void> _openRotationSetup() async {
    final result = await Navigator.of(context).push<RotationSetupResult>(
      MaterialPageRoute<RotationSetupResult>(
        builder: (_) => RotationSetupPage(
          database: widget.database,
          initial: _rotationState,
        ),
      ),
    );
    if (result == null || !mounted) return;
    final updated = result.rotation;
    if (jsonEncode(_rotationState?.toJson()) == jsonEncode(updated.toJson())) {
      return;
    }
    _history.add(_snapshot);
    setState(() => _rotationState = updated);
    _recordHistory('Spielaufstellung geändert');
    _persist();
  }

  Widget _rotationSetupButton() => IconButton(
        key: const ValueKey('rotation-setup-button'),
        tooltip: _rotationState == null
            ? 'Spielinfos und Aufstellung'
            : 'Aufstellung und Rotation',
        onPressed: _openRotationSetup,
        icon: Icon(
          _rotationState == null
              ? Icons.sports_volleyball_outlined
              : Icons.sports_volleyball,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: _rotationSetupButton(),
        actions: [
          if (Theme.of(context).platform == TargetPlatform.android) ...[
            _voiceInputButton(),
            _voiceButton(),
          ],
          IconButton(
            key: const ValueKey('save-scoreboard-button'),
            tooltip: 'Stand speichern',
            onPressed: _saveCurrentStateSnapshot,
            icon: const Icon(Icons.save_outlined),
          ),
          IconButton(
            key: const ValueKey('load-scoreboard-button'),
            tooltip: 'Stand laden',
            onPressed: _openSnapshotLoader,
            icon: const Icon(Icons.folder_open),
          ),
          IconButton(
            key: const ValueKey('import-scoreboard-button'),
            tooltip: 'Punktestand importieren',
            onPressed: _importSnapshot,
            icon: const Icon(Icons.file_upload_outlined),
          ),
          IconButton(
            key: const ValueKey('history-appbar-button'),
            tooltip: 'Punkteverlauf',
            onPressed: _openHistoryPage,
            icon: const Icon(Icons.history),
          ),
          IconButton(
            tooltip: 'Reset',
            onPressed: _reset,
            icon: const Icon(Icons.restart_alt),
          ),
        ],
      ),
      body: SafeArea(
        child: !_isLoaded
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (context, constraints) {
                  final isLandscapeViewport =
                      constraints.maxWidth >= constraints.maxHeight;
                  const padding = 8.0;
                  final boardWidth = math.max(
                    0.0,
                    constraints.maxWidth - padding * 2,
                  );
                  final boardHeight = math.max(
                    0.0,
                    constraints.maxHeight - padding * 2,
                  );

                  return Center(
                    child: SingleChildScrollView(
                      physics: isLandscapeViewport
                          ? const NeverScrollableScrollPhysics()
                          : const ClampingScrollPhysics(),
                      padding: const EdgeInsets.all(padding),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: boardWidth,
                            height: boardHeight,
                            child: _buildBoard(context),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildBoard(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape = constraints.maxWidth >= constraints.maxHeight;
        final scale = math
            .min(
              constraints.maxWidth / 1100,
              constraints.maxHeight / 500,
            )
            .clamp(0.35, 1.0);
        final cardScale = isLandscape ? scale * 1.25 : scale;

        Widget buildCenterPanel() {
          return LayoutBuilder(
            builder: (context, centerConstraints) {
              final squareSide = math.min(
                centerConstraints.maxWidth,
                centerConstraints.maxHeight,
              );
              final partSide = squareSide * 5 / 13;

              return Align(
                alignment:
                    isLandscape ? const Alignment(-0.95, 0) : Alignment.center,
                child: SizedBox.square(
                  dimension: squareSide,
                  child: Column(
                    mainAxisSize: MainAxisSize.max,
                    children: [
                      if (isLandscape)
                        const Expanded(
                          flex: 1,
                          child: SizedBox.shrink(),
                        ),
                      Expanded(
                        flex: 5,
                        child: Align(
                          alignment: Alignment.center,
                          child: _SetWins(
                            leftSets: _leftSets,
                            rightSets: _rightSets,
                            leftColor: _leftColor,
                            rightColor: _rightColor,
                            tileWidth: partSide,
                            tileHeight: partSide,
                            fontSize: partSide * 1.35,
                            gap: partSide * 0.12,
                            borderRadius: 12,
                            onLeftSwipeDown: () => _addSet(left: true),
                            onRightSwipeDown: () => _addSet(left: false),
                            onSwipeUp: _undoSet,
                            onHorizontalSwipe: _swapSides,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: GestureDetector(
                              onTap: _toggleStopwatch,
                              onLongPress: _resetStopwatch,
                              child: Semantics(
                                label:
                                    'Stoppuhr $_stopwatchText, ${_stopwatchRunning ? 'läuft' : 'gestoppt'}. Tippen zum ${_stopwatchRunning ? 'stoppen' : 'starten'}, lange drücken zum Zurücksetzen.',
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _stopwatchRunning
                                          ? Icons.pause_circle_filled
                                          : Icons.play_circle_fill,
                                      color: Colors.white,
                                      size: (partSide * 0.92).clamp(20, 74),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      _stopwatchText,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                        fontSize:
                                            (partSide * 0.92).clamp(20, 74),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 5,
                        child: Center(
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: partSide * 0.12,
                            runSpacing: partSide * 0.12,
                            children: [
                              _TimeoutButton(
                                key: const ValueKey('blue-timeout-button'),
                                teamKeyPrefix: 'blue',
                                color: _leftColor,
                                remaining: _leftTimeouts,
                                active: _timeoutRunning && _timeoutSide == 0,
                                countdown: _timeoutText,
                                tileWidth: partSide,
                                tileHeight: partSide,
                                fontSize: partSide * 0.42,
                                borderRadius: 12,
                                onPressed: _timeoutRunning && _timeoutSide == 0
                                    ? () => _showActiveTimeoutDialog(left: true)
                                    : (_leftTimeouts > 0
                                        ? () => _toggleTimeout(left: true)
                                        : null),
                                onLongPress: _timeoutRunning &&
                                        _timeoutSide == 0
                                    ? () => _showActiveTimeoutDialog(left: true)
                                    : null,
                              ),
                              _TimeoutButton(
                                key: const ValueKey('red-timeout-button'),
                                teamKeyPrefix: 'red',
                                color: _rightColor,
                                remaining: _rightTimeouts,
                                active: _timeoutRunning && _timeoutSide == 1,
                                countdown: _timeoutText,
                                tileWidth: partSide,
                                tileHeight: partSide,
                                fontSize: partSide * 0.42,
                                borderRadius: 12,
                                onPressed: _timeoutRunning && _timeoutSide == 1
                                    ? () =>
                                        _showActiveTimeoutDialog(left: false)
                                    : (_rightTimeouts > 0
                                        ? () => _toggleTimeout(left: false)
                                        : null),
                                onLongPress: _timeoutRunning &&
                                        _timeoutSide == 1
                                    ? () =>
                                        _showActiveTimeoutDialog(left: false)
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        }

        if (isLandscape) {
          return Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      flex: 1,
                      child: _ScorePanel(
                        score: _leftPoints,
                        color: _leftColor,
                        label: _leftColor == _blue ? 'blau' : 'rot',
                        fontSize: 300 * cardScale,
                        borderRadius: 12 * cardScale,
                        onSwipeDown: () => _addPoint(left: true),
                        onSwipeUp: () => _undoPoint(left: true),
                      ),
                    ),
                    Expanded(
                      flex: 1,
                      child: buildCenterPanel(),
                    ),
                    Expanded(
                      flex: 1,
                      child: _ScorePanel(
                        score: _rightPoints,
                        color: _rightColor,
                        label: _rightColor == _blue ? 'blau' : 'rot',
                        fontSize: 300 * cardScale,
                        borderRadius: 12 * cardScale,
                        onSwipeDown: () => _addPoint(left: false),
                        onSwipeUp: () => _undoPoint(left: false),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        return Column(
          children: [
            Expanded(
              child: Column(
                children: [
                  Expanded(
                    child: _ScorePanel(
                      score: _leftPoints,
                      color: _leftColor,
                      label: _leftColor == _blue ? 'blau' : 'rot',
                      fontSize: 300 * cardScale,
                      borderRadius: 12 * cardScale,
                      onSwipeDown: () => _addPoint(left: true),
                      onSwipeUp: () => _undoPoint(left: true),
                    ),
                  ),
                  Expanded(
                    child: buildCenterPanel(),
                  ),
                  Expanded(
                    child: _ScorePanel(
                      score: _rightPoints,
                      color: _rightColor,
                      label: _rightColor == _blue ? 'blau' : 'rot',
                      fontSize: 300 * cardScale,
                      borderRadius: 12 * cardScale,
                      onSwipeDown: () => _addPoint(left: false),
                      onSwipeUp: () => _undoPoint(left: false),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ScorePanel extends StatelessWidget {
  const _ScorePanel({
    required this.score,
    required this.color,
    required this.label,
    required this.fontSize,
    required this.borderRadius,
    required this.onSwipeDown,
    required this.onSwipeUp,
  });

  final int score;
  final Color color;
  final String label;
  final double fontSize;
  final double borderRadius;
  final VoidCallback onSwipeDown;
  final VoidCallback onSwipeUp;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final squareSize =
            math.min(constraints.maxWidth, constraints.maxHeight);
        return Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanEnd: (details) {
              final velocity = details.velocity.pixelsPerSecond;
              if (velocity.dy > 180) {
                onSwipeDown();
              } else if (velocity.dy < -180) {
                onSwipeUp();
              }
            },
            child: Semantics(
              label: '$label: $score Punkte',
              child: SizedBox(
                width: squareSize,
                height: squareSize,
                child: Container(
                  key: ValueKey('$label-score-panel'),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(borderRadius),
                  ),
                  alignment: Alignment.center,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOutBack,
                    switchOutCurve: Curves.easeIn,
                    transitionBuilder: (child, animation) {
                      return ScaleTransition(scale: animation, child: child);
                    },
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$score',
                        key: ValueKey('$score-$color'),
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: fontSize,
                          fontWeight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SetWins extends StatelessWidget {
  const _SetWins({
    required this.leftSets,
    required this.rightSets,
    required this.leftColor,
    required this.rightColor,
    required this.tileWidth,
    required this.tileHeight,
    required this.fontSize,
    required this.gap,
    required this.borderRadius,
    required this.onLeftSwipeDown,
    required this.onRightSwipeDown,
    required this.onSwipeUp,
    required this.onHorizontalSwipe,
  });

  final int leftSets;
  final int rightSets;
  final Color leftColor;
  final Color rightColor;
  final double tileWidth;
  final double tileHeight;
  final double fontSize;
  final double gap;
  final double borderRadius;
  final VoidCallback onLeftSwipeDown;
  final VoidCallback onRightSwipeDown;
  final VoidCallback onSwipeUp;
  final VoidCallback onHorizontalSwipe;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('set-score-area'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (_) => onHorizontalSwipe(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _SetNumber(
            value: leftSets,
            color: leftColor,
            label: leftColor == AppPalette.blue ? 'blau' : 'rot',
            tileWidth: tileWidth,
            tileHeight: tileHeight,
            fontSize: fontSize,
            borderRadius: borderRadius,
            onSwipeDown: onLeftSwipeDown,
            onSwipeUp: onSwipeUp,
          ),
          SizedBox(width: gap),
          _SetNumber(
            value: rightSets,
            color: rightColor,
            label: rightColor == AppPalette.blue ? 'blau' : 'rot',
            tileWidth: tileWidth,
            tileHeight: tileHeight,
            fontSize: fontSize,
            borderRadius: borderRadius,
            onSwipeDown: onRightSwipeDown,
            onSwipeUp: onSwipeUp,
          ),
        ],
      ),
    );
  }
}

class _SetNumber extends StatelessWidget {
  const _SetNumber({
    required this.value,
    required this.color,
    required this.label,
    required this.tileWidth,
    required this.tileHeight,
    required this.fontSize,
    required this.borderRadius,
    required this.onSwipeDown,
    required this.onSwipeUp,
  });

  final int value;
  final Color color;
  final String label;
  final double tileWidth;
  final double tileHeight;
  final double fontSize;
  final double borderRadius;
  final VoidCallback onSwipeDown;
  final VoidCallback onSwipeUp;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: ValueKey('$label-set-panel'),
      behavior: HitTestBehavior.opaque,
      onVerticalDragEnd: (details) {
        final velocity = details.velocity.pixelsPerSecond;
        if (velocity.dy > 180) {
          onSwipeDown();
        } else if (velocity.dy < -180) {
          onSwipeUp();
        }
      },
      child: Semantics(
        label: '$label: $value gewonnene Sätze',
        child: Container(
          width: tileWidth,
          height: tileHeight,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(borderRadius),
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$value',
                key: ValueKey(value),
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: fontSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScoreHistoryEntry {
  const _ScoreHistoryEntry({
    required this.entry,
    required this.leftPoints,
    required this.rightPoints,
    required this.leftSets,
    required this.rightSets,
    required this.setNumber,
  });

  final ScoreboardHistoryEntry entry;
  final int leftPoints;
  final int rightPoints;
  final int leftSets;
  final int rightSets;
  final int setNumber;
}

class _ScoreHistoryTimeline extends StatelessWidget {
  const _ScoreHistoryTimeline({required this.entries});

  final List<_ScoreHistoryEntry> entries;

  String _formatTimestamp(DateTime value) {
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '$day.$month. $hour:$minute';
  }

  String _formatDuration(Duration value) {
    final mm = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lineColor = theme.colorScheme.outlineVariant;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 46, right: 14, bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Aktion',
                  style: theme.textTheme.labelMedium,
                ),
              ),
              Text('Zeit', style: theme.textTheme.labelMedium),
            ],
          ),
        ),
        for (var index = 0; index < entries.length; index++)
          _ScoreHistoryTimelineRow(
            item: entries[index],
            previousSetNumber: index == 0 ? null : entries[index - 1].setNumber,
            lineColor: lineColor,
            formatTimestamp: _formatTimestamp,
            formatDuration: _formatDuration,
          ),
      ],
    );
  }
}

class _ScoreHistoryTimelineRow extends StatelessWidget {
  const _ScoreHistoryTimelineRow({
    required this.item,
    required this.previousSetNumber,
    required this.lineColor,
    required this.formatTimestamp,
    required this.formatDuration,
  });

  final _ScoreHistoryEntry item;
  final int? previousSetNumber;
  final Color lineColor;
  final String Function(DateTime) formatTimestamp;
  final String Function(Duration) formatDuration;

  @override
  Widget build(BuildContext context) {
    final entry = item.entry;
    final eventColor = entry.color ?? Theme.of(context).colorScheme.primary;
    final isSet = entry.action.startsWith('Satz beendet');
    final isTimeout = entry.action.startsWith('Auszeit');
    final scoreText = isSet
        ? '${item.leftSets}:${item.rightSets}'
        : '${item.leftPoints} : ${item.rightPoints}';
    final detailText = isSet
        ? 'Satz ${item.setNumber} abgeschlossen'
        : isTimeout
            ? 'Satz ${item.setNumber}  •  ${formatDuration(entry.stopwatchAt)}'
            : 'Satz ${item.setNumber}  •  ${formatDuration(entry.stopwatchAt)}';
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        if (previousSetNumber != null && previousSetNumber != item.setNumber)
          Padding(
            padding: const EdgeInsets.only(left: 48, bottom: 10, top: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Satz ${item.setNumber}',
                style: textTheme.labelLarge?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 36,
                child: Column(
                  children: [
                    Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: eventColor,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.surface,
                          width: 3,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: eventColor.withValues(alpha: 0.35),
                            blurRadius: 5,
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: Container(width: 2, color: lineColor)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: lineColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              entry.action,
                              style: textTheme.titleSmall?.copyWith(
                                color: eventColor,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Text(
                            scoreText,
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(detailText, style: textTheme.bodyLarge),
                      const SizedBox(height: 4),
                      Text(
                        '${formatTimestamp(entry.occurredAt)}  •  ${formatDuration(entry.stopwatchAt)}',
                        style: textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SetHistoryPage extends StatelessWidget {
  const _SetHistoryPage({required this.entries, required this.sets});

  final List<ScoreboardHistoryEntry> entries;
  final List<SetResult> sets;

  List<_ScoreHistoryEntry> _timelineEntries() {
    final sortedEntries = List<ScoreboardHistoryEntry>.from(entries)
      ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    final timeline = <_ScoreHistoryEntry>[];
    var leftPoints = 0;
    var rightPoints = 0;
    var leftSets = 0;
    var rightSets = 0;
    var setNumber = 1;

    for (final entry in sortedEntries) {
      final isLeft = entry.action.endsWith('blau');
      final isRight = entry.action.endsWith('rot');
      final isPoint = entry.action.startsWith('Punkt ');
      final isUndo = entry.action.startsWith('Punkt zurückgenommen');
      final isSet = entry.action.startsWith('Satz beendet');

      if (isUndo && isLeft && leftPoints > 0) {
        leftPoints--;
      } else if (isUndo && isRight && rightPoints > 0) {
        rightPoints--;
      } else if (isPoint && isLeft) {
        leftPoints++;
      } else if (isPoint && isRight) {
        rightPoints++;
      }

      if (isSet) {
        if (isLeft) {
          leftSets++;
        } else if (isRight) {
          rightSets++;
        }
      }

      timeline.add(
        _ScoreHistoryEntry(
          entry: entry,
          leftPoints: leftPoints,
          rightPoints: rightPoints,
          leftSets: leftSets,
          rightSets: rightSets,
          setNumber: setNumber,
        ),
      );

      if (isSet) {
        leftPoints = 0;
        rightPoints = 0;
        setNumber++;
      }
    }
    return timeline;
  }

  @override
  Widget build(BuildContext context) {
    final timelineEntries = _timelineEntries();
    return Scaffold(
      appBar: AppBar(title: const Text('Punkteverlauf')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: entries.isEmpty && sets.isEmpty
              ? const Center(
                  child: Text('Noch keine Verlaufseinträge vorhanden.'),
                )
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${timelineEntries.length} Aktionen',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${sets.length} abgeschlossene Sätze',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                      if (sets.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text(
                          'Satzpunkte',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        for (var index = 0; index < sets.length; index++)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundColor: sets[index].winnerColor,
                              child: Text('${index + 1}'),
                            ),
                            title: Text(
                              '${sets[index].leftPoints} : ${sets[index].rightPoints}',
                            ),
                            subtitle: Text(
                              'Satz ${index + 1} abgeschlossen',
                            ),
                          ),
                      ],
                      Text(
                        'Verlauf',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      _ScoreHistoryTimeline(entries: timelineEntries),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _TimeoutButton extends StatelessWidget {
  const _TimeoutButton({
    super.key,
    required this.teamKeyPrefix,
    required this.color,
    required this.remaining,
    required this.active,
    required this.countdown,
    required this.tileWidth,
    required this.tileHeight,
    required this.fontSize,
    required this.borderRadius,
    required this.onPressed,
    this.onLongPress,
  });

  final String teamKeyPrefix;
  final Color color;
  final int remaining;
  final bool active;
  final String countdown;
  final double tileWidth;
  final double tileHeight;
  final double fontSize;
  final double borderRadius;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  String get _usedText => '${2 - remaining}';

  @override
  Widget build(BuildContext context) {
    final accent = active ? Colors.white : Colors.white70;
    final enabled = active || remaining > 0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPressed,
      onLongPress: onLongPress,
      child: Semantics(
        label: active
            ? 'Auszeit läuft, noch $countdown'
            : 'Auszeiten genommen: $_usedText von 2',
        child: Container(
          width: tileWidth,
          height: tileHeight,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: active
                  ? Colors.white.withValues(alpha: 0.8)
                  : Colors.transparent,
              width: 2,
            ),
          ),
          child: Opacity(
            opacity: enabled ? 1 : 0.45,
            child: Stack(
              children: [
                Positioned(
                  left: 8,
                  top: 6,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.access_time,
                        size: 16,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                      if (active) ...[
                        const SizedBox(width: 4),
                        Text(
                          countdown,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.92),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            height: 1,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      _usedText,
                      key: ValueKey('$teamKeyPrefix-timeout-count'),
                      style: TextStyle(
                        color: accent,
                        fontSize: fontSize * 0.76,
                        fontWeight: FontWeight.w700,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
