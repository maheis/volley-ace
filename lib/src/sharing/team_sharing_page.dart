import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sembast/sembast.dart';

import '../settings/settings_repository.dart';
import '../settings/server_connection_client.dart';
import '../teams/teams_page.dart';
import 'shared_team_page.dart';
import 'team_sharing_repository.dart';

class TeamSharingPage extends StatefulWidget {
  const TeamSharingPage(
      {super.key, required this.database, this.initialTeamId, this.repository});
  final Database database;
  final int? initialTeamId;
  final TeamSharingRepository? repository;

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
        setState(() => _error = switch (error) {
              ServerRequestException() => error.message,
              FormatException() => error.message,
              _ =>
                'Aktion fehlgeschlagen. Verbindung und sicheren Gerätespeicher prüfen.',
            });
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

  Future<void> _subscribe() async {
    final id = TextEditingController();
    final pin = TextEditingController();
    final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Team abonnieren'),
              content: SizedBox(
                  width: 400,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        key: const ValueKey('cloud-team-id'),
                        controller: id,
                        autocorrect: false,
                        decoration:
                            const InputDecoration(labelText: 'Team-ID')),
                    const SizedBox(height: 12),
                    TextField(
                        key: const ValueKey('cloud-team-pin'),
                        controller: pin,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Lese-PIN (8 Ziffern)')),
                  ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Abbrechen')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Abonnieren')),
              ],
            ));
    final teamID = id.text.trim();
    final readPIN = pin.text.trim();
    if (accepted == true && mounted) {
      await _perform(() async {
        await _repository!.subscribe(teamID, readPIN);
      });
    }
    id.dispose();
    pin.dispose();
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
                        if (write)
                          SelectableText(access)
                        else ...[
                          const Text('Team-ID'),
                          Row(children: [
                            Expanded(
                                child: SelectableText(fields['id'] as String,
                                    key: const ValueKey('team-access-id'))),
                            IconButton(
                                tooltip: 'Team-ID kopieren',
                                icon: const Icon(Icons.copy_outlined),
                                onPressed: () => Clipboard.setData(
                                    ClipboardData(
                                        text: fields['id'] as String))),
                          ]),
                          const SizedBox(height: 12),
                          const Text('Lese-PIN'),
                          Row(children: [
                            Expanded(
                                child: SelectableText(
                                    fields['readPin'] as String,
                                    key: const ValueKey(
                                        'team-access-read-pin'))),
                            IconButton(
                                tooltip: 'Lese-PIN kopieren',
                                icon: const Icon(Icons.copy_outlined),
                                onPressed: () => Clipboard.setData(
                                    ClipboardData(
                                        text: fields['readPin'] as String))),
                          ]),
                          const SizedBox(height: 16),
                          Center(
                              child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 260),
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: QrImageView(
                                key: const ValueKey('team-access-qr'),
                                data: access,
                                backgroundColor: Colors.white,
                                padding: const EdgeInsets.all(20),
                                semanticsLabel: 'Team-Lesezugang als QR-Code',
                              ),
                            ),
                          )),
                        ],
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
          await _repository!.refresh(entry);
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
                  if (_teams.isNotEmpty)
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
                    ListTile(
                      leading: Icon(entry.owner
                          ? Icons.cloud_upload_outlined
                          : Icons.lock_outline),
                      title: Text(entry.name),
                      subtitle: Text(
                          '${entry.owner ? 'Eigene Veröffentlichung' : 'Leseabonnement'} · '
                          '${entry.revision == 0 ? 'Noch nicht veröffentlicht' : 'Revision ${entry.revision}'}\n${entry.origin}'),
                      isThreeLine: true,
                      onTap: _busy
                          ? null
                          : () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                  builder: (_) => SharedTeamPage(team: entry))),
                      trailing: PopupMenuButton<String>(
                        enabled: !_busy,
                        tooltip: 'Team-Aktionen',
                        onSelected: (action) => _menu(entry, action),
                        itemBuilder: (_) => [
                          if (entry.revision > 0)
                            const PopupMenuItem(
                                value: 'refresh', child: Text('Aktualisieren')),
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
                    ),
                ],
              ),
      );
}
