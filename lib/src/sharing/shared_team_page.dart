import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../analytics/match_stats_page.dart';
import 'team_publication.dart';
import 'team_sharing_repository.dart';

class SharedTeamPage extends StatelessWidget {
  const SharedTeamPage({super.key, required this.team});
  final CloudTeam team;

  @override
  Widget build(BuildContext context) {
    final payload = team.payload;
    final info = Map<String, dynamic>.from(payload['team'] as Map);
    final sections = <(String, List<Map<String, dynamic>>)>[
      ('Spieler', publicationRecords(info, 'players')),
      ('Trainer', publicationRecords(info, 'coaches')),
      (
        'Spiele und Statistiken',
        publicationRecords(payload['matchStats'], 'matches')
      ),
      ('Trainings', publicationRecords(payload['training'], 'sessions')),
      ('Trainingspläne', publicationRecords(payload['trainingPlans'], 'plans')),
      (
        'Übungen',
        publicationRecords(payload['trainingExercises'], 'exercises')
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(team.name), actions: const [
        Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Tooltip(
                message: 'Schreibgeschützter Teamstand',
                child: Icon(Icons.lock_outline))),
      ]),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Revision ${team.revision}',
              style: Theme.of(context).textTheme.labelLarge),
          if (team.updatedAt != null) Text('Stand: ${_date(team.updatedAt!)}'),
          const SizedBox(height: 12),
          _ReadOnlyFields(values: {
            for (final entry in info.entries)
              if (!['players', 'coaches'].contains(entry.key))
                entry.key: entry.value,
          }),
          for (final section in sections) ...[
            const Divider(height: 32),
            Text('${section.$1} (${section.$2.length})',
                style: Theme.of(context).textTheme.titleMedium),
            for (final record in section.$2)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(_title(record, section.$1)),
                childrenPadding: const EdgeInsets.only(left: 12, bottom: 12),
                children: [
                  if (section.$1 == 'Spiele und Statistiken')
                    _ReadOnlyMatchSummary(match: MatchGame.fromJson(record)),
                  _ReadOnlyFields(values: record),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

class _ReadOnlyMatchSummary extends StatelessWidget {
  const _ReadOnlyMatchSummary({required this.match});
  final MatchGame match;

  @override
  Widget build(BuildContext context) {
    final sets = computeMatchSetResults(match);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          'Sätze: ${sets.where((set) => set.isFinished && set.us > set.opponent).length}'
          ':${sets.where((set) => set.isFinished && set.opponent > set.us).length}',
          style: Theme.of(context).textTheme.titleMedium),
      if (sets.isNotEmpty)
        Text(sets.map((set) => '${set.us}:${set.opponent}').join(' · ')),
      if (match.players.isNotEmpty)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(columns: const [
            DataColumn(label: Text('Spieler')),
            DataColumn(label: Text('Punkte'), numeric: true),
            DataColumn(label: Text('Fehler'), numeric: true),
          ], rows: [
            for (final player in match.players)
              DataRow(cells: [
                DataCell(Text(player.name)),
                DataCell(Text(
                    '${match.events.where((event) => event.playerId == player.id && event.kind == 'point').length}')),
                DataCell(Text(
                    '${match.events.where((event) => event.playerId == player.id && event.kind == 'error').length}')),
              ])
          ]),
        ),
      const SizedBox(height: 12),
    ]);
  }
}

String _date(String value) {
  final parsed = DateTime.tryParse(value)?.toLocal();
  if (parsed == null) return value;
  return '${parsed.day.toString().padLeft(2, '0')}.${parsed.month.toString().padLeft(2, '0')}.${parsed.year} '
      '${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
}

String _title(Map<String, dynamic> record, String fallback) {
  for (final key in ['name', 'title', 'opponentTeam', 'playerName', 'kind']) {
    if (record[key] is String && (record[key] as String).isNotEmpty) {
      final name = record[key] as String;
      return key == 'opponentTeam' ? 'Gegen $name' : name;
    }
  }
  return fallback;
}

class _ReadOnlyFields extends StatelessWidget {
  const _ReadOnlyFields({required this.values});
  final Map<String, dynamic> values;

  static const _hidden = {
    'id',
    'personId',
    'memberNumber',
    'teamId',
    'teamIds',
    'sourceTeamId',
    'sourcePlayerId',
    'trainingPlanId',
    'trainingPlanIds',
    'attendanceRosterInitialized',
    'attendancePlayerRoster',
  };
  static const _labels = {
    'name': 'Name',
    'displayName': 'Anzeigename',
    'number': 'Nummer',
    'position': 'Position',
    'profile': 'Profil',
    'league': 'Liga',
    'logoBase64': 'Teamlogo',
    'birthDateMillis': 'Geburtsdatum',
    'location': 'Ort',
    'opponentTeam': 'Gegner',
    'matchDateTimeMillis': 'Spieltermin',
    'createdAtMillis': 'Erstellt',
    'dateMillis': 'Datum',
    'matchTag': 'Spieltag',
    'matchType': 'Spielart',
    'matchReport': 'Spielbericht',
    'coaches': 'Trainer',
    'players': 'Spieler',
    'events': 'Verlauf',
    'rotationSetup': 'Aufstellung',
    'rotationState': 'Rotation',
    'rotationIsOnLeft': 'Eigenes Team links',
    'stopwatchElapsedMillis': 'Spielzeit (Millisekunden)',
    'stopwatchRunning': 'Uhr läuft',
    'stopwatchStartedAtMillis': 'Uhr gestartet',
    'kind': 'Aktion',
    'category': 'Kategorie',
    'occurredAtMillis': 'Zeitpunkt',
    'playerName': 'Spieler',
    'playerNumber': 'Nummer',
    'description': 'Beschreibung',
    'duration': 'Dauer',
    'exercises': 'Übungen',
    'attendance': 'Teilnahme',
    'comments': 'Kommentare',
    'guests': 'Gäste',
    'title': 'Titel',
    'notes': 'Notizen',
    'tactics': 'Taktik',
    'tacticsBoard': 'Taktiktafel',
    'primaryColorValue': 'Primärfarbe',
    'secondaryColorValue': 'Sekundärfarbe',
  };

  String label(String key) =>
      _labels[key] ??
      key.replaceAllMapped(
          RegExp(r'([a-z])([A-Z])'), (match) => '${match[1]} ${match[2]}');

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final entry in values.entries)
            if (!_hidden.contains(entry.key) &&
                entry.value != null &&
                entry.value != '')
              _field(context, entry.key, entry.value),
        ],
      );

  Widget _field(BuildContext context, String key, Object? value) {
    if (key.toLowerCase().contains('base64') && value is String) {
      try {
        final bytes = base64Decode(value);
        return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: SizedBox(
                height: 120,
                child: Image.memory(bytes,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.broken_image_outlined))));
      } on FormatException {
        return const SizedBox.shrink();
      }
    }
    if (value is List) {
      if (value.isEmpty) return const SizedBox.shrink();
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('${label(key)} (${value.length})'),
        children: [
          for (final item in value)
            Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 8),
                child: item is Map
                    ? _ReadOnlyFields(values: Map<String, dynamic>.from(item))
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: SelectableText('$item')))
        ],
      );
    }
    if (value is Map) {
      if (value.isEmpty) return const SizedBox.shrink();
      return ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(label(key)),
          children: [
            Padding(
                padding: const EdgeInsets.only(left: 12),
                child:
                    _ReadOnlyFields(values: Map<String, dynamic>.from(value)))
          ]);
    }
    final text = key.endsWith('Millis') &&
            value is num &&
            key != 'stopwatchElapsedMillis'
        ? _date(DateTime.fromMillisecondsSinceEpoch(value.toInt())
            .toIso8601String())
        : value is bool
            ? (value ? 'Ja' : 'Nein')
            : '$value';
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label(key), style: Theme.of(context).textTheme.labelMedium),
            SelectableText(text)
          ],
        ));
  }
}
