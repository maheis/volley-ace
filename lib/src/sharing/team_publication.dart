import '../backup/app_backup_service.dart';
import '../teams/teams_page.dart';
import 'package:sembast/sembast.dart';

List<Map<String, dynamic>> publicationRecords(Object? value, String key) {
  final list = value is Map ? value[key] : null;
  return list is List
      ? list
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList()
      : [];
}

class TeamPublication {
  static const allowedKeys = {
    'type',
    'formatVersion',
    'exportedAt',
    'teamId',
    'team',
    'teams',
    'people',
    'matchStats',
    'training',
    'trainingPlans',
    'trainingExercises',
  };

  static Future<Map<String, dynamic>> build(
      Database database, Team team) async {
    final bundle = await AppBackupService.buildTeamBundle(database, team);
    return fromBundle(bundle);
  }

  static Map<String, dynamic> fromBundle(Map<String, dynamic> bundle) {
    final team = bundle['team'];
    if (team is! Map || team['id'] is! int) {
      throw const FormatException('Das Paket enthält kein gültiges Team.');
    }
    final id = team['id'];
    for (final session in publicationRecords(bundle['training'], 'sessions')) {
      final ids = session['teamIds'];
      if ((ids is List && ids.any((value) => value != id)) ||
          (session['teamId'] != null && session['teamId'] != id)) {
        throw const FormatException(
          'Gemeinsame Trainings mehrerer Teams müssen vor dem Veröffentlichen '
          'als getrennte teambezogene Einheiten vorliegen. Es wurden keine Daten hochgeladen.',
        );
      }
    }
    for (final match in publicationRecords(bundle['matchStats'], 'matches')) {
      if (match['teamId'] != id) {
        throw const FormatException(
          'Ein zugehöriges Spiel ist dem Team nicht eindeutig zugeordnet. '
          'Bitte zuerst die Teamzuordnung des Spiels korrigieren.',
        );
      }
    }
    final personIds = <Object?>{
      for (final member in [
        ...publicationRecords(team, 'players'),
        ...publicationRecords(team, 'coaches')
      ])
        if (member['personId'] != null) member['personId'],
    };
    final result = <String, dynamic>{
      for (final key in allowedKeys)
        if (bundle.containsKey(key)) key: bundle[key],
      'type': 'team-publication',
      'formatVersion': 1,
      'teams': [Map<String, dynamic>.from(team)],
      'people': {
        'people': publicationRecords(bundle['people'], 'people')
            .where((person) => personIds.contains(person['id']))
            .map((person) => person..remove('registrationId'))
            .toList()
      },
    };
    validate(result);
    return result;
  }

  static void validate(Map<String, dynamic> payload) {
    if (payload['type'] != 'team-publication' ||
        payload['formatVersion'] != 1 ||
        payload.keys.any((key) => !allowedKeys.contains(key)) ||
        payload['team'] is! Map) {
      throw const FormatException('Nicht unterstütztes Teamformat.');
    }
    final team = payload['team'] as Map;
    if (team['id'] is! int ||
        team['name'] is! String ||
        payload['teams'] is! List ||
        (payload['teams'] as List).length != 1) {
      throw const FormatException('Ungültiger Teamstand.');
    }
  }
}
