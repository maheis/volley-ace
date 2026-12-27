import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sembast/sembast.dart';

import '../settings/settings_repository.dart';
import '../settings/server_connection_client.dart';
import '../teams/teams_page.dart';
import 'shared_team_page.dart';
import 'cloud_readonly.dart';
import 'subscription_update_watcher.dart';
import 'team_sharing_repository.dart';
import 'team_qr_input.dart';

String _groupTeamId(String id) => _groupAccessValue(teamIdAlias(id));

String _groupAccessValue(String value) => RegExp(r'.{1,4}')
    .allMatches(value)
    .map((match) => match.group(0)!)
    .join(' ');

String _groupReadPin(String pin) =>
    '${pin.substring(0, 3)} ${pin.substring(3, 6)} ${pin.substring(6)}';

String _normalizeTeamInput(String value) =>
    value.replaceAll(RegExp(r'[\s-]'), '').toLowerCase();

String _actionError(Object error) => switch (error) {
      ServerRequestException() => error.message,
      FormatException() => error.message,
      _ => 'Aktion fehlgeschlagen. Verbindung und sicheren Gerätespeicher prüfen.',
    };

class TeamSharingPage extends StatefulWidget {
  const TeamSharingPage(
      {super.key,
      required this.database,
      this.initialTeamId,
      this.repository,
      this.qrReader});
  final Database database;
  final int? initialTeamId;
  final TeamSharingRepository? repository;
  final TeamQrReader? qrReader;

  @override
  State<TeamSharingPage> createState() => _TeamSharingPageState();
}

class _TeamSharingPageState extends State<TeamSharingPage> {
  TeamSharingRepository? _repository;
  List<CloudTeam> _entries = [];
  List<Team> _teams = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _repository ??= widget.repository ??
          TeamSharingRepository(widget.database,
              settings: await SettingsRepository(widget.database).load());
      final entries = await _repository!.load();
      final teams = await TeamsRepository(widget.database).load();
      if (mounted) {
        setState(() {
          _entries = entries;
          _teams = teams;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Cloud-Daten konnten nicht geladen werden.';
        });
      }
    }
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() => _error = _actionError(error));
      }
    } finally {
      await _load();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text(title),
                content: Text(message),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Abbrechen')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Bestätigen')),
                ],
              )) ??
      false;

  Future<void> _publish([CloudTeam? existing]) async {
    if (_teams.isEmpty) return;
    final initial = existing?.localTeamId ?? widget.initialTeamId;
    Team selected =
        _teams.where((team) => team.id == initial).firstOrNull ?? _teams.first;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
                title: const Text('Team veröffentlichen'),
                content: SizedBox(
                    width: 440,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      DropdownButtonFormField<int>(
                        initialValue: selected.id,
                        isExpanded: true,
                        decoration:
                            const InputDecoration(labelText: 'Lokales Team'),
                        items: [
                          for (final team in _teams)
                            DropdownMenuItem(
                                value: team.id, child: Text(team.name))
                        ],
                        onChanged: existing?.localTeamId != null
                            ? null
                            : (id) => update(() => selected =
                                _teams.firstWhere((team) => team.id == id)),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                          'Kader, verknüpfte Spiele, Trainings, Pläne und Übungen werden für '
                          'Trainer mit Lesezugang veröffentlicht. Dazu gehören enthaltene Geburtsdaten, '
                          'Profile, Teilnahme und Kommentare. Der Serverbetreiber kann die Inhalte lesen.'),
                      if (existing != null) ...[
                        const SizedBox(height: 12),
                        Text(
                            'Serverteam: ${existing.name}, Revision ${existing.revision}'),
                      ],
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Abbrechen')),
                  FilledButton.icon(
                      onPressed: () => Navigator.pop(context, true),
                      icon: const Icon(Icons.cloud_upload_outlined),
                      label: const Text('Veröffentlichen')),
                ],
              )),
    );
    if (accepted != true || !mounted) return;
    await _perform(() async {
      final result = await _repository!.publish(selected, existing: existing);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                '${result.name}: Revision ${result.revision} veröffentlicht')));
      }
    });
  }

  Future<void> _syncTeams() async {
    await _perform(() async {
      final entries = (await _repository!.load())
          .where((entry) => entry.owner && entry.revision > 0)
          .toList();
      final failures = <String>[];
      var successes = 0;
      for (final entry in entries) {
        try {
          final teams = await TeamsRepository(widget.database).load();
          final team =
              teams.where((team) => team.id == entry.localTeamId).firstOrNull;
          if (team == null) {
            failures.add(
                '${entry.name}: Lokales Team nicht zugeordnet oder nicht gefunden.');
            continue;
          }
          if (await CloudReadonlyGuard.isReadOnly(
              widget.database, 'teams', team.id)) {
            failures.add(
                '${entry.name}: Das zugeordnete Team ist ein Leseabonnement.');
            continue;
          }
          await _repository!.publish(team, existing: entry);
          successes++;
        } catch (error) {
          failures.add('${entry.name}: ${_actionError(error)}');
        }
      }
      if (!mounted) return;
      final subscriptions = await SubscriptionUpdateCoordinator.forDatabase(
              widget.database)
          .check(
        repository: _repository!,
        isActive: () => mounted,
        includePostponed: true,
        confirm: (current, remote) =>
            confirmSubscriptionUpdate(context, current, remote),
      );
      if (!mounted) return;
      failures.addAll(subscriptions.failures);
      final summary = 'Synchronisiert: $successes/${entries.length}. '
          'Abos: ${subscriptions.checked} geprüft, '
          '${subscriptions.imported} importiert.'
          '${subscriptions.removed.isEmpty ? '' : '\nFreigabe aufgehoben, Abo entfernt: ${subscriptions.removed.join(', ')}'}';
      if (failures.isNotEmpty) {
        setState(() => _error = '$summary\n${failures.join('\n')}');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(summary),
        ));
      }
    });
  }

  Future<void> _subscribe() async {
    final repository = _repository!;
    await showDialog<void>(
        context: context,
        builder: (_) => _TeamLinkDialog(
              serverUrl: repository.settings.serverUrl,
              qrReader: widget.qrReader ?? TeamQrInput.read,
              onSubscribe: (id, pin) async {
                if (mounted) {
                  setState(() {
                    _busy = true;
                    _error = null;
                  });
                }
                try {
                  await repository.subscribe(id, pin);
                } finally {
                  if (mounted) await _load();
                  if (mounted) setState(() => _busy = false);
                }
              },
            ));
  }

  Future<void> _restore() async {
    final input = TextEditingController();
    final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Team-Zugang wiederherstellen'),
              content: SizedBox(
                  width: 440,
                  child: TextField(
                      controller: input,
                      maxLines: 6,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                          labelText: 'Gesicherter Team-Zugang'))),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Abbrechen')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Wiederherstellen')),
              ],
            ));
    final access = input.text;
    if (accepted == true && mounted) {
      await _perform(() async {
        await _repository!.restoreAccess(access);
      });
    }
    input.dispose();
  }

  Future<void> _access(CloudTeam entry, {bool write = false}) async {
    await _perform(() async {
      final access =
          await _repository!.accessBackup(entry, includeWriteKey: write);
      final fields = jsonDecode(access) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => _busy = false);
      await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text(write ? 'Schreibzugang sichern' : 'Lesezugang'),
                content: SizedBox(
                    width: 480,
                    child: SingleChildScrollView(
                        child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(write
                            ? 'Vertraulich: Dieser Zugang erlaubt Änderungen und Löschung. '
                                'Sicher aufbewahren. Nicht an lesende Abonnenten weitergeben.'
                            : 'Vertraulich: Der Lesezugang gilt für den gesamten veröffentlichten Teamstand.'),
                        const SizedBox(height: 16),
                        Text(entry.name,
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 12),
                        const Text('Team-ID'),
                        Row(children: [
                          Expanded(
                              child: SelectableText(
                                  _groupTeamId(fields['id'] as String),
                                  key: const ValueKey('team-access-id'))),
                          IconButton(
                              tooltip: 'Team-ID kopieren',
                              icon: const Icon(Icons.copy_outlined),
                              onPressed: () => Clipboard.setData(
                                  ClipboardData(text: fields['id'] as String))),
                        ]),
                        const SizedBox(height: 12),
                        Text(write
                            ? 'Schreibschlüssel (Master-PIN)'
                            : 'Lese-PIN'),
                        Row(children: [
                          Expanded(
                              child: SelectableText(
                                  write
                                      ? _groupAccessValue(
                                          fields['writeKey'] as String)
                                      : _groupReadPin(
                                          fields['readPin'] as String),
                                  key: ValueKey(write
                                      ? 'team-access-write-key'
                                      : 'team-access-read-pin'))),
                          IconButton(
                              tooltip: write
                                  ? 'Schreibschlüssel kopieren'
                                  : 'Lese-PIN kopieren',
                              icon: const Icon(Icons.copy_outlined),
                              onPressed: () => Clipboard.setData(ClipboardData(
                                  text: fields[write ? 'writeKey' : 'readPin']
                                      as String))),
                        ]),
                        const SizedBox(height: 16),
                        Center(
                            child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Tooltip(
                            message: 'QR-Code vergrößern',
                            child: InkWell(
                              onTap: () => Navigator.of(context).push<void>(
                                MaterialPageRoute(
                                  fullscreenDialog: true,
                                  builder: (_) => _FullScreenTeamQr(
                                      access: access, write: write),
                                ),
                              ),
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: QrImageView(
                                  key: const ValueKey('team-access-qr'),
                                  data: access,
                                  backgroundColor: Colors.white,
                                  padding: const EdgeInsets.all(20),
                                  semanticsLabel: write
                                      ? 'Vertraulicher Team-Schreibzugang als QR-Code'
                                      : 'Team-Lesezugang als QR-Code',
                                ),
                              ),
                            ),
                          ),
                        )),
                      ],
                    ))),
                actions: [
                  TextButton.icon(
                      icon: const Icon(Icons.copy_outlined),
                      label: const Text('Kopieren'),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: access));
                      }),
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Schließen')),
                ],
              ));
    });
  }

  Future<void> _menu(CloudTeam entry, String action) async {
    switch (action) {
      case 'refresh':
        await _perform(() async {
          try {
            await _repository!.refresh(entry);
          } on TeamPublicationRevokedException {
            if (entry.owner) {
              throw const ServerRequestException(
                  'Die Veröffentlichung wurde bereits beendet.');
            }
            await _repository!.removeRevoked(entry);
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text('Freigabe aufgehoben, Abo entfernt: ${entry.name}'),
              ));
            }
          }
        });
      case 'publish':
        await _publish(entry);
      case 'read':
        await _access(entry);
      case 'write':
        await _access(entry, write: true);
      case 'remove':
        final accepted = await _confirm(
            entry.owner ? 'Veröffentlichung beenden?' : 'Abonnement entfernen?',
            entry.owner
                ? 'Der Serverstand wird gelöscht. Lokale Teams bleiben erhalten. '
                    'Abonnenten können bereits heruntergeladene Kopien weiter besitzen.'
                : 'Der gespeicherte Teamstand und der Lesezugang werden von diesem Gerät entfernt.');
        if (accepted && mounted) {
          await _perform(() => _repository!.remove(entry));
        }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Teams teilen'), actions: [
          if (_entries.any((entry) => !entry.owner || entry.revision > 0))
            IconButton(
              key: const ValueKey('sync-published-teams'),
              tooltip: 'Teams und Abonnements synchronisieren',
              onPressed: _busy || _loading ? null : _syncTeams,
              icon: const Icon(Icons.sync),
            ),
          IconButton(
              key: const ValueKey('subscribe-team'),
              tooltip: 'Team abonnieren',
              onPressed: _busy || _loading ? null : _subscribe,
              icon: const Icon(Icons.add_link)),
          IconButton(
              tooltip: 'Team-Zugang wiederherstellen',
              onPressed: _busy || _loading ? null : _restore,
              icon: const Icon(Icons.key_outlined)),
        ]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_busy) const LinearProgressIndicator(),
                  if (_error != null)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(_error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error))),
                  if (_teams.isNotEmpty &&
                      (_entries.isEmpty ||
                          _entries.any((entry) => entry.owner)))
                    Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                            key: const ValueKey('publish-team'),
                            onPressed: _busy || _repository == null
                                ? null
                                : () => _publish(),
                            icon: const Icon(Icons.cloud_upload_outlined),
                            label: const Text('Team veröffentlichen'))),
                  const SizedBox(height: 16),
                  if (_entries.isEmpty)
                    const Text(
                        'Keine veröffentlichten oder abonnierten Teams.'),
                  for (final entry in _entries)
                    Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: InkWell(
                        onTap: _busy
                            ? null
                            : () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                    builder: (_) =>
                                        SharedTeamPage(team: entry))),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Expanded(
                                    child: Text(entry.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium)),
                                if (entry.revision > 0)
                                  IconButton(
                                    key: ValueKey(
                                        'show-read-access-${entry.recordKey}'),
                                    tooltip: 'Lesezugriff anzeigen',
                                    onPressed:
                                        _busy ? null : () => _access(entry),
                                    icon: const Icon(CupertinoIcons.eyeglasses),
                                  ),
                                if (entry.owner)
                                  IconButton(
                                    key: ValueKey(
                                        'show-write-access-${entry.recordKey}'),
                                    tooltip: 'Schreibzugriff anzeigen',
                                    onPressed: _busy
                                        ? null
                                        : () => _access(entry, write: true),
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                PopupMenuButton<String>(
                                  enabled: !_busy,
                                  tooltip: 'Team-Aktionen',
                                  onSelected: (action) => _menu(entry, action),
                                  itemBuilder: (_) => [
                                    if (entry.revision > 0)
                                      const PopupMenuItem(
                                          value: 'refresh',
                                          child: Text('Aktualisieren')),
                                    if (entry.owner && _teams.isNotEmpty)
                                      const PopupMenuItem(
                                          value: 'publish',
                                          child: Text('Veröffentlichen')),
                                    if (entry.revision > 0)
                                      const PopupMenuItem(
                                          value: 'read',
                                          child: Text('Lesezugang anzeigen')),
                                    if (entry.owner)
                                      const PopupMenuItem(
                                          value: 'write',
                                          child: Text('Schreibzugang sichern')),
                                    PopupMenuItem(
                                        value: 'remove',
                                        child: Text(entry.owner
                                            ? 'Veröffentlichung beenden'
                                            : 'Abonnement entfernen')),
                                  ],
                                ),
                              ]),
                              const SizedBox(height: 4),
                              Row(children: [
                                Icon(
                                    entry.owner
                                        ? Icons.cloud_upload_outlined
                                        : Icons.lock_outline,
                                    size: 18),
                                const SizedBox(width: 8),
                                Expanded(
                                    child: Text(
                                        '${entry.owner ? 'Eigene Veröffentlichung' : 'Leseabonnement'} · '
                                        '${entry.revision == 0 ? 'Noch nicht veröffentlicht' : 'Revision ${entry.revision}'}')),
                              ]),
                              const SizedBox(height: 4),
                              Text(entry.origin),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      );
}

class _FullScreenTeamQr extends StatefulWidget {
  const _FullScreenTeamQr({required this.access, required this.write});

  final String access;
  final bool write;

  @override
  State<_FullScreenTeamQr> createState() => _FullScreenTeamQrState();
}

class _FullScreenTeamQrState extends State<_FullScreenTeamQr> {
  bool get _useImmersiveMode =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _setSystemUiMode(SystemUiMode mode) {
    unawaited(SystemChrome.setEnabledSystemUIMode(mode).catchError(
      (Object error, StackTrace stack) {
        FlutterError.reportError(FlutterErrorDetails(
          exception: error,
          stack: stack,
          context: ErrorDescription('beim Ändern der Vollbildansicht'),
        ));
      },
    ));
  }

  @override
  void initState() {
    super.initState();
    if (_useImmersiveMode) _setSystemUiMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    if (_useImmersiveMode) _setSystemUiMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          key: const ValueKey('team-access-qr-fullscreen-page'),
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Semantics(
              button: true,
              label: 'QR-Code-Vollbild schließen',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).pop(),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size =
                        math.min(constraints.maxWidth, constraints.maxHeight);
                    return Center(
                      child: SizedBox.square(
                        dimension: size,
                        child: QrImageView(
                          key: const ValueKey('team-access-qr-fullscreen'),
                          data: widget.access,
                          backgroundColor: Colors.white,
                          padding: EdgeInsets.all(size * 0.08),
                          semanticsLabel: widget.write
                              ? 'Vertraulicher Team-Schreibzugang als QR-Code'
                              : 'Team-Lesezugang als QR-Code',
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
}

class _TeamLinkDialog extends StatefulWidget {
  const _TeamLinkDialog(
      {required this.serverUrl,
      required this.qrReader,
      required this.onSubscribe});
  final String serverUrl;
  final TeamQrReader qrReader;
  final Future<void> Function(String id, String pin) onSubscribe;

  @override
  State<_TeamLinkDialog> createState() => _TeamLinkDialogState();
}

class _TeamLinkDialogState extends State<_TeamLinkDialog> {
  final _id = TextEditingController();
  final _pin = TextEditingController();
  bool _reading = false;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _readQr(bool fromImage) async {
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final encoded = await widget.qrReader(context, fromImage);
      if (encoded == null || !mounted) return;
      final access = TeamReadAccess.parse(encoded, serverUrl: widget.serverUrl);
      _id.text = access.id;
      _pin.text = access.pin;
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is FormatException
            ? error.message
            : 'QR-Code konnte nicht eingelesen werden.');
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _confirm() async {
    final id = _normalizeTeamInput(_id.text);
    final pin = _normalizeTeamInput(_pin.text);
    if (!RegExp(r'^(?:[a-f0-9]{16}|[a-f0-9]{32})$').hasMatch(id) ||
        !RegExp(r'^[0-9]{8}$').hasMatch(pin)) {
      setState(() => _error = 'Team-ID und achtstellige Lese-PIN prüfen.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onSubscribe(id, pin);
      if (mounted) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) {
          if (route.isCurrent) {
            Navigator.of(context).pop();
          } else {
            Navigator.of(context).removeRoute(route);
          }
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = _actionError(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_submitting,
      child: AlertDialog(
        title: const Text('Team abonnieren'),
        content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(
                    key: const ValueKey('read-team-qr'),
                    onPressed: _reading || _submitting
                        ? null
                        : () => _readQr(!TeamQrInput.supportsCamera),
                    icon: Icon(TeamQrInput.supportsCamera
                        ? Icons.qr_code_scanner
                        : Icons.image_outlined),
                    label: Text(TeamQrInput.supportsCamera
                        ? 'QR-Code scannen'
                        : 'QR-Bild einlesen'),
                  ),
                  if (TeamQrInput.supportsCamera)
                    IconButton(
                      tooltip: 'QR-Bild einlesen',
                      onPressed:
                          _reading || _submitting ? null : () => _readQr(true),
                      icon: const Icon(Icons.image_outlined),
                    ),
                ]),
                if (_reading || _submitting) const LinearProgressIndicator(),
                if (_error != null)
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error))),
                const SizedBox(height: 12),
                TextField(
                    key: const ValueKey('cloud-team-id'),
                    controller: _id,
                    enabled: !_reading && !_submitting,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Team-ID')),
                const SizedBox(height: 12),
                TextField(
                    key: const ValueKey('cloud-team-pin'),
                    controller: _pin,
                    enabled: !_reading && !_submitting,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Lese-PIN (8 Ziffern)')),
              ],
            ))),
        actions: [
          TextButton(
              onPressed: _submitting ? null : () => Navigator.pop(context),
              child: const Text('Abbrechen')),
          FilledButton(
              onPressed: _reading || _submitting ? null : _confirm,
              child: const Text('Abonnieren')),
        ],
      ));
}
