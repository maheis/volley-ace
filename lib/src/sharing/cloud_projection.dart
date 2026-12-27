import 'package:sembast/sembast.dart';

import '../analytics/match_stats_page.dart';
import '../teams/teams_page.dart';
import '../training/training_page.dart';
import '../training/training_plans_page.dart';
import 'team_sharing_repository.dart';

class CloudProjectionException implements Exception {
  const CloudProjectionException(this.message);
  final String message;

  @override
  String toString() => message;
}

class CloudProjectionRepository {
  CloudProjectionRepository(this.database);

  final Database database;
  static final StoreRef<String, Map<String, dynamic>> _store =
      StoreRef<String, Map<String, dynamic>>('cloud_projections');
  static final StoreRef<String, Map<String, dynamic>> _cloudTeamsStore =
      StoreRef<String, Map<String, dynamic>>('cloud_teams');

  static Stream<void> watch(Database database) =>
      _store.query().onSnapshots(database).map((_) {});
  static final StoreRef<String, Map<String, dynamic>> _teamsStore =
      StoreRef<String, Map<String, dynamic>>('teams');
  static final StoreRef<String, Map<String, dynamic>> _peopleStore =
      StoreRef<String, Map<String, dynamic>>('people');
  static final StoreRef<String, Map<String, dynamic>> _matchStore =
      StoreRef<String, Map<String, dynamic>>('analytics');
  static final StoreRef<String, Map<String, dynamic>> _trainingStore =
      StoreRef<String, Map<String, dynamic>>('training');
  static final StoreRef<String, Map<String, dynamic>> _plansStore =
      StoreRef<String, Map<String, dynamic>>('training_plans');
  static final StoreRef<String, Map<String, dynamic>> _exercisesStore =
      StoreRef<String, Map<String, dynamic>>('training_exercises');

  int _nextId(List<int> used, int? minimum) {
    var next = minimum ?? 1;
    while (used.contains(next)) {
      next++;
    }
    used.add(next);
    return next;
  }

  int _max(List<int> values) {
    var result = 0;
    for (final value in values) {
      if (value > result) result = value;
    }
    return result;
  }

  Future<void> apply(CloudTeam team, {int? expectedRevision}) async {
    if (team.owner) return;
    await database.transaction((transaction) async {
      if (expectedRevision != null) {
        final current =
            await _cloudTeamsStore.record(team.recordKey).get(transaction);
        if (current == null ||
            current['owner'] == true ||
            current['revision'] != expectedRevision) {
          throw const CloudProjectionException(
              'Das Abonnement wurde inzwischen geändert oder entfernt. Bitte erneut prüfen.');
        }
      }
      final payload = team.payload;

      final peopleData = await _peopleStore.record('all').get(transaction);
      final people = peopleData?['people'] is List
          ? (peopleData!['people'] as List)
              .whereType<Map>()
              .map((item) =>
                  LocalPerson.fromJson(Map<String, dynamic>.from(item)))
              .toList()
          : <LocalPerson>[];

      final teamsData = await _teamsStore.record('all').get(transaction);
      final teams = teamsData?['teams'] is List
          ? (teamsData!['teams'] as List)
              .whereType<Map>()
              .map((item) => Team.fromJson(Map<String, dynamic>.from(item)))
              .toList()
          : <Team>[];

      final matchData =
          await _matchStore.record('match_stats').get(transaction);
      final matchState = MatchStatsState.fromJson(matchData);

      final trainingData =
          await _trainingStore.record('sessions').get(transaction);
      final trainingSessions = trainingData?['sessions'] is List
          ? (trainingData!['sessions'] as List)
              .whereType<Map>()
              .map((item) =>
                  TrainingSession.fromJson(Map<String, dynamic>.from(item)))
              .toList()
          : <TrainingSession>[];

      final plansData = await _plansStore.record('plans').get(transaction);
      final plans = plansData?['plans'] is List
          ? (plansData!['plans'] as List)
              .whereType<Map>()
              .map((item) =>
                  TrainingPlan.fromJson(Map<String, dynamic>.from(item)))
              .toList()
          : <TrainingPlan>[];

      final exercisesData =
          await _exercisesStore.record('exercises').get(transaction);
      final exercises = exercisesData?['exercises'] is List
          ? (exercisesData!['exercises'] as List)
              .whereType<Map>()
              .map((item) =>
                  TrainingExercise.fromJson(Map<String, dynamic>.from(item)))
              .toList()
          : <TrainingExercise>[];

      final existingProjection =
          await _store.record(team.recordKey).get(transaction);
      final ownedPeople = <int>{
        for (final id in (existingProjection?['ownedPeople'] as List? ?? const []))
          if (id is num) id.toInt(),
      };
      final otherOwnedPeople = <int>{};
      for (final row in await _store.find(transaction)) {
        if (row.key == team.recordKey) continue;
        final ids = row.value['ownedPeople'];
        if (ids is List) {
          otherOwnedPeople.addAll(ids.whereType<num>().map((id) => id.toInt()));
        }
      }

      final personMap = <int, int>{};
      final teamPlayerMap = <int, int>{};
      final teamCoachMap = <int, int>{};
      final matchMap = <int, int>{};
      final matchPlayerMap = <String, int>{};
      final trainingMap = <int, int>{};
      final planMap = <int, int>{};
      final exerciseMap = <int, int>{};

      if (existingProjection != null) {
        for (final entry
            in (existingProjection['personMap'] as Map? ?? const {}).entries) {
          personMap[int.parse(entry.key.toString())] = entry.value as int;
        }
        for (final entry
            in (existingProjection['matchMap'] as Map? ?? const {}).entries) {
          matchMap[int.parse(entry.key.toString())] = entry.value as int;
        }
        for (final entry
            in (existingProjection['teamPlayerMap'] as Map? ?? const {})
                .entries) {
          teamPlayerMap[int.parse(entry.key.toString())] = entry.value as int;
        }
        for (final entry
            in (existingProjection['teamCoachMap'] as Map? ?? const {})
                .entries) {
          teamCoachMap[int.parse(entry.key.toString())] = entry.value as int;
        }
        for (final entry
            in (existingProjection['matchPlayerMap'] as Map? ?? const {})
                .entries) {
          matchPlayerMap[entry.key.toString()] = entry.value as int;
        }
        for (final entry
            in (existingProjection['trainingMap'] as Map? ?? const {})
                .entries) {
          trainingMap[int.parse(entry.key.toString())] = entry.value as int;
        }
        for (final entry
            in (existingProjection['planMap'] as Map? ?? const {}).entries) {
          planMap[int.parse(entry.key.toString())] = entry.value as int;
        }
        for (final entry
            in (existingProjection['exerciseMap'] as Map? ?? const {})
                .entries) {
          exerciseMap[int.parse(entry.key.toString())] = entry.value as int;
        }
      }

      final usedPersonIds = people.map((person) => person.id).toList();
      final peoplePayload = payload['people'] is Map
          ? ((payload['people'] as Map)['people'] is List
              ? ((payload['people'] as Map)['people'] as List)
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList()
              : <Map<String, dynamic>>[])
          : <Map<String, dynamic>>[];
      for (final sourcePerson in peoplePayload) {
        final sourceId =
            sourcePerson['id'] is num ? (sourcePerson['id'] as num).toInt() : 0;
        if (sourceId == 0) continue;
        final globalId = sourcePerson['globalId'] is Map
            ? GlobalPersonId.fromJson(sourcePerson['globalId'])
            : null;
        var localPerson = globalId == null
            ? null
            : people
                .where((person) =>
                    person.globalId?.serverId == globalId.serverId &&
                    person.globalId?.value == globalId.value)
                .firstOrNull;
        if (localPerson == null) {
          final previouslyMappedId = personMap[sourceId];
          final localId = personMap[sourceId] ??
              _nextId(usedPersonIds, _max(usedPersonIds) + 1);
          if (previouslyMappedId == null ||
              !people.any((person) => person.id == localId)) {
            ownedPeople.add(localId);
          }
          localPerson = LocalPerson(
            id: localId,
            memberNumber:
                _max(people.map((person) => person.memberNumber).toList()) + 1,
            name: sourcePerson['name'] is String
                ? sourcePerson['name'] as String
                : 'Person',
            displayName: sourcePerson['displayName'] is String
                ? sourcePerson['displayName'] as String
                : null,
            birthDate: sourcePerson['birthDateMillis'] is num
                ? DateTime.fromMillisecondsSinceEpoch(
                    (sourcePerson['birthDateMillis'] as num).toInt())
                : null,
            isPlayer: sourcePerson['isPlayer'] == true,
            isCoach: sourcePerson['isCoach'] == true,
            globalId: globalId,
          );
          people.removeWhere((person) => person.id == localId);
          people.add(localPerson);
        }
        if (otherOwnedPeople.contains(localPerson.id)) {
          ownedPeople.add(localPerson.id);
        }
        personMap[sourceId] = localPerson.id;
      }

      final sourceTeam = payload['team'] is Map
          ? Team.fromJson(Map<String, dynamic>.from(payload['team'] as Map))
          : null;
      if (sourceTeam == null) {
        throw const CloudProjectionException(
            'Cloud-Team enthält keinen gültigen Teamdatensatz.');
      }
      final usedTeamIds = teams.map((team) => team.id).toList();
      final localTeamId = (existingProjection?['teamLocalId'] is num)
          ? (existingProjection!['teamLocalId'] as num).toInt()
          : _nextId(usedTeamIds, _max(usedTeamIds) + 1);

      final localPlayers = <TeamPlayer>[];
      final usedTeamPlayerIds = teams
          .expand((team) => team.players.map((player) => player.id))
          .toList();
      for (final sourcePlayer in sourceTeam.players) {
        final localId = teamPlayerMap[sourcePlayer.id] ??
            _nextId(usedTeamPlayerIds, _max(usedTeamPlayerIds) + 1);
        teamPlayerMap[sourcePlayer.id] = localId;
        localPlayers.add(TeamPlayer(
          id: localId,
          name: sourcePlayer.name,
          number: sourcePlayer.number,
          birthDate: sourcePlayer.birthDate,
          position: sourcePlayer.position,
          profile: sourcePlayer.profile,
          personId: sourcePlayer.personId == null
              ? null
              : personMap[sourcePlayer.personId],
          memberNumber: sourcePlayer.memberNumber,
        ));
      }
      final localCoaches = <TeamCoach>[];
      final usedTeamCoachIds = teams
          .expand((team) => team.coaches.map((coach) => coach.id))
          .toList();
      for (final sourceCoach in sourceTeam.coaches) {
        final localId = teamCoachMap[sourceCoach.id] ??
            _nextId(usedTeamCoachIds, _max(usedTeamCoachIds) + 1);
        teamCoachMap[sourceCoach.id] = localId;
        localCoaches.add(TeamCoach(
          id: localId,
          name: sourceCoach.name,
          profile: sourceCoach.profile,
          birthDate: sourceCoach.birthDate,
          position: sourceCoach.position,
          personId: sourceCoach.personId == null
              ? null
              : personMap[sourceCoach.personId],
          memberNumber: sourceCoach.memberNumber,
        ));
      }
      teams.removeWhere((team) => team.id == localTeamId);
      teams.add(Team(
        id: localTeamId,
        name: sourceTeam.name,
        players: localPlayers,
        coaches: localCoaches,
        logoBase64: sourceTeam.logoBase64,
        primaryColorValue: sourceTeam.primaryColorValue,
        secondaryColorValue: sourceTeam.secondaryColorValue,
        league: sourceTeam.league,
        profile: sourceTeam.profile,
      ));

      final usedMatchIds = matchState.matches.map((match) => match.id).toList();
      final projectedMatches = <MatchGame>[];
      final sourceMatches = payload['matchStats'] is Map
          ? (((payload['matchStats'] as Map)['matches'] is List)
              ? ((payload['matchStats'] as Map)['matches'] as List)
                  .whereType<Map>()
                  .map((item) =>
                      MatchGame.fromJson(Map<String, dynamic>.from(item)))
                  .toList()
              : <MatchGame>[])
          : <MatchGame>[];
      for (final sourceMatch in sourceMatches) {
        final localId = matchMap[sourceMatch.id] ??
            _nextId(usedMatchIds, _max(usedMatchIds) + 1);
        matchMap[sourceMatch.id] = localId;
        final usedLocalMatchPlayerIds = matchState.matches
            .expand((match) => match.players.map((player) => player.id))
            .toList();
        final localMatchPlayers = <MatchPlayer>[];
        for (final sourcePlayer in sourceMatch.players) {
          var localPlayerId =
              matchPlayerMap['${sourceMatch.id}:${sourcePlayer.id}'];
          if (localPlayerId == null) {
            localPlayerId = _nextId(
                usedLocalMatchPlayerIds, _max(usedLocalMatchPlayerIds) + 1);
            matchPlayerMap['${sourceMatch.id}:${sourcePlayer.id}'] =
                localPlayerId;
          }
          localMatchPlayers.add(sourcePlayer.copyWith(
            id: localPlayerId,
            teamPlayerId: sourcePlayer.teamPlayerId == null
                ? null
                : teamPlayerMap[sourcePlayer.teamPlayerId],
            sourceTeamId:
                sourcePlayer.sourceTeamId == null ? null : localTeamId,
          ));
        }
        final localEvents = sourceMatch.events.map((event) {
          int? mapSourcePlayer(int sourceId) {
            final target = matchPlayerMap['${sourceMatch.id}:$sourceId'];
            return target;
          }

          return event.copyWith(
            playerId: event.playerId == null
                ? null
                : mapSourcePlayer(event.playerId!),
            clearPlayerId: event.playerId == null,
            playerIds:
                event.playerIds.map(mapSourcePlayer).whereType<int>().toList(),
            replacedPlayerId: event.replacedPlayerId == null
                ? null
                : mapSourcePlayer(event.replacedPlayerId!),
            clearReplacedPlayerId: event.replacedPlayerId == null,
          );
        }).toList();
        final existingMatch = matchState.matches
            .where((match) => match.id == localId)
            .firstOrNull;
        projectedMatches.add(sourceMatch.copyWith(
          id: localId,
          teamId: localTeamId,
          coaches: sourceMatch.coaches,
          players: localMatchPlayers,
          events: localEvents,
          stopwatchRunning: existingMatch?.stopwatchRunning == true
              ? existingMatch!.stopwatchRunning
              : sourceMatch.stopwatchRunning,
        ));
      }
      final projectedSourceMatchIds =
          projectedMatches.map((match) => match.id).toSet();
      final remainingMatches = matchState.matches
          .where((match) => match.id != localTeamId)
          .where((match) =>
              !matchMap.values.contains(match.id) &&
              !projectedSourceMatchIds.contains(match.id))
          .toList();

      final trainingUsedIds =
          trainingSessions.map((session) => session.id).toList();
      final sourceTraining = payload['training'] is Map
          ? (((payload['training'] as Map)['sessions'] is List)
              ? ((payload['training'] as Map)['sessions'] as List)
                  .whereType<Map>()
                  .map((item) =>
                      TrainingSession.fromJson(Map<String, dynamic>.from(item)))
                  .toList()
              : <TrainingSession>[])
          : <TrainingSession>[];
      final projectedTraining = <TrainingSession>[];
      for (final sourceSession in sourceTraining) {
        final localId = trainingMap[sourceSession.id] ??
            _nextId(trainingUsedIds, _max(trainingUsedIds) + 1);
        trainingMap[sourceSession.id] = localId;
        projectedTraining.add(TrainingSession(
          id: localId,
          name: sourceSession.name,
          teamId: localTeamId,
          teamIds: [localTeamId],
          date: sourceSession.date,
          location: sourceSession.location,
          duration: sourceSession.duration,
          description: sourceSession.description,
          exercises: sourceSession.exercises.map((exercise) {
            return TrainingExercise(
              id: exerciseMap[exercise.id] ?? exercise.id,
              title: exercise.title,
              type: exercise.type,
              goal: exercise.goal,
              duration: exercise.duration,
              description: exercise.description,
              status: exercise.status,
              tacticBoard: exercise.tacticBoard,
            );
          }).toList(),
          attendance: sourceSession.attendance,
          comments: sourceSession.comments,
          attendancePlayerRoster: sourceSession.attendancePlayerRoster,
          attendanceRosterInitialized:
              sourceSession.attendanceRosterInitialized,
          guests: sourceSession.guests,
          trainingPlanId: sourceSession.trainingPlanId == null
              ? null
              : planMap[sourceSession.trainingPlanId],
          trainingPlanIds: (sourceSession.trainingPlanIds ?? const <int>[])
              .map((id) => planMap[id])
              .whereType<int>()
              .toList(),
        ));
      }

      final usedPlanIds = plans.map((plan) => plan.id).toList();
      final sourcePlans = payload['trainingPlans'] is Map
          ? (((payload['trainingPlans'] as Map)['plans'] is List)
              ? ((payload['trainingPlans'] as Map)['plans'] as List)
                  .whereType<Map>()
                  .map((item) =>
                      TrainingPlan.fromJson(Map<String, dynamic>.from(item)))
                  .toList()
              : <TrainingPlan>[])
          : <TrainingPlan>[];
      final projectedPlans = <TrainingPlan>[];
      for (final sourcePlan in sourcePlans) {
        final localId = planMap[sourcePlan.id] ??
            _nextId(usedPlanIds, _max(usedPlanIds) + 1);
        planMap[sourcePlan.id] = localId;
        projectedPlans.add(TrainingPlan(
          id: localId,
          topic: sourcePlan.topic,
          duration: sourcePlan.duration,
          description: sourcePlan.description,
          exercises: sourcePlan.exercises.map((exercise) {
            final localExerciseId = exerciseMap[exercise.id] ?? exercise.id;
            return TrainingExercise(
              id: localExerciseId,
              title: exercise.title,
              type: exercise.type,
              goal: exercise.goal,
              duration: exercise.duration,
              description: exercise.description,
              status: exercise.status,
              tacticBoard: exercise.tacticBoard,
            );
          }).toList(),
        ));
      }

      final usedExerciseIds = exercises.map((exercise) => exercise.id).toList();
      final sourceExercises = payload['trainingExercises'] is Map
          ? (((payload['trainingExercises'] as Map)['exercises'] is List)
              ? ((payload['trainingExercises'] as Map)['exercises'] as List)
                  .whereType<Map>()
                  .map((item) => TrainingExercise.fromJson(
                      Map<String, dynamic>.from(item)))
                  .toList()
              : <TrainingExercise>[])
          : <TrainingExercise>[];
      final projectedExercises = <TrainingExercise>[];
      for (final sourceExercise in sourceExercises) {
        final localId = exerciseMap[sourceExercise.id] ??
            _nextId(usedExerciseIds, _max(usedExerciseIds) + 1);
        exerciseMap[sourceExercise.id] = localId;
        projectedExercises.add(TrainingExercise(
          id: localId,
          title: sourceExercise.title,
          type: sourceExercise.type,
          goal: sourceExercise.goal,
          duration: sourceExercise.duration,
          description: sourceExercise.description,
          status: sourceExercise.status,
          tacticBoard: sourceExercise.tacticBoard,
        ));
      }

      plans.removeWhere((plan) => planMap.values.contains(plan.id));
      plans.addAll(projectedPlans);
      exercises
          .removeWhere((exercise) => exerciseMap.values.contains(exercise.id));
      exercises.addAll(projectedExercises);

      trainingSessions
          .removeWhere((session) => trainingMap.values.contains(session.id));
      trainingSessions.addAll(projectedTraining);

      final projectedTeamIds = [localTeamId];
      final projectedPersonIds = personMap.values.toSet().toList();
      final projectedLockedMatchIds = matchMap.values.toSet().toList();
      final projectedTrainingIds = trainingMap.values.toSet().toList();
      final projectedPlanIds = planMap.values.toSet().toList();
      final projectedExerciseIds = exerciseMap.values.toSet().toList();

      await _peopleStore.record('all').put(transaction, {
        'people': people.map((person) => person.toJson()).toList(),
      });
      await _teamsStore.record('all').put(transaction, {
        'teams': teams.map((team) => team.toJson()).toList(),
      });
      await _matchStore.record('match_stats').put(
          transaction,
          MatchStatsState(
            matches: [...remainingMatches, ...projectedMatches],
          ).toJson());
      await _trainingStore.record('sessions').put(transaction, {
        'sessions':
            trainingSessions.map((session) => session.toJson()).toList(),
      });
      await _plansStore.record('plans').put(transaction, {
        'plans': plans.map((plan) => plan.toJson()).toList(),
      });
      await _exercisesStore.record('exercises').put(transaction, {
        'exercises': exercises.map((exercise) => exercise.toJson()).toList(),
      });
      await _store.record(team.recordKey).put(transaction, {
        'teamLocalId': localTeamId,
        'teams': projectedTeamIds,
        'people': projectedPersonIds,
        'ownedPeople': ownedPeople.where(projectedPersonIds.contains).toList(),
        'matches': projectedLockedMatchIds,
        'training': projectedTrainingIds,
        'plans': projectedPlanIds,
        'exercises': projectedExerciseIds,
        'personMap':
            personMap.map((key, value) => MapEntry(key.toString(), value)),
        'matchMap':
            matchMap.map((key, value) => MapEntry(key.toString(), value)),
        'trainingMap':
            trainingMap.map((key, value) => MapEntry(key.toString(), value)),
        'planMap': planMap.map((key, value) => MapEntry(key.toString(), value)),
        'exerciseMap':
            exerciseMap.map((key, value) => MapEntry(key.toString(), value)),
        'teamPlayerMap':
            teamPlayerMap.map((key, value) => MapEntry(key.toString(), value)),
        'teamCoachMap':
            teamCoachMap.map((key, value) => MapEntry(key.toString(), value)),
        'matchPlayerMap': matchPlayerMap,
        'sourceTeamId': sourceTeam.id,
        'revision': team.revision,
      });
      await _cloudTeamsStore
          .record(team.recordKey)
          .put(transaction, team.toJson());
    });
  }

  Future<void> remove(CloudTeam team, {int? expectedRevision}) async {
    await database.transaction((transaction) async {
      if (expectedRevision != null) {
        final current =
            await _cloudTeamsStore.record(team.recordKey).get(transaction);
        if (current == null ||
            current['owner'] == true ||
            current['revision'] != expectedRevision) {
          throw const CloudProjectionException(
              'Das Abonnement wurde inzwischen geändert oder entfernt. Bitte erneut prüfen.');
        }
      }
      final projection = await _store.record(team.recordKey).get(transaction);
      if (projection == null) {
        await _cloudTeamsStore.record(team.recordKey).delete(transaction);
        return;
      }

      final teamIds = (projection['teams'] is List)
          ? (projection['teams'] as List)
              .whereType<num>()
              .map((id) => id.toInt())
              .toSet()
          : <int>{};
      final personIds = (projection['people'] is List)
          ? (projection['people'] as List)
              .whereType<num>()
              .map((id) => id.toInt())
              .toSet()
          : <int>{};
      final ownedPeople = (projection['ownedPeople'] is List)
          ? (projection['ownedPeople'] as List)
              .whereType<num>()
              .map((id) => id.toInt())
              .toSet()
          : <int>{};
      final matchIds = (projection['matches'] is List)
          ? (projection['matches'] as List)
              .whereType<num>()
              .map((id) => id.toInt())
              .toSet()
          : <int>{};
      final trainingIds = (projection['training'] is List)
          ? (projection['training'] as List)
              .whereType<num>()
              .map((id) => id.toInt())
              .toSet()
          : <int>{};
      final planIds = (projection['plans'] is List)
          ? (projection['plans'] as List)
              .whereType<num>()
              .map((id) => id.toInt())
              .toSet()
          : <int>{};
      final exerciseIds = (projection['exercises'] is List)
          ? (projection['exercises'] as List)
              .whereType<num>()
              .map((id) => id.toInt())
              .toSet()
          : <int>{};

      final teamsData = await _teamsStore.record('all').get(transaction);
      final teams = teamsData?['teams'] is List
          ? (teamsData!['teams'] as List)
              .whereType<Map>()
              .map((item) => Team.fromJson(Map<String, dynamic>.from(item)))
              .toList()
          : <Team>[];
      teams.removeWhere((team) => teamIds.contains(team.id));
      final referencedPeople = <int>{
        for (final remainingTeam in teams)
          for (final player in remainingTeam.players)
            if (player.personId != null) player.personId!,
        for (final remainingTeam in teams)
          for (final coach in remainingTeam.coaches)
            if (coach.personId != null) coach.personId!,
      };
      await _teamsStore.record('all').put(
          transaction, {'teams': teams.map((team) => team.toJson()).toList()});

      final remainingProjectionPeople = <int>{};
      for (final row in await _store.find(transaction)) {
        if (row.key == team.recordKey) continue;
        final ids = row.value['people'];
        if (ids is List) {
          remainingProjectionPeople
              .addAll(ids.whereType<num>().map((id) => id.toInt()));
        }
      }
      final peopleData = await _peopleStore.record('all').get(transaction);
      final people = peopleData?['people'] is List
          ? (peopleData!['people'] as List)
              .whereType<Map>()
              .map((item) =>
                  LocalPerson.fromJson(Map<String, dynamic>.from(item)))
              .toList()
          : <LocalPerson>[];
      people.removeWhere((person) =>
          personIds.contains(person.id) &&
          ownedPeople.contains(person.id) &&
          !remainingProjectionPeople.contains(person.id) &&
          !referencedPeople.contains(person.id));
      await _peopleStore.record('all').put(transaction,
          {'people': people.map((person) => person.toJson()).toList()});

      final matchData =
          await _matchStore.record('match_stats').get(transaction);
      final matchState = MatchStatsState.fromJson(matchData);
      await _matchStore.record('match_stats').put(
          transaction,
          MatchStatsState(
            matches: matchState.matches
                .where((match) => !matchIds.contains(match.id))
                .toList(),
          ).toJson());

      final trainingData =
          await _trainingStore.record('sessions').get(transaction);
      final trainingSessions = trainingData?['sessions'] is List
          ? (trainingData!['sessions'] as List)
              .whereType<Map>()
              .map((item) =>
                  TrainingSession.fromJson(Map<String, dynamic>.from(item)))
              .toList()
          : <TrainingSession>[];
      await _trainingStore.record('sessions').put(transaction, {
        'sessions': trainingSessions
            .where((session) => !trainingIds.contains(session.id))
            .map((session) => session.toJson())
            .toList(),
      });

      final plansData = await _plansStore.record('plans').get(transaction);
      final plans = plansData?['plans'] is List
          ? (plansData!['plans'] as List)
              .whereType<Map>()
              .map((item) =>
                  TrainingPlan.fromJson(Map<String, dynamic>.from(item)))
              .toList()
          : <TrainingPlan>[];
      await _plansStore.record('plans').put(transaction, {
        'plans': plans
            .where((plan) => !planIds.contains(plan.id))
            .map((plan) => plan.toJson())
            .toList(),
      });

      final exercisesData =
          await _exercisesStore.record('exercises').get(transaction);
      final exercises = exercisesData?['exercises'] is List
          ? (exercisesData!['exercises'] as List)
              .whereType<Map>()
              .map((item) =>
                  TrainingExercise.fromJson(Map<String, dynamic>.from(item)))
              .toList()
          : <TrainingExercise>[];
      await _exercisesStore.record('exercises').put(transaction, {
        'exercises': exercises
            .where((exercise) => !exerciseIds.contains(exercise.id))
            .map((exercise) => exercise.toJson())
            .toList(),
      });

      await _store.record(team.recordKey).delete(transaction);
      await _cloudTeamsStore.record(team.recordKey).delete(transaction);
    });
  }
}
