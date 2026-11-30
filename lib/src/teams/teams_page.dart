import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:sembast/sembast.dart';

import '../analytics/match_stats_page.dart';
import '../backup/app_backup_service.dart';
import '../scoreboard/rotation_state.dart';
import '../theme/app_palette.dart';
import 'players_page.dart';

class LocalPerson {
  const LocalPerson({
    required this.id,
    required this.memberNumber,
    required this.name,
    this.displayName,
    this.birthDate,
    this.isPlayer = false,
    this.isCoach = false,
  });

  final int id;
  final int memberNumber;
  final String name;
  final String? displayName;
  final DateTime? birthDate;
  final bool isPlayer;
  final bool isCoach;

  String get visibleName =>
      displayName?.trim().isNotEmpty == true ? displayName!.trim() : name;

  LocalPerson copyWith({
    String? name,
    String? displayName,
    bool clearDisplayName = false,
    DateTime? birthDate,
    bool clearBirthDate = false,
    bool? isPlayer,
    bool? isCoach,
  }) =>
      LocalPerson(
        id: id,
        memberNumber: memberNumber,
        name: name ?? this.name,
        displayName: clearDisplayName ? null : displayName ?? this.displayName,
        birthDate: clearBirthDate ? null : birthDate ?? this.birthDate,
        isPlayer: isPlayer ?? this.isPlayer,
        isCoach: isCoach ?? this.isCoach,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'memberNumber': memberNumber,
        'name': name,
        'displayName': displayName,
        'birthDateMillis': birthDate?.millisecondsSinceEpoch,
        'isPlayer': isPlayer,
        'isCoach': isCoach,
      };

  static LocalPerson fromJson(Map<String, dynamic> data) => LocalPerson(
        id: data['id'] is num ? (data['id'] as num).toInt() : 0,
        memberNumber: data['memberNumber'] is num
            ? (data['memberNumber'] as num).toInt()
            : 0,
        name: data['name'] is String ? data['name'] as String : '',
        displayName: data['displayName'] is String
            ? data['displayName'] as String
            : null,
        birthDate: data['birthDateMillis'] is num
            ? DateTime.fromMillisecondsSinceEpoch(
                (data['birthDateMillis'] as num).toInt())
            : null,
        isPlayer: data['isPlayer'] == true,
        isCoach: data['isCoach'] == true,
      );
}

class PeopleRepository {
  PeopleRepository(Database database) : _database = database;

  static const String _recordKey = 'all';
  static final StoreRef<String, Map<String, dynamic>> _store =
      StoreRef<String, Map<String, dynamic>>('people');

  final Database _database;

  Future<List<LocalPerson>> load({DatabaseClient? client}) async {
    final data = await _store.record(_recordKey).get(client ?? _database);
    final stored = data?['people'];
    return stored is List
        ? stored
            .whereType<Map>()
            .map(
                (item) => LocalPerson.fromJson(Map<String, dynamic>.from(item)))
            .toList()
        : <LocalPerson>[];
  }

  Future<void> save(List<LocalPerson> people, {DatabaseClient? client}) =>
      _store.record(_recordKey).put(
        client ?? _database,
        <String, dynamic>{
          'people': people.map((person) => person.toJson()).toList(),
        },
      );

  Future<({List<LocalPerson> people, List<Team> teams})> loadDirectory() =>
      _database.transaction((transaction) async {
        final people = await load(client: transaction);
        final repository = TeamsRepository(_database);
        final teams = await repository.load(client: transaction);
        final previousPeople =
            jsonEncode(people.map((person) => person.toJson()).toList());
        final previousTeams =
            jsonEncode(teams.map((team) => team.toJson()).toList());
        var nextId = people.fold<int>(
                0,
                (maximum, person) =>
                    person.id > maximum ? person.id : maximum) +
            1;
        var nextNumber = people.fold<int>(
                0,
                (maximum, person) => person.memberNumber > maximum
                    ? person.memberNumber
                    : maximum) +
            1;

        LocalPerson resolve(int? personId, String name, DateTime? birthDate,
            {required bool isPlayer, required bool isCoach}) {
          var person =
              people.where((entry) => entry.id == personId).firstOrNull;
          if (personId == null) {
            person = people
                .where((entry) =>
                    entry.name.trim().toLowerCase() ==
                        name.trim().toLowerCase() ||
                    entry.visibleName.trim().toLowerCase() ==
                        name.trim().toLowerCase())
                .firstOrNull;
          }
          if (person == null) {
            final id = personId ?? nextId++;
            if (id >= nextId) nextId = id + 1;
            person = LocalPerson(
                id: id,
                memberNumber: nextNumber++,
                name: name,
                birthDate: birthDate,
                isPlayer: isPlayer,
                isCoach: isCoach);
            people.add(person);
          } else {
            person = person.copyWith(
                birthDate: person.birthDate ?? birthDate,
                isPlayer: person.isPlayer || isPlayer,
                isCoach: person.isCoach || isCoach);
            people[people.indexWhere((entry) => entry.id == person!.id)] =
                person;
          }
          return person;
        }

        final linked = teams
            .map((team) => team.copyWith(
                  players: team.players.map((player) {
                    final person = resolve(
                      player.personId,
                      player.name,
                      player.birthDate,
                      isPlayer: true,
                      isCoach: false,
                    );
                    return player.copyWith(
                        personId: person.id,
                        memberNumber: person.memberNumber,
                        name: person.visibleName,
                        birthDate: person.birthDate,
                        clearBirthDate: person.birthDate == null);
                  }).toList(),
                  coaches: team.coaches.map((coach) {
                    final person = resolve(
                      coach.personId,
                      coach.name,
                      coach.birthDate,
                      isPlayer: false,
                      isCoach: true,
                    );
                    return coach.copyWith(
                        personId: person.id,
                        memberNumber: person.memberNumber,
                        name: person.visibleName,
                        birthDate: person.birthDate,
                        clearBirthDate: person.birthDate == null);
                  }).toList(),
                ))
            .toList();
        if (previousPeople !=
            jsonEncode(people.map((person) => person.toJson()).toList())) {
          await save(people, client: transaction);
        }
        if (previousTeams !=
            jsonEncode(linked.map((team) => team.toJson()).toList())) {
          await repository.save(linked, client: transaction);
        }
        return (people: people, teams: linked);
      });

  Future<LocalPerson> savePlayer(LocalPerson person) =>
      savePerson(person.copyWith(isPlayer: true));

  Future<LocalPerson> saveCoach(LocalPerson person) =>
      savePerson(person.copyWith(isCoach: true));

  Future<LocalPerson> savePerson(LocalPerson person) =>
      _database.transaction((transaction) async {
        final people = await load(client: transaction);
        final repository = TeamsRepository(_database);
        final teams = await repository.load(client: transaction);
        final previousPerson =
            people.where((entry) => entry.id == person.id).firstOrNull;
        if (person.name.trim().isEmpty) {
          throw ArgumentError('Ein Personenname ist erforderlich.');
        }
        final saved = person.id == 0
            ? LocalPerson(
                id: people.fold<int>(
                        0,
                        (maximum, entry) =>
                            entry.id > maximum ? entry.id : maximum) +
                    1,
                memberNumber: people.fold<int>(
                        0,
                        (maximum, entry) => entry.memberNumber > maximum
                            ? entry.memberNumber
                            : maximum) +
                    1,
                name: person.name.trim(),
                displayName: person.displayName?.trim().isNotEmpty == true
                    ? person.displayName!.trim()
                    : null,
                birthDate: person.birthDate,
                isPlayer: person.isPlayer,
                isCoach: person.isCoach)
            : person.copyWith(
                name: person.name.trim(),
                displayName: person.displayName?.trim().isNotEmpty == true
                    ? person.displayName!.trim()
                    : null,
              );
        final index = people.indexWhere((entry) => entry.id == saved.id);
        if (index == -1) {
          people.add(saved);
        } else {
          people[index] = saved;
        }
        await save(people, client: transaction);
        final linkedTeams = teams
            .map((team) => team.copyWith(
                  players: team.players
                      .map((player) => player.personId == saved.id
                          ? player.copyWith(
                              name: saved.visibleName,
                              birthDate: saved.birthDate,
                              clearBirthDate: saved.birthDate == null)
                          : player)
                      .toList(),
                  coaches: team.coaches
                      .map((coach) => coach.personId == saved.id
                          ? coach.copyWith(
                              name: saved.visibleName,
                              birthDate: saved.birthDate,
                              clearBirthDate: saved.birthDate == null)
                          : coach)
                      .toList(),
                ))
            .toList();
        await repository.save(linkedTeams, client: transaction);
        await _syncDisplayNameReferences(
          transaction,
          person: saved,
          previousTeams: teams,
          previousNames: {
            person.name,
            if (previousPerson != null) ...[
              previousPerson.name,
              previousPerson.visibleName,
            ],
          },
        );
        return saved;
      });
}

Future<void> _syncDisplayNameReferences(
  DatabaseClient transaction, {
  required LocalPerson person,
  required List<Team> previousTeams,
  required Set<String> previousNames,
}) async {
  final linkedTeams = previousTeams.where((team) =>
      team.players.any((player) => player.personId == person.id) ||
      team.coaches.any((coach) => coach.personId == person.id));
  if (linkedTeams.isEmpty) return;

  final matchStore = StoreRef<String, Map<String, dynamic>>('analytics');
  final matchRecord = matchStore.record('match_stats');
  final matchData = await matchRecord.get(transaction);
  if (matchData != null) {
    final state = MatchStatsState.fromJson(matchData);
    final matches = state.matches.map((match) {
      final matchTeamIds = <int>{
        if (match.teamId != null) match.teamId!,
        ...match.players.map((player) => player.sourceTeamId).whereType<int>(),
      };
      final team = linkedTeams
          .where((team) => matchTeamIds.contains(team.id))
          .firstOrNull;
      if (team == null) return match;

      final renamedPlayers = <int, ({String oldName, String newName})>{};
      for (final player in match.players) {
        final teamPlayer = team.players.where((candidate) {
          if (candidate.personId != person.id) return false;
          if (player.teamPlayerId != null) {
            return player.teamPlayerId == candidate.id &&
                (player.sourceTeamId == null || player.sourceTeamId == team.id);
          }
          return player.name.trim().toLowerCase() ==
                  candidate.name.trim().toLowerCase() &&
              player.number == (candidate.number ?? 0);
        }).firstOrNull;
        if (teamPlayer != null) {
          renamedPlayers[player.id] = (
            oldName: player.name,
            newName: person.visibleName,
          );
        }
      }

      final renamedCoaches = <int, ({String oldName, String newName})>{};
      for (final coach in match.coaches) {
        final teamCoach = team.coaches.where((candidate) {
          if (candidate.personId != person.id) return false;
          return candidate.id == coach.id ||
              coach.name.trim().toLowerCase() ==
                  candidate.name.trim().toLowerCase();
        }).firstOrNull;
        if (teamCoach != null) {
          renamedCoaches[coach.id] = (
            oldName: coach.name,
            newName: person.visibleName,
          );
        }
      }
      if (renamedPlayers.isEmpty && renamedCoaches.isEmpty) return match;

      final updatedPlayers = match.players
          .map((player) => renamedPlayers.containsKey(player.id)
              ? player.copyWith(name: renamedPlayers[player.id]!.newName)
              : player)
          .toList();
      final updatedCoaches = match.coaches
          .map((coach) => renamedCoaches.containsKey(coach.id)
              ? MatchCoach(
                  id: coach.id, name: renamedCoaches[coach.id]!.newName)
              : coach)
          .toList();
      final updatedEvents = match.events.map((event) {
        final updatedEventName = event.playerName.split(',').map((name) {
          final normalized = name.trim().toLowerCase();
          for (final change in renamedPlayers.values) {
            if (change.oldName.trim().toLowerCase() == normalized) {
              return change.newName;
            }
          }
          return name.trim();
        }).join(', ');
        final replacement = event.replacedPlayerId == null
            ? null
            : renamedPlayers[event.replacedPlayerId];
        return event.copyWith(
          playerName: updatedEventName,
          replacedPlayerName: replacement?.newName,
        );
      }).toList();
      ScoreboardRotationState? updateRotation() {
        final rotation = match.rotationSetup;
        if (rotation == null) return null;

        RotationTeamState updateTeam(RotationTeamState state) {
          if (state.sourceTeamId != team.id) return state;
          return state.copyWith(
            players: state.players.map((rotationPlayer) {
              final member = team.players.where((candidate) {
                if (candidate.personId != person.id) return false;
                final idMatches = rotationPlayer.id == '${candidate.id}' ||
                    rotationPlayer.id == 'match-${candidate.id}';
                return idMatches ||
                    (rotationPlayer.name.trim().toLowerCase() ==
                            candidate.name.trim().toLowerCase() &&
                        rotationPlayer.number == candidate.number);
              }).firstOrNull;
              return member == null
                  ? rotationPlayer
                  : RotationPlayer(
                      id: rotationPlayer.id,
                      name: person.visibleName,
                      number: rotationPlayer.number,
                    );
            }).toList(),
          );
        }

        return rotation.copyWith(
          left: updateTeam(rotation.left),
          right: updateTeam(rotation.right),
        );
      }

      return match.copyWith(
        players: updatedPlayers,
        coaches: updatedCoaches,
        events: updatedEvents,
        rotationSetup: updateRotation(),
      );
    }).toList();
    await matchRecord.put(
        transaction, MatchStatsState(matches: matches).toJson());
  }

  final trainingStore = StoreRef<String, Map<String, dynamic>>('training');
  final sessionsRecord = trainingStore.record('sessions');
  final trainingData = await sessionsRecord.get(transaction);
  final storedSessions = trainingData?['sessions'];
  if (storedSessions is List) {
    final linkedTeamIds = linkedTeams.map((team) => team.id).toSet();
    final sessions = storedSessions.whereType<Map>().map((rawSession) {
      final session = Map<String, dynamic>.from(rawSession);
      final rawTeamIds = session['teamIds'];
      final teamIds = rawTeamIds is List
          ? rawTeamIds.whereType<num>().map((id) => id.toInt()).toSet()
          : session['teamId'] is num
              ? <int>{(session['teamId'] as num).toInt()}
              : <int>{};
      if (teamIds.intersection(linkedTeamIds).isNotEmpty &&
          session['guests'] is List) {
        session['guests'] = (session['guests'] as List)
            .map((guest) =>
                previousNames.contains(guest) ? person.visibleName : guest)
            .toList();
      }
      return session;
    }).toList();
    await sessionsRecord.put(transaction, <String, dynamic>{
      ...trainingData!,
      'sessions': sessions,
    });
  }

  Map<String, dynamic>? updateScoreboardState(dynamic rawState) {
    if (rawState is! Map) return null;
    final state = Map<String, dynamic>.from(rawState);
    final rawRotation = state['rotationState'];
    if (rawRotation is! Map) return state;
    final rotation = Map<String, dynamic>.from(rawRotation);
    for (final side in ['left', 'right']) {
      final rawTeamState = rotation[side];
      if (rawTeamState is! Map) continue;
      final teamState = Map<String, dynamic>.from(rawTeamState);
      final sourceTeamId = teamState['sourceTeamId'];
      final sourceTeam = sourceTeamId is num
          ? linkedTeams
              .where((team) => team.id == sourceTeamId.toInt())
              .firstOrNull
          : null;
      if (sourceTeam == null || teamState['players'] is! List) {
        continue;
      }
      teamState['players'] = (teamState['players'] as List).map((rawPlayer) {
        if (rawPlayer is! Map) return rawPlayer;
        final rotationPlayer = Map<String, dynamic>.from(rawPlayer);
        final name = rotationPlayer['name'];
        final number = rotationPlayer['number'];
        final isLinkedPerson = sourceTeam.players.any((player) =>
            player.personId == person.id &&
            name is String &&
            (name == player.name || previousNames.contains(name)) &&
            (number == null || number == player.number));
        if (isLinkedPerson) rotationPlayer['name'] = person.visibleName;
        return rotationPlayer;
      }).toList();
      rotation[side] = teamState;
    }
    state['rotationState'] = rotation;
    return state;
  }

  final scoreboardStore = StoreRef<String, Map<String, dynamic>>('scoreboard');
  final currentStateRecord = scoreboardStore.record('current');
  final currentState = await currentStateRecord.get(transaction);
  if (currentState != null) {
    final updated = updateScoreboardState(currentState);
    if (updated != null) await currentStateRecord.put(transaction, updated);
  }
  final snapshotsRecord = scoreboardStore.record('snapshots');
  final snapshotData = await snapshotsRecord.get(transaction);
  final snapshots = snapshotData?['items'];
  if (snapshots is List) {
    final updatedSnapshots = snapshots.map((rawSnapshot) {
      if (rawSnapshot is! Map || rawSnapshot['state'] is! Map) {
        return rawSnapshot;
      }
      return <String, dynamic>{
        ...Map<String, dynamic>.from(rawSnapshot),
        'state': updateScoreboardState(rawSnapshot['state']),
      };
    }).toList();
    await snapshotsRecord.put(transaction, <String, dynamic>{
      ...?snapshotData,
      'items': updatedSnapshots,
    });
  }
}

extension PlayerTeamLinks on PeopleRepository {
  Future<void> linkPlayer(int personId, int teamId) =>
      linkPerson(personId, teamId);

  Future<void> linkPerson(int personId, int teamId) =>
      _database.transaction((transaction) async {
        final people = await load(client: transaction);
        final person = people.firstWhere((person) => person.id == personId);
        final repository = TeamsRepository(_database);
        final teams = await repository.load(client: transaction);
        final index = teams.indexWhere((team) => team.id == teamId);
        if (index == -1) throw StateError('Mannschaft nicht mehr vorhanden.');
        final team = teams[index];
        var players = team.players;
        var coaches = team.coaches;
        if (person.isPlayer &&
            !players.any((player) => player.personId == personId)) {
          final nextId = players.fold<int>(
                  0,
                  (maximum, player) =>
                      player.id > maximum ? player.id : maximum) +
              1;
          players = [
            ...players,
            TeamPlayer(
              id: nextId,
              name: person.visibleName,
              number: null,
              birthDate: person.birthDate,
              position: '',
              profile: '',
              personId: person.id,
              memberNumber: person.memberNumber,
            ),
          ];
        }
        if (person.isCoach &&
            !coaches.any((coach) => coach.personId == personId)) {
          final nextId = coaches.fold<int>(0,
                  (maximum, coach) => coach.id > maximum ? coach.id : maximum) +
              1;
          coaches = [
            ...coaches,
            TeamCoach(
              id: nextId,
              name: person.visibleName,
              profile: '',
              birthDate: person.birthDate,
              position: '',
              personId: person.id,
              memberNumber: person.memberNumber,
            ),
          ];
        }
        teams[index] = team.copyWith(players: players, coaches: coaches);
        await repository.save(teams, client: transaction);
      });
}

class TeamPlayer {
  const TeamPlayer({
    required this.id,
    required this.name,
    required this.number,
    required this.birthDate,
    required this.position,
    required this.profile,
    this.personId,
    this.memberNumber,
  });

  final int id;
  final String name;
  final int? number;
  final DateTime? birthDate;
  final String position;
  final String profile;
  final int? personId;
  final int? memberNumber;

  TeamPlayer copyWith({
    String? name,
    int? number,
    bool clearNumber = false,
    DateTime? birthDate,
    bool clearBirthDate = false,
    String? position,
    String? profile,
    int? personId,
    int? memberNumber,
  }) =>
      TeamPlayer(
        id: id,
        name: name ?? this.name,
        number: clearNumber ? null : (number ?? this.number),
        birthDate: clearBirthDate ? null : (birthDate ?? this.birthDate),
        position: position ?? this.position,
        profile: profile ?? this.profile,
        personId: personId ?? this.personId,
        memberNumber: memberNumber ?? this.memberNumber,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'number': number,
        'birthDateMillis': birthDate?.millisecondsSinceEpoch,
        'position': position,
        'profile': profile,
        'personId': personId,
        'memberNumber': memberNumber,
      };

  static TeamPlayer fromJson(Map<String, dynamic> data) {
    final birthDateMillis = data['birthDateMillis'];
    return TeamPlayer(
      id: data['id'] is num ? (data['id'] as num).toInt() : 0,
      name: data['name'] is String ? data['name'] as String : '',
      number: data['number'] is num ? (data['number'] as num).toInt() : null,
      birthDate: birthDateMillis is num
          ? DateTime.fromMillisecondsSinceEpoch(birthDateMillis.toInt())
          : null,
      position: data['position'] is String ? data['position'] as String : '',
      profile: data['profile'] is String ? data['profile'] as String : '',
      personId:
          data['personId'] is num ? (data['personId'] as num).toInt() : null,
      memberNumber: data['memberNumber'] is num
          ? (data['memberNumber'] as num).toInt()
          : null,
    );
  }
}

class TeamCoach {
  const TeamCoach({
    required this.id,
    required this.name,
    required this.profile,
    required this.birthDate,
    required this.position,
    this.personId,
    this.memberNumber,
  });

  final int id;
  final String name;
  final String profile;
  final DateTime? birthDate;
  final String position;
  final int? personId;
  final int? memberNumber;

  TeamCoach copyWith({
    String? name,
    String? profile,
    DateTime? birthDate,
    bool clearBirthDate = false,
    String? position,
    int? personId,
    int? memberNumber,
  }) =>
      TeamCoach(
        id: id,
        name: name ?? this.name,
        profile: profile ?? this.profile,
        birthDate: clearBirthDate ? null : (birthDate ?? this.birthDate),
        position: position ?? this.position,
        personId: personId ?? this.personId,
        memberNumber: memberNumber ?? this.memberNumber,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'profile': profile,
        'birthDateMillis': birthDate?.millisecondsSinceEpoch,
        'position': position,
        'personId': personId,
        'memberNumber': memberNumber,
      };

  static TeamCoach fromJson(Map<String, dynamic> data) {
    final birthDateMillis = data['birthDateMillis'];
    return TeamCoach(
      id: data['id'] is num ? (data['id'] as num).toInt() : 0,
      name: data['name'] is String ? data['name'] as String : '',
      profile: data['profile'] is String ? data['profile'] as String : '',
      birthDate: birthDateMillis is num
          ? DateTime.fromMillisecondsSinceEpoch(birthDateMillis.toInt())
          : null,
      position: data['position'] is String ? data['position'] as String : '',
      personId:
          data['personId'] is num ? (data['personId'] as num).toInt() : null,
      memberNumber: data['memberNumber'] is num
          ? (data['memberNumber'] as num).toInt()
          : null,
    );
  }
}

class Team {
  const Team({
    required this.id,
    required this.name,
    required this.players,
    required this.coaches,
    this.logoBase64 = '',
    this.primaryColorValue,
    this.secondaryColorValue,
    this.league = '',
    this.profile = '',
  });

  final int id;
  final String name;
  final List<TeamPlayer> players;
  final List<TeamCoach> coaches;
  final String logoBase64;
  final int? primaryColorValue;
  final int? secondaryColorValue;
  final String league;
  final String profile;

  Team copyWith({
    String? name,
    List<TeamPlayer>? players,
    List<TeamCoach>? coaches,
    String? logoBase64,
    int? primaryColorValue,
    int? secondaryColorValue,
    String? league,
    String? profile,
  }) =>
      Team(
        id: id,
        name: name ?? this.name,
        players: players ?? this.players,
        coaches: coaches ?? this.coaches,
        logoBase64: logoBase64 ?? this.logoBase64,
        primaryColorValue: primaryColorValue ?? this.primaryColorValue,
        secondaryColorValue: secondaryColorValue ?? this.secondaryColorValue,
        league: league ?? this.league,
        profile: profile ?? this.profile,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'players': players.map((player) => player.toJson()).toList(),
        'coaches': coaches.map((coach) => coach.toJson()).toList(),
        'logoBase64': logoBase64,
        'primaryColorValue': primaryColorValue,
        'secondaryColorValue': secondaryColorValue,
        'league': league,
        'profile': profile,
      };

  static Team fromJson(Map<String, dynamic> data) {
    List<T> readItems<T>(String key, T Function(Map<String, dynamic>) read) {
      final value = data[key];
      return value is List
          ? value
              .whereType<Map>()
              .map((item) => read(Map<String, dynamic>.from(item)))
              .toList()
          : <T>[];
    }

    return Team(
      id: data['id'] is num ? (data['id'] as num).toInt() : 0,
      name: data['name'] is String ? data['name'] as String : '',
      players: readItems('players', TeamPlayer.fromJson),
      coaches: readItems('coaches', TeamCoach.fromJson),
      logoBase64:
          data['logoBase64'] is String ? data['logoBase64'] as String : '',
      primaryColorValue: data['primaryColorValue'] is num
          ? (data['primaryColorValue'] as num).toInt()
          : null,
      secondaryColorValue: data['secondaryColorValue'] is num
          ? (data['secondaryColorValue'] as num).toInt()
          : null,
      league: data['league'] is String ? data['league'] as String : '',
      profile: data['profile'] is String ? data['profile'] as String : '',
    );
  }
}

class TeamsRepository {
  TeamsRepository(Database database) : _database = database;

  static const String _recordKey = 'all';
  static final StoreRef<String, Map<String, dynamic>> _store =
      StoreRef<String, Map<String, dynamic>>('teams');

  final Database _database;

  Future<List<Team>> load({DatabaseClient? client}) async {
    final data = await _store.record(_recordKey).get(client ?? _database);
    final value = data?['teams'];
    return value is List
        ? value
            .whereType<Map>()
            .map((item) => Team.fromJson(Map<String, dynamic>.from(item)))
            .toList()
        : <Team>[];
  }

  Future<void> save(List<Team> teams, {DatabaseClient? client}) =>
      _store.record(_recordKey).put(
        client ?? _database,
        <String, dynamic>{
          'teams': teams.map((team) => team.toJson()).toList(),
        },
      );
}

class TeamsPage extends StatefulWidget {
  const TeamsPage(
      {super.key,
      required this.database,
      this.initialTeamId,
      this.initialSection});

  final Database database;
  final int? initialTeamId;
  final String? initialSection;

  @override
  State<TeamsPage> createState() => _TeamsPageState();
}

class _TeamsPageState extends State<TeamsPage> {
  late final TeamsRepository _repository = TeamsRepository(widget.database);
  late final PeopleRepository _peopleRepository =
      PeopleRepository(widget.database);
  final List<Team> _teams = <Team>[];
  final List<LocalPerson> _people = <LocalPerson>[];
  static final StoreRef<String, Map<String, dynamic>> _matchStatsStore =
      StoreRef<String, Map<String, dynamic>>('analytics');
  final List<Map<String, dynamic>> _matches = <Map<String, dynamic>>[];
  final TextEditingController _teamNameController = TextEditingController();
  final TextEditingController _teamProfileController = TextEditingController();
  final TextEditingController _playerNameController = TextEditingController();
  final TextEditingController _playerNumberController = TextEditingController();
  final TextEditingController _playerPositionController =
      TextEditingController();
  final TextEditingController _playerProfileController =
      TextEditingController();
  final TextEditingController _coachNameController = TextEditingController();
  final TextEditingController _coachProfileController = TextEditingController();
  final TextEditingController _coachPositionController =
      TextEditingController();
  int? _selectedTeamId;
  String? _activeSection;
  String _teamLogoBase64 = '';
  int? _teamPrimaryColorValue;
  int? _teamSecondaryColorValue;
  String _teamLeague = '';
  DateTime? _coachBirthDate;
  TeamPlayer? _editingPlayer;
  TeamCoach? _editingCoach;
  LocalPerson? _selectedPlayerPerson;
  LocalPerson? _selectedCoachPerson;
  int? _selectedPlayerId;
  int? _selectedCoachId;
  int _nextTeamId = 1;
  bool _isLoaded = false;
  bool _initialRouteApplied = false;

  static const List<String> _leagues = <String>[
    'U12',
    'U13',
    'U14',
    'U15',
    'U16',
    'U18',
    'U20',
    'Damen',
    'Herren',
    'Mixed',
    'Freizeit',
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _teamNameController.dispose();
    _teamProfileController.dispose();
    _playerNameController.dispose();
    _playerNumberController.dispose();
    _playerPositionController.dispose();
    _playerProfileController.dispose();
    _coachNameController.dispose();
    _coachProfileController.dispose();
    _coachPositionController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final directory = await _peopleRepository.loadDirectory();
    final results = await Future.wait<Object?>([
      _matchStatsStore.record('match_stats').get(widget.database),
    ]);
    final teams = directory.teams;
    final people = directory.people;
    final matchStats = results[0] as Map<String, dynamic>?;
    final storedMatches = matchStats?['matches'];
    if (!mounted) return;
    setState(() {
      _teams
        ..clear()
        ..addAll(teams);
      _people
        ..clear()
        ..addAll(people);
      _matches
        ..clear()
        ..addAll(
          storedMatches is List
              ? storedMatches
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
              : <Map<String, dynamic>>[],
        );
      _nextTeamId = _teams.isEmpty
          ? 1
          : _teams.map((team) => team.id).reduce((a, b) => a > b ? a : b) + 1;
      _isLoaded = true;
    });
    if (!_initialRouteApplied) {
      _initialRouteApplied = true;
      final initialTeam =
          _teams.where((team) => team.id == widget.initialTeamId).firstOrNull;
      if (initialTeam != null) {
        _openTeam(initialTeam, section: widget.initialSection);
      }
    }
  }

  Future<void> _importBackup() async {
    final imported =
        await AppBackupService.importTeamBackup(context, widget.database);
    if (imported && mounted) {
      await _load();
    }
  }

  Future<void> _persist() => _repository.save(_teams);

  Future<LocalPerson> _getOrCreatePerson(
    String name, {
    LocalPerson? selectedPerson,
    bool isPlayer = false,
    bool isCoach = false,
    DateTime? birthDate,
  }) async {
    if (selectedPerson != null) {
      if ((!isPlayer || selectedPerson.isPlayer) &&
          (!isCoach || selectedPerson.isCoach)) {
        return selectedPerson;
      }
      final updated = selectedPerson.copyWith(
        isPlayer: selectedPerson.isPlayer || isPlayer,
        isCoach: selectedPerson.isCoach || isCoach,
      );
      _people[_people.indexWhere((person) => person.id == updated.id)] =
          updated;
      await _peopleRepository.save(_people);
      return updated;
    }
    final existingPerson = _people.where((person) {
      final normalized = name.trim().toLowerCase();
      return person.name.trim().toLowerCase() == normalized ||
          person.visibleName.trim().toLowerCase() == normalized;
    }).firstOrNull;
    if (existingPerson != null) {
      if ((!isPlayer || existingPerson.isPlayer) &&
          (!isCoach || existingPerson.isCoach)) {
        return existingPerson;
      }
      final updated = existingPerson.copyWith(
        isPlayer: existingPerson.isPlayer || isPlayer,
        isCoach: existingPerson.isCoach || isCoach,
      );
      _people[_people.indexWhere((person) => person.id == updated.id)] =
          updated;
      await _peopleRepository.save(_people);
      return updated;
    }
    final nextNumber = _people.isEmpty
        ? 1
        : _people
                .map((person) => person.memberNumber)
                .reduce((a, b) => a > b ? a : b) +
            1;
    final nextId = _people.isEmpty
        ? 1
        : _people.map((person) => person.id).reduce((a, b) => a > b ? a : b) +
            1;
    final created = LocalPerson(
      id: nextId,
      memberNumber: nextNumber,
      name: name.trim(),
      birthDate: birthDate,
      isPlayer: isPlayer,
      isCoach: isCoach,
    );
    _people.add(created);
    await _peopleRepository.save(_people);
    return created;
  }

  Team? get _selectedTeam {
    for (final team in _teams) {
      if (team.id == _selectedTeamId) return team;
    }
    return null;
  }

  void _openTeam(Team team, {String? section}) {
    if (_activeSection == 'players' && section != 'players') {
      unawaited(
          _openTeamAfterMemberConfirmation(team, section, isPlayer: true));
      return;
    }
    if (_activeSection == 'coaches' && section != 'coaches') {
      unawaited(
          _openTeamAfterMemberConfirmation(team, section, isPlayer: false));
      return;
    }
    _openTeamNow(team, section: section);
  }

  Future<void> _openTeamAfterMemberConfirmation(
    Team team,
    String? section, {
    required bool isPlayer,
  }) async {
    if (!await _confirmTeamMemberDiscard(isPlayer: isPlayer) || !mounted) {
      return;
    }
    _openTeamNow(team, section: section);
  }

  void _openTeamNow(Team team, {String? section}) {
    if (section == 'info') {
      _teamNameController.text = team.name;
      _teamProfileController.text = team.profile;
      _teamLogoBase64 = team.logoBase64;
      _teamPrimaryColorValue = team.primaryColorValue;
      _teamSecondaryColorValue = team.secondaryColorValue;
      _teamLeague = team.league;
    }
    if (section == 'players') {
      _clearPlayerForm();
    }
    if (section == 'coaches') _clearCoachForm();
    setState(() {
      _selectedTeamId = team.id;
      _activeSection = section;
    });
  }

  Widget _buildTeamIcon(BuildContext context, Team team) {
    final colorScheme = Theme.of(context).colorScheme;
    final backgroundColor = team.primaryColorValue == null
        ? colorScheme.primary
        : Color(team.primaryColorValue!);
    final iconColor = team.secondaryColorValue == null
        ? colorScheme.surfaceContainerHighest
        : Color(team.secondaryColorValue!);

    return CircleAvatar(
      backgroundColor: backgroundColor,
      child: Icon(Icons.groups_outlined, color: iconColor),
    );
  }

  void _closeTeam() => setState(() {
        _selectedTeamId = null;
        _activeSection = null;
        _selectedPlayerId = null;
        _selectedCoachId = null;
      });

  bool get _playerFormHasUnsavedChanges {
    final player = _editingPlayer;
    if (player == null) {
      return _playerNameController.text.trim().isNotEmpty ||
          _playerNumberController.text.trim().isNotEmpty ||
          _playerPositionController.text.trim().isNotEmpty ||
          _playerProfileController.text.trim().isNotEmpty ||
          _selectedPlayerPerson != null;
    }
    return _playerNameController.text.trim() != player.name.trim() ||
        _playerNumberController.text.trim() !=
            (player.number?.toString() ?? '') ||
        _playerPositionController.text.trim() != player.position.trim() ||
        _playerProfileController.text.trim() != player.profile.trim() ||
        _selectedPlayerPerson?.id != player.personId;
  }

  bool get _coachFormHasUnsavedChanges {
    final coach = _editingCoach;
    if (coach == null) {
      return _coachNameController.text.trim().isNotEmpty ||
          _coachProfileController.text.trim().isNotEmpty ||
          _coachPositionController.text.trim().isNotEmpty ||
          _coachBirthDate != null ||
          _selectedCoachPerson != null;
    }
    return _coachNameController.text.trim() != coach.name.trim() ||
        _coachProfileController.text.trim() != coach.profile.trim() ||
        _coachPositionController.text.trim() != coach.position.trim() ||
        _coachBirthDate != coach.birthDate ||
        _selectedCoachPerson?.id != coach.personId;
  }

  Future<bool> _confirmTeamMemberDiscard({required bool isPlayer}) async {
    final hasChanges =
        isPlayer ? _playerFormHasUnsavedChanges : _coachFormHasUnsavedChanges;
    if (!hasChanges) return true;
    final shouldDiscard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Änderungen verwerfen?'),
        content: const Text(
          'Es gibt ungespeicherte Änderungen. Möchtest du sie verwerfen?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Weiter bearbeiten'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Verwerfen'),
          ),
        ],
      ),
    );
    if (shouldDiscard != true || !mounted) return false;
    setState(isPlayer ? _clearPlayerForm : _clearCoachForm);
    return true;
  }

  Future<void> _cancelPlayerForm() async {
    if (await _confirmTeamMemberDiscard(isPlayer: true) && mounted) {
      setState(_clearPlayerForm);
    }
  }

  Future<void> _cancelCoachForm() async {
    if (await _confirmTeamMemberDiscard(isPlayer: false) && mounted) {
      setState(_clearCoachForm);
    }
  }

  void _handleSystemBack() {
    if (_selectedTeamId == null) return;
    if (_activeSection == 'players') {
      unawaited(_handleTeamMemberBack(isPlayer: true));
      return;
    }
    if (_activeSection == 'coaches') {
      unawaited(_handleTeamMemberBack(isPlayer: false));
      return;
    }
    setState(() {
      if (_activeSection == 'player-stats') {
        _activeSection = 'players';
      } else if (_activeSection == 'coach-stats') {
        _activeSection = 'coaches';
      } else if (_activeSection != null) {
        _activeSection = null;
      } else {
        _selectedTeamId = null;
        _activeSection = null;
        _selectedPlayerId = null;
        _selectedCoachId = null;
      }
    });
  }

  Future<void> _handleTeamMemberBack({required bool isPlayer}) async {
    if (!await _confirmTeamMemberDiscard(isPlayer: isPlayer) || !mounted) {
      return;
    }
    setState(() => _activeSection = null);
  }

  void _showPlayerStats(TeamPlayer player) => setState(() {
        _selectedPlayerId = player.id;
        _activeSection = 'player-stats';
      });

  void _showCoachStats(TeamCoach coach) => setState(() {
        _selectedCoachId = coach.id;
        _activeSection = 'coach-stats';
      });

  void _createTeam() {
    final team = Team(
      id: _nextTeamId++,
      name: '',
      players: const <TeamPlayer>[],
      coaches: const <TeamCoach>[],
    );
    _teams.add(team);
    unawaited(_persist());
    _openTeam(team, section: 'info');
  }

  void _replaceTeam(Team updated) {
    setState(() {
      final index = _teams.indexWhere((team) => team.id == updated.id);
      _teams[index] = updated;
    });
    unawaited(_persist());
  }

  Future<void> _removePlayer(Team team, TeamPlayer player) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Spieler entfernen?'),
        content: Text('„${player.name}“ wird aus dem Team entfernt.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Entfernen'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      _replaceTeam(team.copyWith(
        players: team.players.where((entry) => entry.id != player.id).toList(),
      ));
    }
  }

  Future<void> _removeCoach(Team team, TeamCoach coach) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Trainer entfernen?'),
        content: Text('„${coach.name}“ wird aus dem Team entfernt.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Entfernen'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      _replaceTeam(team.copyWith(
        coaches: team.coaches.where((entry) => entry.id != coach.id).toList(),
      ));
    }
  }

  Future<void> _deleteTeam(Team team) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Team löschen?'),
        content: Text(
          '„${team.name.isEmpty ? 'Unbenanntes Team' : team.name}“ wird unwiderruflich gelöscht.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFB74D),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (shouldDelete != true || !mounted) return;
    setState(() {
      _teams.removeWhere((entry) => entry.id == team.id);
      _selectedTeamId = null;
      _activeSection = null;
    });
    unawaited(_persist());
  }

  void _clearPlayerForm() {
    _playerNameController.clear();
    _playerNumberController.clear();
    _playerPositionController.clear();
    _playerProfileController.clear();
    _editingPlayer = null;
    _selectedPlayerPerson = null;
  }

  void _clearCoachForm() {
    _coachNameController.clear();
    _coachProfileController.clear();
    _coachPositionController.clear();
    _coachBirthDate = null;
    _editingCoach = null;
    _selectedCoachPerson = null;
  }

  Future<void> _savePlayer(Team team) async {
    final name = _playerNameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ein Spielername ist erforderlich.')),
      );
      return;
    }
    final numberText = _playerNumberController.text.trim();
    final number = numberText.isEmpty ? null : int.tryParse(numberText);
    if (numberText.isNotEmpty && number == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Trikotnummer muss eine Zahl sein.')),
      );
      return;
    }
    final editingPlayer = _editingPlayer;
    final person = await _getOrCreatePerson(
      name,
      selectedPerson: _selectedPlayerPerson,
      isPlayer: true,
    );
    final nextId = team.players.isEmpty
        ? 1
        : team.players
                .map((player) => player.id)
                .reduce((a, b) => a > b ? a : b) +
            1;
    final player = editingPlayer?.copyWith(
          name: person.visibleName,
          number: number,
          clearNumber: numberText.isEmpty,
          birthDate: person.birthDate,
          clearBirthDate: person.birthDate == null,
          personId: person.id,
          memberNumber: person.memberNumber,
          position: _playerPositionController.text.trim(),
          profile: _playerProfileController.text.trim(),
        ) ??
        TeamPlayer(
          id: nextId,
          name: person.visibleName,
          number: number,
          birthDate: person.birthDate,
          position: _playerPositionController.text.trim(),
          profile: _playerProfileController.text.trim(),
          personId: person.id,
          memberNumber: person.memberNumber,
        );
    _replaceTeam(team.copyWith(
      players: editingPlayer == null
          ? <TeamPlayer>[...team.players, player]
          : team.players
              .map((entry) => entry.id == player.id ? player : entry)
              .toList(),
    ));
    setState(_clearPlayerForm);
  }

  Future<void> _saveCoach(Team team) async {
    final name = _coachNameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ein Trainername ist erforderlich.')),
      );
      return;
    }
    final editingCoach = _editingCoach;
    final person = await _getOrCreatePerson(
      name,
      selectedPerson: _selectedCoachPerson,
      isCoach: true,
      birthDate: _coachBirthDate,
    );
    final nextId = team.coaches.isEmpty
        ? 1
        : team.coaches
                .map((coach) => coach.id)
                .reduce((a, b) => a > b ? a : b) +
            1;
    final profile = _coachProfileController.text.trim();
    final coach = editingCoach?.copyWith(
          name: person.visibleName,
          profile: profile,
          birthDate: person.birthDate,
          clearBirthDate: person.birthDate == null,
          position: _coachPositionController.text.trim(),
          personId: person.id,
          memberNumber: person.memberNumber,
        ) ??
        TeamCoach(
          id: nextId,
          name: person.visibleName,
          profile: profile,
          birthDate: person.birthDate,
          position: _coachPositionController.text.trim(),
          personId: person.id,
          memberNumber: person.memberNumber,
        );
    _replaceTeam(team.copyWith(
      coaches: editingCoach == null
          ? <TeamCoach>[...team.coaches, coach]
          : team.coaches
              .map((entry) => entry.id == coach.id ? coach : entry)
              .toList(),
    ));
    setState(_clearCoachForm);
  }

  void _startEditingPlayer(TeamPlayer player) {
    setState(() {
      _editingPlayer = player;
      _playerNameController.text = player.name;
      _selectedPlayerPerson = _people.cast<LocalPerson?>().firstWhere(
            (person) => person?.id == player.personId,
            orElse: () => null,
          );
      _playerNumberController.text = player.number?.toString() ?? '';
      _playerPositionController.text = player.position;
      _playerProfileController.text = player.profile;
    });
  }

  void _startEditingCoach(TeamCoach coach) {
    setState(() {
      _editingCoach = coach;
      _coachNameController.text = coach.name;
      _selectedCoachPerson = _people.cast<LocalPerson?>().firstWhere(
            (person) => person?.id == coach.personId,
            orElse: () => null,
          );
      _coachProfileController.text = coach.profile;
      _coachPositionController.text = coach.position;
      _coachBirthDate = coach.birthDate;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_isLoaded) {
      return const PopScope(
        child: Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }
    final team = _selectedTeam;
    final Widget page;
    if (team == null) {
      page = _buildTeamList();
    } else if (_activeSection == 'info') {
      page = _buildInfo(team);
    } else if (_activeSection == 'players') {
      page = _buildPlayers(team);
    } else if (_activeSection == 'player-stats') {
      final player = team.players.cast<TeamPlayer?>().firstWhere(
            (entry) => entry?.id == _selectedPlayerId,
            orElse: () => null,
          );
      page = player == null
          ? _buildTeamDetail(team)
          : _buildPlayerStats(team, player);
    } else if (_activeSection == 'coach-stats') {
      final coach = team.coaches.cast<TeamCoach?>().firstWhere(
            (entry) => entry?.id == _selectedCoachId,
            orElse: () => null,
          );
      page = coach == null
          ? _buildTeamDetail(team)
          : _buildCoachStats(team, coach);
    } else if (_activeSection == 'coaches') {
      page = _buildCoaches(team);
    } else {
      page = _buildTeamDetail(team);
    }
    return PopScope(
      canPop: _selectedTeamId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleSystemBack();
      },
      child: page,
    );
  }

  Widget _buildTeamList() => Scaffold(
        appBar: AppBar(
          title: const Text('Teams'),
          actions: [
            IconButton(
              key: const ValueKey('export-all-team-data'),
              tooltip: 'Komplettbackup exportieren',
              icon: const Icon(Icons.share_outlined),
              onPressed: () => AppBackupService.shareFullBackup(
                context,
                widget.database,
              ),
            ),
            IconButton(
              tooltip: 'Import',
              icon: const Icon(Icons.upload_outlined),
              onPressed: _importBackup,
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: ListTile(
                    key: const ValueKey('new-team-button'),
                    leading: const CircleAvatar(child: Icon(Icons.add)),
                    title: const Text('Team anlegen'),
                    subtitle: const Text('Team, Spieler und Trainer erfassen'),
                    onTap: _createTeam,
                  ),
                ),
                const SizedBox(height: 12),
                if (_teams.isEmpty)
                  const Card(
                      child: Padding(
                          padding: EdgeInsets.all(20),
                          child: Text('Noch keine Teams angelegt.')))
                else
                  for (final team in _teams)
                    Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: ListTile(
                        leading: _buildTeamIcon(context, team),
                        title: Text(
                            team.name.isEmpty ? 'Unbenanntes Team' : team.name),
                        subtitle: Text(
                            '${team.players.length} Spieler • ${team.coaches.length} Trainer'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _openTeam(team),
                      ),
                    ),
              ],
            );
          },
        ),
      );

  Widget _buildTeamDetail(Team team) => Scaffold(
        appBar: AppBar(
          title: Text(team.name.isEmpty ? 'Team' : team.name),
          leading: IconButton(
              icon: const Icon(Icons.arrow_back), onPressed: _closeTeam),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _DetailTile(
                title: 'Info',
                subtitle: [
                  if (team.name.isNotEmpty) team.name,
                  if (team.league.isNotEmpty) team.league,
                  if (team.profile.isNotEmpty) 'Teamprofil vorhanden',
                ].join(' • ').isEmpty
                    ? 'Teamname, Logo und weitere Infos festlegen'
                    : [
                        if (team.name.isNotEmpty) team.name,
                        if (team.league.isNotEmpty) team.league,
                        if (team.profile.isNotEmpty) 'Teamprofil vorhanden',
                      ].join(' • '),
                icon: Icons.info_outline,
                onTap: () => _openTeam(team, section: 'info')),
            const SizedBox(height: 12),
            _DetailTile(
                title: 'Spieler',
                subtitle: '${team.players.length} Spieler',
                icon: Icons.people_outline,
                onTap: () => _openTeam(team, section: 'players')),
            const SizedBox(height: 12),
            _DetailTile(
                title: 'Trainer',
                subtitle: '${team.coaches.length} Trainer',
                icon: Icons.sports_outlined,
                onTap: () => _openTeam(team, section: 'coaches')),
            const SizedBox(height: 12),
            _DetailTile(
                title: 'Team teilen',
                subtitle: 'Team und zugehörige Daten teilen oder speichern',
                icon: Icons.share_outlined,
                onTap: () => AppBackupService.shareTeam(
                      context,
                      widget.database,
                      team,
                    )),
            const SizedBox(height: 12),
            _DetailTile(
                title: 'Team löschen',
                subtitle: 'Team und Mitglieder unwiderruflich entfernen',
                icon: Icons.delete_outline,
                color: const Color(0xFFFFB74D),
                onTap: () => _deleteTeam(team)),
          ],
        ),
      );

  Future<void> _pickTeamLogo(Team team) async {
    final result = await FilePicker.pickFiles(
      type: FileType.image,
    );
    if (result.isEmpty) return;
    final bytes = await result.single.readAsBytes();
    final encoded = base64Encode(bytes);
    if (!mounted) return;
    setState(() => _teamLogoBase64 = encoded);
    _replaceTeam(team.copyWith(logoBase64: encoded));
  }

  Widget _buildTeamColorPicker(Team team, String label, bool primary) {
    final selectedValue =
        primary ? _teamPrimaryColorValue : _teamSecondaryColorValue;
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: AppPalette.teamColors.map((color) {
          final isSelected = selectedValue == color.toARGB32();
          return Semantics(
            button: true,
            label: '$label ${color.toARGB32()}',
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () {
                setState(() {
                  if (primary) {
                    _teamPrimaryColorValue = color.toARGB32();
                  } else {
                    _teamSecondaryColorValue = color.toARGB32();
                  }
                });
                _replaceTeam(primary
                    ? team.copyWith(primaryColorValue: color.toARGB32())
                    : team.copyWith(secondaryColorValue: color.toARGB32()));
              },
              child: SizedBox(
                width: 32,
                height: 32,
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: color,
                  child: isSelected
                      ? Icon(
                          Icons.check,
                          size: 18,
                          color: color.computeLuminance() > 0.5
                              ? Colors.black
                              : Colors.white,
                        )
                      : null,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildInfo(Team team) => Scaffold(
        appBar: _sectionAppBar('Info', team),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              key: const ValueKey('team-name-input'),
              controller: _teamNameController,
              autofocus: true,
              onChanged: (value) =>
                  _replaceTeam(team.copyWith(name: value.trim())),
              decoration: const InputDecoration(
                labelText: 'Teamname',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Teamlogo',
                border: OutlineInputBorder(),
              ),
              child: Row(
                children: [
                  if (_teamLogoBase64.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.memory(
                        base64Decode(_teamLogoBase64),
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                      ),
                    )
                  else
                    const SizedBox(
                      width: 64,
                      height: 64,
                      child: Icon(Icons.image_outlined, size: 36),
                    ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: () => _pickTeamLogo(team),
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Logo auswählen'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _buildTeamColorPicker(team, 'Primärfarbe', true),
            const SizedBox(height: 12),
            _buildTeamColorPicker(team, 'Sekundärfarbe', false),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _teamLeague.isEmpty ? null : _teamLeague,
              decoration: const InputDecoration(
                labelText: 'Spielklasse',
                border: OutlineInputBorder(),
              ),
              items: _leagues
                  .map((league) => DropdownMenuItem<String>(
                        value: league,
                        child: Text(league),
                      ))
                  .toList(),
              onChanged: (value) {
                if (value == null) return;
                setState(() => _teamLeague = value);
                _replaceTeam(team.copyWith(league: value));
              },
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('team-profile-input'),
              controller: _teamProfileController,
              minLines: 4,
              maxLines: 8,
              onChanged: (value) =>
                  _replaceTeam(team.copyWith(profile: value.trim())),
              decoration: const InputDecoration(
                labelText: 'Teamprofil',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      );

  Widget _personAutocomplete({
    required Key key,
    required TextEditingController controller,
    required String label,
    required ValueChanged<LocalPerson?> onPersonChanged,
    bool readOnly = false,
  }) {
    return Autocomplete<LocalPerson>(
      displayStringForOption: (person) => person.visibleName,
      optionsBuilder: (value) {
        final query = value.text.trim().toLowerCase();
        if (query.isEmpty) return const Iterable<LocalPerson>.empty();
        return _people.where((person) =>
            person.name.toLowerCase().contains(query) ||
            person.visibleName.toLowerCase().contains(query));
      },
      optionsViewBuilder: (context, onSelected, options) =>
          _personOptionsView(context, onSelected, options),
      onSelected: (person) {
        controller.text = person.visibleName;
        onPersonChanged(person);
      },
      fieldViewBuilder: (context, fieldController, focusNode, onSubmitted) {
        final selectedPerson = controller == _playerNameController
            ? _selectedPlayerPerson
            : _selectedCoachPerson;
        if (fieldController.text != controller.text) {
          fieldController.value = controller.value;
        }
        fieldController.addListener(() {
          if (controller.text != fieldController.text) {
            controller.value = fieldController.value;
          }
        });
        return TextField(
          key: key,
          controller: fieldController,
          focusNode: focusNode,
          readOnly: readOnly,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (_) => onSubmitted(),
          onChanged: (_) => onPersonChanged(null),
          decoration: InputDecoration(
            labelText: label,
            hintText: 'Vorhandene Person suchen oder neuen Namen eingeben',
            border: const OutlineInputBorder(),
            suffix: selectedPerson == null
                ? null
                : Transform.translate(
                    offset: const Offset(0, 3),
                    child: Text(
                      '${selectedPerson.memberNumber}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
          ),
        );
      },
    );
  }

  Widget _personOptionsView(
    BuildContext context,
    AutocompleteOnSelected<LocalPerson> onSelected,
    Iterable<LocalPerson> options,
  ) {
    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240),
          child: ListView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: options.length,
            itemBuilder: (context, index) {
              final person = options.elementAt(index);
              return ListTile(
                dense: true,
                key: ValueKey('person-option-${person.id}'),
                onTap: () => onSelected(person),
                title: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: person.visibleName),
                      TextSpan(
                        text: ' ${person.memberNumber}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPlayers(Team team) => Scaffold(
        appBar: _sectionAppBar('Spieler', team),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _personAutocomplete(
              key: const ValueKey('team-player-name-input'),
              controller: _playerNameController,
              label: 'Name',
              readOnly: _editingPlayer != null,
              onPersonChanged: (person) => setState(
                () => _selectedPlayerPerson = person,
              ),
            ),
            if (_selectedPlayerPerson != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('edit-player-general-info'),
                  onPressed: () =>
                      _openPlayerGeneralInfo(_selectedPlayerPerson!),
                  icon: const Icon(Icons.person_outline),
                  label: const Text('Spielerstammdaten'),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
                key: const ValueKey('team-player-number-input'),
                controller: _playerNumberController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Trikotnummer', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(
                key: const ValueKey('team-player-position-input'),
                controller: _playerPositionController,
                decoration: const InputDecoration(
                    labelText: 'Position', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('team-player-profile-input'),
              controller: _playerProfileController,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Spielerprofil',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(
                  labelText: 'Geburtsdatum', border: OutlineInputBorder()),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today),
                title: Text(_selectedPlayerPerson?.birthDate == null
                    ? 'Nicht angegeben'
                    : _formatDate(_selectedPlayerPerson!.birthDate!)),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
                key: const ValueKey('add-team-player-button'),
                onPressed: () => _savePlayer(team),
                icon: Icon(
                    _editingPlayer == null ? Icons.person_add : Icons.save),
                label: Text(
                  _editingPlayer == null ? 'Spieler hinzufügen' : 'Speichern',
                )),
            if (_editingPlayer != null)
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Bearbeitung abbrechen',
                  onPressed: _cancelPlayerForm,
                ),
              ),
            const SizedBox(height: 24),
            if (team.players.isEmpty)
              const Text('Noch keine Spieler angelegt.')
            else
              for (final player in team.players)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: player.name),
                        if (player.memberNumber != null)
                          TextSpan(
                            text: ' ${player.memberNumber}',
                            style: const TextStyle(fontSize: 11),
                          ),
                      ],
                    ),
                  ),
                  subtitle: Text.rich(
                    TextSpan(
                      children: [
                        if (player.number != null)
                          TextSpan(text: 'Trikot ${player.number}'),
                        if (player.position.isNotEmpty)
                          TextSpan(text: ' • ${player.position}'),
                        if (player.birthDate != null)
                          TextSpan(
                              text: ' • ${_formatDate(player.birthDate!)}'),
                        if (player.profile.isNotEmpty)
                          TextSpan(text: ' • ${player.profile}'),
                      ],
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: 'Spieler bearbeiten',
                        onPressed: () => _startEditingPlayer(player),
                      ),
                      IconButton(
                        icon: const Icon(Icons.bar_chart_outlined),
                        tooltip: 'Spielerstatistik',
                        onPressed: () => _showPlayerStats(player),
                      ),
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        tooltip: 'Spieler entfernen',
                        onPressed: () => _removePlayer(team, player),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      );

  Future<void> _openPlayerGeneralInfo(LocalPerson person) async {
    final editingId = _editingPlayer?.id;
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => PlayersPage(
        database: widget.database,
        initialPersonId: person.id,
      ),
    ));
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    final updatedPlayer = _selectedTeam?.players
        .where((player) => player.id == editingId)
        .firstOrNull;
    if (updatedPlayer != null) {
      _startEditingPlayer(updatedPlayer);
    } else {
      setState(() {
        _selectedPlayerPerson =
            _people.where((entry) => entry.id == person.id).firstOrNull;
        _playerNameController.text = _selectedPlayerPerson?.name ?? '';
      });
    }
  }

  Future<void> _openCoachGeneralInfo(LocalPerson person) async {
    final editingId = _editingCoach?.id;
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => PlayersPage(
        database: widget.database,
        initialPersonId: person.id,
      ),
    ));
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    final updatedCoach = _selectedTeam?.coaches
        .where((coach) => coach.id == editingId)
        .firstOrNull;
    if (updatedCoach != null) {
      _startEditingCoach(updatedCoach);
    } else {
      setState(() {
        _selectedCoachPerson =
            _people.where((entry) => entry.id == person.id).firstOrNull;
        _coachNameController.text = _selectedCoachPerson?.name ?? '';
        _coachBirthDate = _selectedCoachPerson?.birthDate;
      });
    }
  }

  Future<void> _openPlayerMatch(_PlayerMatchStats game) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MatchStatsPage(
          database: widget.database,
          initialMatchId: game.matchId,
          initialSection: 'scoring',
        ),
      ),
    );
  }

  Widget _buildPlayerStats(Team team, TeamPlayer player) {
    final linkedTeams = _teams.where((linkedTeam) {
      return linkedTeam.players.any((linkedPlayer) {
        if (player.personId != null && linkedPlayer.personId != null) {
          return linkedPlayer.personId == player.personId;
        }
        return linkedTeam.id == team.id && linkedPlayer.id == player.id;
      });
    }).toList();
    final chartMatches = playerMatchRecordsForTeamPlayer(
      matches: _matches.map((match) => MatchGame.fromJson(match)).toList(),
      team: team,
      player: player,
      linkedTeams: linkedTeams,
    );
    final games = chartMatches
        .map(
          (match) => _PlayerMatchStats(
            match: match.toJson(),
            events: match.events.map((event) => event.toJson()).toList(),
            matchId: match.id,
          ),
        )
        .toList();
    final chartSamples = chartMatches.isEmpty
        ? const <MatchTrendSample>[]
        : matchPlayerTrendSamples(
            combineMatchesForStatistics(chartMatches),
            chartMatches,
            1,
          );
    final chartTimeouts = chartMatches
        .expand((match) => match.events
            .where((event) => event.kind == 'timeout')
            .map((event) => event.occurredAt))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text('Statistik: ${player.name}'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Zurück zu Spielern',
          onPressed: () => _openTeam(team, section: 'players'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.link_outlined),
              title: const Text('Verknüpfungen'),
              subtitle: Text(
                linkedTeams.isEmpty
                    ? 'Keinem Team zugeordnet'
                    : linkedTeams.map((linkedTeam) {
                        final name = linkedTeam.name.trim();
                        return name.isEmpty ? 'Unbenanntes Team' : name;
                      }).join(' • '),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (games.isEmpty)
            const Text(
                'Für diesen Spieler wurden noch keine Punktewertungen erfasst.')
          else ...[
            MatchStatsTrendChart(
              title: 'Zeitverlauf Punkte und Fehler',
              samples: chartSamples,
              timeoutMarkers: chartTimeouts,
              matchRanges: matchTimeRangesFor(chartMatches),
              height: 220,
            ),
            const SizedBox(height: 12),
            _MatchParticipationTable(
              games: games,
              onOpenMatch: _openPlayerMatch,
            ),
            const SizedBox(height: 12),
            _PlayerCategoryStatsTable(
              title: 'Punkte pro Art',
              kind: 'point',
              games: games,
            ),
            const SizedBox(height: 12),
            _PlayerCategoryStatsTable(
              title: 'Fehler pro Art',
              kind: 'error',
              games: games,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCoachStats(Team team, TeamCoach coach) {
    final matches = _matches.where((match) {
      if (match['teamId'] is! num ||
          (match['teamId'] as num).toInt() != team.id) {
        return false;
      }
      final coaches = match['coaches'];
      return coaches is List &&
          coaches.whereType<Map>().any(
                (entry) =>
                    entry['id'] is num &&
                    (entry['id'] as num).toInt() == coach.id,
              );
    }).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text('Statistik: ${coach.name}'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => _openTeam(team, section: 'coaches'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (matches.isEmpty)
            const Text(
                'Für diesen Trainer wurden noch keine Teilnahmen erfasst.')
          else
            _CoachParticipationTable(matches: matches),
        ],
      ),
    );
  }

  Widget _buildCoaches(Team team) => Scaffold(
        appBar: _sectionAppBar('Trainer', team),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _personAutocomplete(
              key: const ValueKey('team-coach-name-input'),
              controller: _coachNameController,
              label: 'Name',
              readOnly: _editingCoach != null && _selectedCoachPerson != null,
              onPersonChanged: (person) => setState(
                () => _selectedCoachPerson = person,
              ),
            ),
            if (_selectedCoachPerson != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('edit-coach-general-info'),
                  onPressed: () => _openCoachGeneralInfo(_selectedCoachPerson!),
                  icon: const Icon(Icons.person_outline),
                  label: const Text('Trainerstammdaten'),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('team-coach-position-input'),
              controller: _coachPositionController,
              decoration: const InputDecoration(
                labelText: 'Position',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Geburtsdatum',
                border: OutlineInputBorder(),
              ),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today),
                title: Text((_selectedCoachPerson?.birthDate ??
                            _coachBirthDate) ==
                        null
                    ? 'Nicht angegeben'
                    : _formatDate(
                        _selectedCoachPerson?.birthDate ?? _coachBirthDate!)),
                onTap: _selectedCoachPerson != null
                    ? () => _openCoachGeneralInfo(_selectedCoachPerson!)
                    : _editingCoach != null
                        ? null
                        : () async {
                            final date = await showDatePicker(
                              context: context,
                              initialDate: _selectedCoachPerson?.birthDate ??
                                  _coachBirthDate ??
                                  DateTime(1980),
                              firstDate: DateTime(1900),
                              lastDate: DateTime.now(),
                            );
                            if (date != null && mounted) {
                              setState(() => _coachBirthDate = date);
                            }
                          },
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('team-coach-profile-input'),
              controller: _coachProfileController,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Trainerprofil',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
                key: const ValueKey('add-team-coach-button'),
                onPressed: () => _saveCoach(team),
                icon:
                    Icon(_editingCoach == null ? Icons.person_add : Icons.save),
                label: Text(
                  _editingCoach == null ? 'Trainer hinzufügen' : 'Speichern',
                )),
            if (_editingCoach != null)
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Bearbeitung abbrechen',
                  onPressed: _cancelCoachForm,
                ),
              ),
            const SizedBox(height: 24),
            if (team.coaches.isEmpty)
              const Text('Noch keine Trainer angelegt.')
            else
              for (final coach in team.coaches)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: coach.name),
                        if (coach.memberNumber != null)
                          TextSpan(
                            text: ' ${coach.memberNumber}',
                            style: const TextStyle(fontSize: 11),
                          ),
                      ],
                    ),
                  ),
                  subtitle: Text.rich(
                    TextSpan(
                      children: [
                        if (coach.position.isNotEmpty)
                          TextSpan(text: coach.position),
                        if (coach.birthDate != null)
                          TextSpan(text: ' • ${_formatDate(coach.birthDate!)}'),
                        if (coach.profile.isNotEmpty)
                          TextSpan(text: ' • ${coach.profile}'),
                      ],
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: 'Trainer bearbeiten',
                        onPressed: () => _startEditingCoach(coach),
                      ),
                      IconButton(
                        icon: const Icon(Icons.bar_chart_outlined),
                        tooltip: 'Trainerstatistik',
                        onPressed: () => _showCoachStats(coach),
                      ),
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        tooltip: 'Trainer entfernen',
                        onPressed: () => _removeCoach(team, coach),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      );

  AppBar _sectionAppBar(String title, Team team) => AppBar(
        title: Text(title),
        leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => _openTeam(team)),
      );

  static String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
}

class _DetailTile extends StatelessWidget {
  const _DetailTile(
      {required this.title,
      required this.subtitle,
      required this.icon,
      required this.onTap,
      this.color});

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: Icon(icon, color: color),
          title: Text(title, style: TextStyle(color: color)),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      );
}

List<MatchGame> playerMatchRecordsForTeamPlayer({
  required List<MatchGame> matches,
  required Team team,
  required TeamPlayer player,
  required List<Team> linkedTeams,
}) {
  final linkedPlayers = [
    for (final linkedTeam in linkedTeams)
      for (final linkedPlayer in linkedTeam.players)
        if (player.personId != null && linkedPlayer.personId != null
            ? linkedPlayer.personId == player.personId
            : linkedTeam.id == team.id && linkedPlayer.id == player.id)
          MapEntry(linkedTeam, linkedPlayer),
  ];
  final result = <MatchGame>[];
  for (final match in matches) {
    MatchPlayer? matchPlayer;
    for (final linkedPlayer in linkedPlayers) {
      final linkedTeam = linkedPlayer.key;
      final linkedTeamPlayer = linkedPlayer.value;
      final rosterPlayer = match.players.where((candidate) {
        final sourceTeamId = match.teamId ?? candidate.sourceTeamId;
        return candidate.teamPlayerId == linkedTeamPlayer.id &&
            sourceTeamId == linkedTeam.id;
      }).firstOrNull;
      final candidatePlayer = rosterPlayer ??
          (match.teamId == linkedTeam.id
              ? match.players
                  .where((candidate) =>
                      candidate.teamPlayerId == linkedTeamPlayer.id ||
                      candidate.name.trim().toLowerCase() ==
                          linkedTeamPlayer.name.trim().toLowerCase())
                  .firstOrNull
              : null);
      if (candidatePlayer == null) continue;
      matchPlayer = candidatePlayer;
      break;
    }
    if (matchPlayer == null) continue;

    result.add(
      match.copyWith(
        teamId: team.id,
        players: [
          matchPlayer.copyWith(
            teamPlayerId: player.id,
            sourceTeamId: team.id,
          ),
        ],
        events: match.events
            .where((event) => event.scorerIds.contains(matchPlayer!.id))
            .toList(),
      ),
    );
  }
  return result;
}

class _PlayerMatchStats {
  const _PlayerMatchStats({
    required this.match,
    required this.events,
    required this.matchId,
  });

  final Map<String, dynamic> match;
  final List<Map<String, dynamic>> events;
  final int matchId;
}

class _MatchParticipationTable extends StatelessWidget {
  const _MatchParticipationTable({
    required this.games,
    required this.onOpenMatch,
  });

  final List<_PlayerMatchStats> games;
  final ValueChanged<_PlayerMatchStats> onOpenMatch;

  @override
  Widget build(BuildContext context) => _StatsTableCard(
        title: 'Teilgenommene Spiele',
        table: DataTable(
          border: TableBorder(
            verticalInside: BorderSide(color: Theme.of(context).dividerColor),
          ),
          columns: const [
            DataColumn(label: Text('Spiel')),
            DataColumn(label: Text('Typ')),
            DataColumn(label: Text('Punkte'), numeric: true),
            DataColumn(label: Text('Fehler'), numeric: true),
          ],
          rows: [
            for (final game in games)
              DataRow(cells: [
                DataCell(
                  InkWell(
                    key: ValueKey('player-stat-match-${game.matchId}'),
                    onTap: () => onOpenMatch(game),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        _matchLabel(game.match),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ),
                ),
                DataCell(Text(_matchType(game.match))),
                DataCell(Text('${_countEvents(game.events, 'point')}')),
                DataCell(Text('${_countEvents(game.events, 'error')}')),
              ]),
          ],
        ),
      );

  static String _matchLabel(Map<String, dynamic> match) {
    final opponent = match['opponentTeam'];
    final opponentLabel =
        opponent is String && opponent.isNotEmpty ? 'vs. $opponent' : 'Spiel';
    final dateMillis = match['matchDateTimeMillis'];
    if (dateMillis is! num) return opponentLabel;
    final date = DateTime.fromMillisecondsSinceEpoch(dateMillis.toInt());
    final formattedDate =
        '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
    return '$opponentLabel / $formattedDate';
  }

  static String _matchType(Map<String, dynamic> match) =>
      match['matchType'] is String ? match['matchType'] as String : '-';

  static int _countEvents(List<Map<String, dynamic>> events, String kind) =>
      events.where((event) => event['kind'] == kind).length;
}

class _PlayerCategoryStatsTable extends StatelessWidget {
  const _PlayerCategoryStatsTable({
    required this.title,
    required this.kind,
    required this.games,
  });

  final String title;
  final String kind;
  final List<_PlayerMatchStats> games;

  @override
  Widget build(BuildContext context) {
    final categories = <String>{
      for (final game in games)
        for (final event in game.events)
          if (event['kind'] == kind && event['category'] is String)
            event['category'] as String,
    }.toList()
      ..sort();
    final summaries = [for (final game in games) _summaryFor(game.events)];
    return _StatsTableCard(
      title: title,
      table: DataTable(
        border: TableBorder(
          verticalInside: BorderSide(color: Theme.of(context).dividerColor),
        ),
        columns: [
          const DataColumn(label: Text('Spiel')),
          for (final category in categories)
            DataColumn(
              label: Text(category),
              numeric: true,
            ),
          const DataColumn(
            label:
                Text('Gesamt', style: TextStyle(fontWeight: FontWeight.bold)),
            numeric: true,
          ),
        ],
        rows: [
          for (var index = 0; index < games.length; index++)
            DataRow(cells: [
              DataCell(Text(
                  _MatchParticipationTable._matchLabel(games[index].match))),
              for (final category in categories)
                DataCell(Text('${summaries[index][category] ?? 0}')),
              DataCell(
                Text(
                  '${summaries[index].values.fold<int>(0, (total, value) => total + value)}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ]),
          DataRow(
            cells: [
              const DataCell(
                Text('Gesamt', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              for (final category in categories)
                DataCell(
                  Text(
                    '${summaries.fold<int>(0, (total, summary) => total + (summary[category] ?? 0))}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              DataCell(
                Text(
                  '${summaries.fold<int>(0, (total, summary) => total + summary.values.fold<int>(0, (rowTotal, value) => rowTotal + value))}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Map<String, int> _summaryFor(List<Map<String, dynamic>> events) {
    final summary = <String, int>{};
    for (final event in events.where((entry) => entry['kind'] == kind)) {
      final category = event['category'] is String
          ? event['category'] as String
          : 'Sonstiges';
      summary[category] = (summary[category] ?? 0) + 1;
    }
    return summary;
  }
}

class _CoachParticipationTable extends StatelessWidget {
  const _CoachParticipationTable({required this.matches});

  final List<Map<String, dynamic>> matches;

  @override
  Widget build(BuildContext context) => _StatsTableCard(
        title: 'Teilgenommene Spiele',
        table: DataTable(
          border: TableBorder(
            verticalInside: BorderSide(color: Theme.of(context).dividerColor),
          ),
          columns: const [
            DataColumn(label: Text('Spiel')),
            DataColumn(label: Text('Typ')),
          ],
          rows: [
            for (final match in matches)
              DataRow(cells: [
                DataCell(Text(_MatchParticipationTable._matchLabel(match))),
                DataCell(Text(_MatchParticipationTable._matchType(match))),
              ]),
          ],
        ),
      );
}

class _StatsTableCard extends StatelessWidget {
  const _StatsTableCard({required this.title, required this.table});

  final String title;
  final DataTable table;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: table,
              ),
            ],
          ),
        ),
      );
}
