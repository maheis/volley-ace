import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:sembast/sembast.dart';

import '../backup/app_backup_service.dart';
import '../scoreboard/rotation_state.dart';
import '../teams/teams_page.dart';
import '../scoreboard/rotation_setup_page.dart';
import '../theme/app_palette.dart';
import '../sharing/cloud_readonly.dart';

class MatchPlayer {
  const MatchPlayer({
    required this.id,
    required this.name,
    required this.number,
    this.teamPlayerId,
    this.sourceTeamId,
  });

  final int id;
  final String name;
  final int number;
  final int? teamPlayerId;
  final int? sourceTeamId;

  MatchPlayer copyWith({
    int? id,
    String? name,
    int? number,
    int? teamPlayerId,
    bool clearTeamPlayerId = false,
    int? sourceTeamId,
    bool clearSourceTeamId = false,
  }) {
    return MatchPlayer(
      id: id ?? this.id,
      name: name ?? this.name,
      number: number ?? this.number,
      teamPlayerId:
          clearTeamPlayerId ? null : (teamPlayerId ?? this.teamPlayerId),
      sourceTeamId:
          clearSourceTeamId ? null : (sourceTeamId ?? this.sourceTeamId),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'number': number,
        'teamPlayerId': teamPlayerId,
        'sourceTeamId': sourceTeamId,
      };

  static MatchPlayer fromJson(Map<String, dynamic> data) {
    final id = data['id'];
    final name = data['name'];
    final number = data['number'];

    return MatchPlayer(
      id: id is num ? id.toInt() : 0,
      name: name is String ? name : '',
      number: number is num ? number.toInt() : 0,
      teamPlayerId: data['teamPlayerId'] is num
          ? (data['teamPlayerId'] as num).toInt()
          : null,
      sourceTeamId: data['sourceTeamId'] is num
          ? (data['sourceTeamId'] as num).toInt()
          : null,
    );
  }
}

class MatchEvent {
  const MatchEvent({
    required this.id,
    required this.playerId,
    required this.playerName,
    required this.playerNumber,
    required this.kind,
    required this.category,
    required this.occurredAt,
    this.rotationPosition,
    this.playerIds = const <int>[],
    this.replacedPlayerId,
    this.replacedPlayerName,
    this.replacedPlayerNumber,
    this.rotationState,
    this.correctedUs,
    this.correctedOpponent,
  });

  final int id;
  final int? playerId;
  final String playerName;
  final int playerNumber;
  final String kind;
  final String category;
  final DateTime occurredAt;
  final int? rotationPosition;
  final List<int> playerIds;
  final int? replacedPlayerId;
  final String? replacedPlayerName;
  final int? replacedPlayerNumber;
  final ScoreboardRotationState? rotationState;
  final int? correctedUs;
  final int? correctedOpponent;

  bool get isOpponentError =>
      kind == 'point' && category.split(' · ').first == 'Gegnerfehler';

  List<int> get scorerIds => playerIds.isNotEmpty
      ? playerIds
      : playerId == null
          ? const <int>[]
          : <int>[playerId!];

  MatchEvent copyWith({
    int? playerId,
    bool clearPlayerId = false,
    String? playerName,
    int? playerNumber,
    String? kind,
    String? category,
    DateTime? occurredAt,
    List<int>? playerIds,
    int? replacedPlayerId,
    bool clearReplacedPlayerId = false,
    String? replacedPlayerName,
    int? replacedPlayerNumber,
  }) =>
      MatchEvent(
        id: id,
        playerId: clearPlayerId ? null : (playerId ?? this.playerId),
        playerName: playerName ?? this.playerName,
        playerNumber: playerNumber ?? this.playerNumber,
        kind: kind ?? this.kind,
        category: category ?? this.category,
        occurredAt: occurredAt ?? this.occurredAt,
        rotationPosition: rotationPosition,
        playerIds: playerIds ?? this.playerIds,
        replacedPlayerId: clearReplacedPlayerId
            ? null
            : (replacedPlayerId ?? this.replacedPlayerId),
        replacedPlayerName: replacedPlayerName ?? this.replacedPlayerName,
        replacedPlayerNumber: replacedPlayerNumber ?? this.replacedPlayerNumber,
        rotationState: rotationState,
        correctedUs: correctedUs,
        correctedOpponent: correctedOpponent,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'playerId': playerId,
        'playerName': playerName,
        'playerNumber': playerNumber,
        'kind': kind,
        'category': category,
        'occurredAtMillis': occurredAt.millisecondsSinceEpoch,
        'rotationPosition': rotationPosition,
        'playerIds': playerIds,
        'replacedPlayerId': replacedPlayerId,
        'replacedPlayerName': replacedPlayerName,
        'replacedPlayerNumber': replacedPlayerNumber,
        if (rotationState != null) 'rotationState': rotationState!.toJson(),
        if (correctedUs != null) 'correctedUs': correctedUs,
        if (correctedOpponent != null) 'correctedOpponent': correctedOpponent,
      };

  static MatchEvent fromJson(Map<String, dynamic> data) {
    final id = data['id'];
    final playerId = data['playerId'];
    final playerName = data['playerName'];
    final playerNumber = data['playerNumber'];
    final kind = data['kind'];
    final category = data['category'];
    final playerIdsData = data['playerIds'];
    final replacedPlayerId = data['replacedPlayerId'];
    final replacedPlayerName = data['replacedPlayerName'];
    final replacedPlayerNumber = data['replacedPlayerNumber'];
    final categoryName = category is String ? category : 'Ass';
    final occurredAtMillis = data['occurredAtMillis'];
    final correctedUs = data['correctedUs'];
    final correctedOpponent = data['correctedOpponent'];
    if (kind == matchScoreCorrectionKind &&
        (correctedUs is! int ||
            correctedUs < 0 ||
            correctedOpponent is! int ||
            correctedOpponent < 0)) {
      throw const FormatException('Ungültige Punktestandkorrektur.');
    }

    return MatchEvent(
      id: id is num ? id.toInt() : 0,
      playerId: playerId is num ? playerId.toInt() : null,
      playerName: playerName is String ? playerName : 'Unbekannt',
      playerNumber: playerNumber is num ? playerNumber.toInt() : 0,
      kind: kind is String ? kind : 'point',
      category: categoryName.startsWith('Annahmefehler')
          ? categoryName.replaceFirst('Annahmefehler', 'Annahme')
          : categoryName == 'Gegner Fehler'
              ? 'Gegnerfehler'
              : categoryName,
      occurredAt: occurredAtMillis is num
          ? DateTime.fromMillisecondsSinceEpoch(occurredAtMillis.toInt())
          : DateTime.now(),
      rotationPosition: data['rotationPosition'] is num
          ? (data['rotationPosition'] as num).toInt()
          : null,
      playerIds: playerIdsData is List
          ? playerIdsData.whereType<num>().map((id) => id.toInt()).toList()
          : const <int>[],
      replacedPlayerId:
          replacedPlayerId is num ? replacedPlayerId.toInt() : null,
      replacedPlayerName:
          replacedPlayerName is String ? replacedPlayerName : null,
      replacedPlayerNumber:
          replacedPlayerNumber is num ? replacedPlayerNumber.toInt() : null,
      rotationState: ScoreboardRotationState.fromJson(data['rotationState']),
      correctedUs: correctedUs is int ? correctedUs : null,
      correctedOpponent: correctedOpponent is int ? correctedOpponent : null,
    );
  }
}

class MatchCoach {
  const MatchCoach({required this.id, required this.name});

  final int id;
  final String name;

  Map<String, dynamic> toJson() => <String, dynamic>{'id': id, 'name': name};

  static MatchCoach fromJson(Map<String, dynamic> data) => MatchCoach(
        id: data['id'] is num ? (data['id'] as num).toInt() : 0,
        name: data['name'] is String ? data['name'] as String : '',
      );
}

class MatchGame {
  const MatchGame({
    required this.id,
    required this.createdAt,
    required this.location,
    required this.opponentTeam,
    required this.matchDateTime,
    required this.matchTag,
    required this.matchType,
    this.matchReport = '',
    this.league = '',
    this.teamId,
    this.rotationSetup,
    this.rotationIsOnLeft = true,
    this.coaches = const <MatchCoach>[],
    required this.players,
    required this.events,
    this.stopwatchElapsed = Duration.zero,
    this.stopwatchRunning = false,
    this.stopwatchStartedAt,
  });

  final int id;
  final DateTime createdAt;
  final String location;
  final String opponentTeam;
  final DateTime matchDateTime;
  final String matchTag;
  final String matchType;
  final String matchReport;
  final String league;
  final int? teamId;
  final ScoreboardRotationState? rotationSetup;
  final bool rotationIsOnLeft;
  final List<MatchCoach> coaches;
  final List<MatchPlayer> players;
  final List<MatchEvent> events;
  final Duration stopwatchElapsed;
  final bool stopwatchRunning;
  final DateTime? stopwatchStartedAt;

  MatchGame copyWith({
    int? id,
    DateTime? createdAt,
    String? location,
    String? opponentTeam,
    DateTime? matchDateTime,
    String? matchTag,
    String? matchType,
    String? matchReport,
    String? league,
    int? teamId,
    bool clearTeamId = false,
    ScoreboardRotationState? rotationSetup,
    bool clearRotationSetup = false,
    bool? rotationIsOnLeft,
    List<MatchCoach>? coaches,
    List<MatchPlayer>? players,
    List<MatchEvent>? events,
    Duration? stopwatchElapsed,
    bool? stopwatchRunning,
    DateTime? stopwatchStartedAt,
    bool clearStopwatchStartedAt = false,
  }) {
    return MatchGame(
      id: id ?? this.id,
      createdAt: createdAt ?? this.createdAt,
      location: location ?? this.location,
      opponentTeam: opponentTeam ?? this.opponentTeam,
      matchDateTime: matchDateTime ?? this.matchDateTime,
      matchTag: matchTag ?? this.matchTag,
      matchType: matchType ?? this.matchType,
      matchReport: matchReport ?? this.matchReport,
      league: league ?? this.league,
      teamId: clearTeamId ? null : (teamId ?? this.teamId),
      rotationSetup:
          clearRotationSetup ? null : (rotationSetup ?? this.rotationSetup),
      rotationIsOnLeft: rotationIsOnLeft ?? this.rotationIsOnLeft,
      coaches: coaches ?? this.coaches,
      players: players ?? this.players,
      events: events ?? this.events,
      stopwatchElapsed: stopwatchElapsed ?? this.stopwatchElapsed,
      stopwatchRunning: stopwatchRunning ?? this.stopwatchRunning,
      stopwatchStartedAt: clearStopwatchStartedAt
          ? null
          : (stopwatchStartedAt ?? this.stopwatchStartedAt),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'createdAtMillis': createdAt.millisecondsSinceEpoch,
        'location': location,
        'opponentTeam': opponentTeam,
        'matchDateTimeMillis': matchDateTime.millisecondsSinceEpoch,
        'matchTag': matchTag,
        'matchType': matchType,
        'matchReport': matchReport,
        'league': league,
        'teamId': teamId,
        'rotationSetup': rotationSetup?.toJson(),
        'rotationIsOnLeft': rotationIsOnLeft,
        'coaches': coaches.map((coach) => coach.toJson()).toList(),
        'players': players.map((player) => player.toJson()).toList(),
        'events': events.map((event) => event.toJson()).toList(),
        'stopwatchElapsedMillis': stopwatchElapsed.inMilliseconds,
        'stopwatchRunning': stopwatchRunning,
        'stopwatchStartedAtMillis': stopwatchStartedAt?.millisecondsSinceEpoch,
      };

  static MatchGame fromJson(Map<String, dynamic> data) {
    final playersData = data['players'];
    final eventsData = data['events'];
    final createdAtMillis = data['createdAtMillis'];
    final matchDateTimeMillis = data['matchDateTimeMillis'];
    final fallbackMatchDateTime = matchDateTimeMillis is num
        ? DateTime.fromMillisecondsSinceEpoch(matchDateTimeMillis.toInt())
        : DateTime.now();

    final players = playersData is List
        ? playersData
            .whereType<Map>()
            .map(
                (item) => MatchPlayer.fromJson(Map<String, dynamic>.from(item)))
            .toList()
        : <MatchPlayer>[];
    final events = eventsData is List
        ? eventsData
            .whereType<Map>()
            .map((item) => MatchEvent.fromJson(Map<String, dynamic>.from(item)))
            .toList()
        : <MatchEvent>[];
    final coachesData = data['coaches'];
    final coaches = coachesData is List
        ? coachesData
            .whereType<Map>()
            .map((item) => MatchCoach.fromJson(Map<String, dynamic>.from(item)))
            .toList()
        : data['coachId'] is num
            ? <MatchCoach>[
                MatchCoach(
                  id: (data['coachId'] as num).toInt(),
                  name: data['coachName'] is String
                      ? data['coachName'] as String
                      : '',
                ),
              ]
            : <MatchCoach>[];

    final stopwatchElapsedMillis = data['stopwatchElapsedMillis'];
    final stopwatchStartedAtMillis = data['stopwatchStartedAtMillis'];

    return MatchGame(
      id: data['id'] is num ? (data['id'] as num).toInt() : 0,
      createdAt: createdAtMillis is num
          ? DateTime.fromMillisecondsSinceEpoch(createdAtMillis.toInt())
          : DateTime.now(),
      location: data['location'] is String ? data['location'] as String : '',
      opponentTeam:
          data['opponentTeam'] is String ? data['opponentTeam'] as String : '',
      matchDateTime: fallbackMatchDateTime,
      matchTag: data['matchTag'] is String ? data['matchTag'] as String : '',
      matchType: data['matchType'] is String
          ? data['matchType'] as String
          : 'Freundschaftsspiel',
      matchReport:
          data['matchReport'] is String ? data['matchReport'] as String : '',
      league: data['league'] is String ? data['league'] as String : '',
      teamId: data['teamId'] is num ? (data['teamId'] as num).toInt() : null,
      rotationSetup: ScoreboardRotationState.fromJson(data['rotationSetup']),
      rotationIsOnLeft: data['rotationIsOnLeft'] is bool
          ? data['rotationIsOnLeft'] as bool
          : true,
      coaches: coaches,
      players: players,
      events: events,
      stopwatchElapsed: stopwatchElapsedMillis is num
          ? Duration(milliseconds: stopwatchElapsedMillis.toInt())
          : Duration.zero,
      stopwatchRunning: data['stopwatchRunning'] is bool
          ? data['stopwatchRunning'] as bool
          : false,
      stopwatchStartedAt: stopwatchStartedAtMillis is num
          ? DateTime.fromMillisecondsSinceEpoch(
              stopwatchStartedAtMillis.toInt())
          : null,
    );
  }
}

class CategoryStatisticNode {
  const CategoryStatisticNode({
    required this.label,
    required this.depth,
    required this.pointsCount,
    required this.errorsCount,
    required this.pointsByPlayer,
    required this.errorsByPlayer,
    required this.children,
  });

  final String label;
  final int depth;
  final int pointsCount;
  final int errorsCount;
  final Map<int?, int> pointsByPlayer;
  final Map<int?, int> errorsByPlayer;
  final List<CategoryStatisticNode> children;

  bool get hasData =>
      pointsCount > 0 ||
      errorsCount > 0 ||
      children.any((child) => child.hasData);
}

class _MutableCategoryStatisticNode {
  _MutableCategoryStatisticNode(this.label, this.depth);

  final String label;
  final int depth;
  int pointsCount = 0;
  int errorsCount = 0;
  final Map<int?, int> pointsByPlayer = <int?, int>{};
  final Map<int?, int> errorsByPlayer = <int?, int>{};
  final Map<String, _MutableCategoryStatisticNode> children =
      <String, _MutableCategoryStatisticNode>{};

  bool get hasCounts =>
      pointsCount > 0 ||
      errorsCount > 0 ||
      children.values.any((child) => child.hasCounts);

  CategoryStatisticNode freeze() {
    return CategoryStatisticNode(
      label: label,
      depth: depth,
      pointsCount: pointsCount,
      errorsCount: errorsCount,
      pointsByPlayer: Map<int?, int>.unmodifiable(pointsByPlayer),
      errorsByPlayer: Map<int?, int>.unmodifiable(errorsByPlayer),
      children: children.values
          .where((child) => child.hasCounts)
          .map((child) => child.freeze())
          .toList(),
    );
  }
}

List<CategoryStatisticNode> categoryStatisticsTree(
    List<MatchEvent> events, List<MatchPlayer> players,
    {String? kind}) {
  final knownPlayerIds = players.map((player) => player.id).toSet();
  final root = _MutableCategoryStatisticNode('Gesamt', 0);

  void seedSchema(
    _MutableCategoryStatisticNode parent,
    List<_ScoringCategory> categories,
  ) {
    for (final category in categories) {
      final child = parent.children.putIfAbsent(
        category.label,
        () => _MutableCategoryStatisticNode(category.label, parent.depth + 1),
      );
      seedSchema(child, category.children);
    }
  }

  if (kind == null || kind == 'point') seedSchema(root, _pointCategorySchema);
  if (kind == null || kind == 'error') seedSchema(root, _errorCategorySchema);
  for (final event in events) {
    if (event.kind != 'point' && event.kind != 'error') continue;
    if (kind != null && event.kind != kind) continue;
    final scorerIds = event.scorerIds.where(knownPlayerIds.contains).toSet();
    final buckets = scorerIds.isEmpty ? <int?>[null] : scorerIds.cast<int?>();
    final segments = <String>[];
    for (final categoryPart in event.category.split(' · ')) {
      final separator = categoryPart.indexOf(':');
      final category =
          (separator < 0 ? categoryPart : categoryPart.substring(0, separator))
              .trim();
      if (category.isNotEmpty) segments.add(category);
      if (separator >= 0) {
        final detail = categoryPart.substring(separator + 1).trim();
        if (detail.isNotEmpty) segments.add(detail);
      }
    }
    if (segments.isEmpty) segments.add('Sonstiges');

    final ancestors = <_MutableCategoryStatisticNode>[root];
    var parent = root;
    for (final segment in segments) {
      parent = parent.children.putIfAbsent(
        segment,
        () => _MutableCategoryStatisticNode(segment, parent.depth + 1),
      );
      ancestors.add(parent);
    }
    for (final ancestor in ancestors) {
      final Map<int?, int> values;
      if (event.kind == 'point') {
        ancestor.pointsCount++;
        values = ancestor.pointsByPlayer;
      } else {
        ancestor.errorsCount++;
        values = ancestor.errorsByPlayer;
      }
      for (final playerId in buckets) {
        values.update(playerId, (count) => count + 1, ifAbsent: () => 1);
      }
    }
  }
  return [root.freeze()];
}

int compareMatchesByGameTime(MatchGame first, MatchGame second) {
  final gameTimeOrder = second.matchDateTime.compareTo(first.matchDateTime);
  return gameTimeOrder != 0
      ? gameTimeOrder
      : second.createdAt.compareTo(first.createdAt);
}

List<MatchGame> filterMatchesForOverview(
  List<MatchGame> matches, {
  String query = '',
  String opponent = '',
  String location = '',
  String player = '',
}) {
  final queryText = query.trim().toLowerCase();
  final opponentQuery = opponent.trim().toLowerCase();
  final locationQuery = location.trim().toLowerCase();
  final playerQuery = player.trim().toLowerCase();
  return matches.where((match) {
    if (queryText.isNotEmpty) {
      final searchableText = <String>[
        match.opponentTeam,
        match.location,
        match.matchTag,
        match.matchType,
        match.league,
        match.matchDateTime.toIso8601String(),
        match.rotationSetup?.left.name ?? '',
        match.rotationSetup?.right.name ?? '',
        ...match.coaches.map((entry) => entry.name),
        ...match.players.map((entry) => '${entry.name} ${entry.number}'),
        ...match.events.expand((event) => <String>[
              event.playerName,
              event.category,
              if (event.replacedPlayerName != null) event.replacedPlayerName!,
            ]),
      ].join(' ').toLowerCase();
      if (!searchableText.contains(queryText)) return false;
    }
    if (opponentQuery.isNotEmpty &&
        !match.opponentTeam.toLowerCase().contains(opponentQuery)) {
      return false;
    }
    if (locationQuery.isNotEmpty &&
        !match.location.toLowerCase().contains(locationQuery)) {
      return false;
    }
    if (playerQuery.isNotEmpty) {
      final names = <String>[
        ...match.players.map((entry) => entry.name),
        ...match.events.expand((event) => <String>[
              event.playerName,
              if (event.replacedPlayerName != null) event.replacedPlayerName!,
            ]),
      ];
      if (!names.any((name) => name.toLowerCase().contains(playerQuery))) {
        return false;
      }
    }
    return true;
  }).toList();
}

class MatchSetResult {
  const MatchSetResult({
    required this.us,
    required this.opponent,
    required this.isFinished,
  });

  final int us;
  final int opponent;
  final bool isFinished;
}

const String matchScoreCorrectionKind = 'score_correction';

({int us, int opponent}) matchScoreAfterEvent(
    MatchEvent event, int us, int opponent) {
  switch (event.kind) {
    case 'point':
      return (us: us + 1, opponent: opponent);
    case 'error':
      return (us: us, opponent: opponent + 1);
    case matchScoreCorrectionKind:
      final correctedUs = event.correctedUs;
      final correctedOpponent = event.correctedOpponent;
      if (correctedUs == null ||
          correctedOpponent == null ||
          correctedUs < 0 ||
          correctedOpponent < 0) {
        throw const FormatException('Ungültige Punktestandkorrektur.');
      }
      return (us: correctedUs, opponent: correctedOpponent);
    default:
      return (us: us, opponent: opponent);
  }
}

bool matchSetScoreIsFinished(int us, int opponent) =>
    (us >= 25 && us - opponent >= 2) ||
    (opponent >= 25 && opponent - us >= 2);

MatchGame recordMatchEvent(MatchGame match, MatchEvent event,
    {DateTime? recordedAt}) {
  final now = recordedAt ?? DateTime.now();
  final previousSets = computeMatchSetResults(match);
  final isScore = event.kind == 'point' ||
      event.kind == 'error' ||
      (event.kind == matchScoreCorrectionKind &&
          ((event.correctedUs ?? 0) > 0 ||
              (event.correctedOpponent ?? 0) > 0));
  final isFirstScore =
      isScore && (previousSets.isEmpty || previousSets.last.isFinished);
  var updated = match.copyWith(events: [...match.events, event]);
  if (isFirstScore && !updated.stopwatchRunning) {
    updated = updated.copyWith(
      stopwatchRunning: true,
      stopwatchStartedAt: now,
    );
  }
  final finishedSets =
      computeMatchSetResults(updated).where((set) => set.isFinished).length;
  final setEnded =
      finishedSets > previousSets.where((set) => set.isFinished).length;
  if ((setEnded || event.kind == 'match_end') && updated.stopwatchRunning) {
    final startedAt = updated.stopwatchStartedAt;
    final elapsed = startedAt == null || now.isBefore(startedAt)
        ? Duration.zero
        : now.difference(startedAt);
    updated = updated.copyWith(
      stopwatchElapsed: updated.stopwatchElapsed + elapsed,
      stopwatchRunning: false,
      clearStopwatchStartedAt: true,
    );
  }
  return updated;
}

bool matchIsEnded(MatchGame match) =>
    match.events.any((event) => event.kind == 'match_end');

DateTime matchEndOccurredAt(MatchGame match, DateTime requestedAt) {
  final lastAction = lastMatchActionEvent(match);
  if (lastAction == null) return requestedAt;
  final latestReasonableEnd =
      lastAction.occurredAt.add(const Duration(minutes: 5));
  return requestedAt.isAfter(latestReasonableEnd)
      ? latestReasonableEnd
      : requestedAt;
}

DateTime updateMatchEventDateTime(
  DateTime current, {
  DateTime? date,
  TimeOfDay? time,
}) =>
    DateTime(
      date?.year ?? current.year,
      date?.month ?? current.month,
      date?.day ?? current.day,
      time?.hour ?? current.hour,
      time?.minute ?? current.minute,
    );

int nextMatchEventId(MatchGame match) {
  var maximumId = 0;
  for (final event in match.events) {
    if (event.id > maximumId) maximumId = event.id;
  }
  return maximumId + 1;
}

List<MatchSetResult> computeMatchSetResults(MatchGame match) {
  final sortedEvents = List<MatchEvent>.from(match.events)
    ..sort((first, second) {
      final timeOrder = first.occurredAt.compareTo(second.occurredAt);
      return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
    });

  final sets = <MatchSetResult>[];
  var us = 0;
  var opponent = 0;
  for (final event in sortedEvents) {
    final score = matchScoreAfterEvent(event, us, opponent);
    us = score.us;
    opponent = score.opponent;
    if (event.kind == _manualSetEndKind && (us > 0 || opponent > 0)) {
      sets.add(MatchSetResult(us: us, opponent: opponent, isFinished: true));
      us = 0;
      opponent = 0;
      continue;
    }
    if (matchSetScoreIsFinished(us, opponent)) {
      sets.add(MatchSetResult(us: us, opponent: opponent, isFinished: true));
      us = 0;
      opponent = 0;
    }
  }
  if (us > 0 || opponent > 0) {
    sets.add(MatchSetResult(us: us, opponent: opponent, isFinished: false));
  }
  return sets;
}

({int team, int opponent}) currentSetTimeoutCounts(MatchGame match) {
  final events = List<MatchEvent>.from(match.events)
    ..sort((first, second) {
      final timeOrder = first.occurredAt.compareTo(second.occurredAt);
      return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
    });
  var teamTimeouts = 0;
  var opponentTimeouts = 0;
  var teamScore = 0;
  var opponentScore = 0;

  for (final event in events) {
    if (event.kind == _timeoutKind) {
      if (event.category == 'Team') teamTimeouts++;
      if (event.category == 'Gegner') opponentTimeouts++;
      continue;
    }
    if (event.kind == _manualSetEndKind) {
      teamTimeouts = 0;
      opponentTimeouts = 0;
      teamScore = 0;
      opponentScore = 0;
      continue;
    }
    if (event.kind != 'point' &&
        event.kind != 'error' &&
        event.kind != matchScoreCorrectionKind) {
      continue;
    }
    final score = matchScoreAfterEvent(event, teamScore, opponentScore);
    teamScore = score.us;
    opponentScore = score.opponent;
    final setFinished = matchSetScoreIsFinished(teamScore, opponentScore);
    if (setFinished) {
      teamTimeouts = 0;
      opponentTimeouts = 0;
      teamScore = 0;
      opponentScore = 0;
    }
  }
  return (team: teamTimeouts, opponent: opponentTimeouts);
}

bool matchNeedsNextSetLineup(MatchGame match) {
  if (match.rotationSetup == null ||
      computeMatchSetResults(match).lastOrNull?.isFinished != true) {
    return false;
  }
  final events = List<MatchEvent>.from(match.events)
    ..sort((first, second) {
      final timeOrder = first.occurredAt.compareTo(second.occurredAt);
      return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
    });
  final lastSetEvent = events
      .where((event) =>
          event.kind == 'point' ||
          event.kind == 'error' ||
          event.kind == matchScoreCorrectionKind ||
          event.kind == _manualSetEndKind)
      .lastOrNull;
  final lastLineup = events.where((event) => event.kind == 'lineup').lastOrNull;
  if (lastSetEvent == null || lastLineup == null) return true;
  final timeOrder = lastLineup.occurredAt.compareTo(lastSetEvent.occurredAt);
  return timeOrder < 0 || (timeOrder == 0 && lastLineup.id < lastSetEvent.id);
}

bool matchNeedsStartingServeChoice(MatchGame match) {
  final events = List<MatchEvent>.from(match.events)
    ..sort((first, second) {
      final timeOrder = first.occurredAt.compareTo(second.occurredAt);
      return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
    });
  final lastSetEvent = events
      .where((event) =>
          event.kind == 'point' ||
          event.kind == 'error' ||
          event.kind == matchScoreCorrectionKind ||
          event.kind == _manualSetEndKind)
      .lastOrNull;
  if (lastSetEvent != null &&
      computeMatchSetResults(match).lastOrNull?.isFinished != true) {
    return currentMatchServe(match).side == -1;
  }
  final lastLineup = events.where((event) => event.kind == 'lineup').lastOrNull;
  final lastServeChoice =
      events.where((event) => event.kind == 'serving_side').lastOrNull;
  if (lastSetEvent == null && lastLineup == null && lastServeChoice == null) {
    return match.rotationSetup?.servingSide != 0 &&
        match.rotationSetup?.servingSide != 1;
  }
  final startMarker = lastLineup == null ||
          (lastSetEvent != null &&
              (lastSetEvent.occurredAt.isAfter(lastLineup.occurredAt) ||
                  (lastSetEvent.occurredAt == lastLineup.occurredAt &&
                      lastSetEvent.id > lastLineup.id)))
      ? lastSetEvent
      : lastLineup;
  if (startMarker == null) return lastServeChoice == null;
  if (lastServeChoice == null ||
      lastServeChoice.occurredAt.isBefore(startMarker.occurredAt) ||
      (lastServeChoice.occurredAt == startMarker.occurredAt &&
          lastServeChoice.id < startMarker.id)) {
    if (identical(startMarker, lastLineup)) {
      final side = lastLineup?.rotationState?.servingSide;
      return side != 0 && side != 1;
    }
    return true;
  }
  final timeOrder =
      lastServeChoice.occurredAt.compareTo(startMarker.occurredAt);
  return timeOrder < 0 ||
      (timeOrder == 0 && lastServeChoice.id < startMarker.id);
}

ScoreboardRotationState rotationWithMatchRoster(
  ScoreboardRotationState rotation,
  MatchGame match, {
  required String Function(MatchPlayer player) displayPlayerName,
}) {
  final rosterIds = rotation.left.players.map((player) => player.id).toSet();
  final players = <RotationPlayer>[
    ...rotation.left.players,
    for (final player in match.players)
      if (!rosterIds.contains('match-${player.id}'))
        RotationPlayer(
          id: 'match-${player.id}',
          name: displayPlayerName(player),
          number: player.number > 0 ? player.number : null,
        ),
  ];
  return rotation.copyWith(left: rotation.left.copyWith(players: players));
}

class MatchQuickPlayerStats {
  const MatchQuickPlayerStats({
    required this.player,
    required this.points,
    required this.errors,
    this.mostCommonError,
  });

  final MatchPlayer player;
  final int points;
  final int errors;
  final String? mostCommonError;
}

List<MatchQuickPlayerStats> quickMatchPlayerStats(MatchGame match) {
  final sortedEvents = List<MatchEvent>.from(match.events)
    ..sort((first, second) {
      final timeOrder = first.occurredAt.compareTo(second.occurredAt);
      return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
    });
  final playerIds = match.players.map((player) => player.id).toSet();
  final points = <int, int>{};
  final errors = <int, int>{};
  final errorCategories = <int, Map<String, int>>{};
  var teamScore = 0;
  var opponentScore = 0;

  void resetSet() {
    points.clear();
    errors.clear();
    errorCategories.clear();
    teamScore = 0;
    opponentScore = 0;
  }

  for (final event in sortedEvents) {
    if (event.kind == _manualSetEndKind) {
      resetSet();
      continue;
    }
    if (event.kind == matchScoreCorrectionKind) {
      final score = matchScoreAfterEvent(event, teamScore, opponentScore);
      teamScore = score.us;
      opponentScore = score.opponent;
      if (matchSetScoreIsFinished(teamScore, opponentScore)) resetSet();
      continue;
    }
    if (event.kind != 'point' && event.kind != 'error') continue;
    final isPoint = event.kind == 'point';
    if (isPoint) {
      teamScore++;
    } else {
      opponentScore++;
    }
    for (final scorerId in event.scorerIds.where(playerIds.contains)) {
      if (isPoint) {
        points.update(scorerId, (count) => count + 1, ifAbsent: () => 1);
      } else {
        errors.update(scorerId, (count) => count + 1, ifAbsent: () => 1);
        final category = event.category.split(' · ').first;
        final categories = errorCategories.putIfAbsent(
          scorerId,
          () => <String, int>{},
        );
        categories.update(category, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    final setFinished = matchSetScoreIsFinished(teamScore, opponentScore);
    if (setFinished) resetSet();
  }

  final results = match.players.map((player) {
    final categories = errorCategories[player.id] ?? const <String, int>{};
    final mostCommonError = categories.entries.toList()
      ..sort((first, second) => second.value.compareTo(first.value));
    return MatchQuickPlayerStats(
      player: player,
      points: points[player.id] ?? 0,
      errors: errors[player.id] ?? 0,
      mostCommonError:
          mostCommonError.isEmpty ? null : mostCommonError.first.key,
    );
  }).toList()
    ..sort((first, second) {
      final errorsOrder = second.errors.compareTo(first.errors);
      if (errorsOrder != 0) return errorsOrder;
      return first.player.number.compareTo(second.player.number);
    });
  return results;
}

List<MatchSetResult> matchScoringDisplaySets(List<MatchSetResult> sets) {
  if (sets.isEmpty || sets.last.isFinished) {
    return <MatchSetResult>[
      ...sets,
      const MatchSetResult(us: 0, opponent: 0, isFinished: false),
    ];
  }
  return sets;
}

class MatchTimeRange {
  const MatchTimeRange({required this.start, required this.end});

  final DateTime start;
  final DateTime end;

  int get durationMilliseconds {
    final duration = end.difference(start).inMilliseconds;
    return duration > 0 ? duration : const Duration(minutes: 1).inMilliseconds;
  }
}

List<MatchTimeRange> matchTimeRangesFor(List<MatchGame> matches) {
  final ranges = <MatchTimeRange>[];
  for (final match in matches) {
    final times = match.events.map((event) => event.occurredAt).toList()
      ..sort();
    final start = times.firstOrNull ?? match.matchDateTime;
    final rawEnd = times.lastOrNull ?? start;
    final end =
        rawEnd.isAfter(start) ? rawEnd : start.add(const Duration(minutes: 1));
    ranges.add(MatchTimeRange(start: start, end: end));
  }
  ranges.sort((first, second) => first.start.compareTo(second.start));
  return ranges;
}

class MatchTrendSample {
  const MatchTrendSample({
    required this.time,
    required this.points,
    required this.errors,
    required this.opponentErrors,
    this.matchIndex = 0,
    this.beginsMatch = false,
    this.playerOnCourt,
    this.playerInMatchRoster,
    this.setNumber,
    this.endsSet = false,
    this.endsMatch = false,
  });

  final DateTime time;
  final int points;
  final int errors;
  final int opponentErrors;
  final int matchIndex;
  final bool beginsMatch;
  final bool? playerOnCourt;
  final bool? playerInMatchRoster;
  final int? setNumber;
  final bool endsSet;
  final bool endsMatch;
}

List<MatchTrendSample> matchPlayerTrendSamples(
  MatchGame combinedMatch,
  List<MatchGame> sourceMatches,
  int combinedPlayerId, {
  bool resetPerMatch = false,
}) {
  final combinedPlayer = combinedMatch.players
      .where((player) => player.id == combinedPlayerId)
      .firstOrNull;
  if (combinedPlayer == null) return const <MatchTrendSample>[];

  MatchPlayer? sourcePlayerFor(MatchGame sourceMatch) {
    return sourceMatch.players.where((sourcePlayer) {
      if (combinedPlayer.teamPlayerId != null &&
          sourcePlayer.teamPlayerId != null) {
        return sourcePlayer.teamPlayerId == combinedPlayer.teamPlayerId &&
            combinedPlayer.sourceTeamId ==
                (sourceMatch.teamId ?? sourcePlayer.sourceTeamId);
      }
      return sourcePlayer.name.trim().toLowerCase() ==
          combinedPlayer.name.trim().toLowerCase();
    }).firstOrNull;
  }

  final orderedMatches = sourceMatches
      .map((sourceMatch) => (
            match: sourceMatch,
            range: matchTimeRangesFor([sourceMatch]).single,
          ))
      .toList()
    ..sort((first, second) => first.range.start.compareTo(second.range.start));

  var points = 0;
  var errors = 0;
  var opponentErrors = 0;
  final samples = <MatchTrendSample>[];
  for (var matchIndex = 0; matchIndex < orderedMatches.length; matchIndex++) {
    if (resetPerMatch) {
      points = 0;
      errors = 0;
      opponentErrors = 0;
    }
    final entry = orderedMatches[matchIndex];
    final sourceMatch = entry.match;
    final range = entry.range;
    final sourcePlayer = sourcePlayerFor(sourceMatch);
    final events = List<MatchEvent>.from(sourceMatch.events)
      ..sort((first, second) {
        final timeOrder = first.occurredAt.compareTo(second.occurredAt);
        return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
      });
    final rotation = sourceMatch.rotationSetup;

    bool eventBelongsToPlayer(MatchEvent event) {
      if (sourcePlayer != null && event.scorerIds.contains(sourcePlayer.id)) {
        return true;
      }
      if ((event.kind == 'point' || event.kind == 'error') &&
          event.scorerIds.isNotEmpty) {
        return false;
      }
      bool nameMatches(String? name, int? number) =>
          name?.trim().toLowerCase() ==
              combinedPlayer.name.trim().toLowerCase() &&
          (number == null || number == 0 || number == combinedPlayer.number);
      return nameMatches(event.playerName, event.playerNumber) ||
          nameMatches(event.replacedPlayerName, event.replacedPlayerNumber);
    }

    final hasRecordedParticipation = events.any(eventBelongsToPlayer);

    Set<int> playerIdsOnCourt(RotationTeamState? team) {
      if (team == null) return <int>{};
      final ids = <int>{};
      for (final rotationId in team.positions.whereType<String>()) {
        final rotationPlayer =
            team.players.where((player) => player.id == rotationId).firstOrNull;
        final matchPlayer = sourceMatch.players.where((player) {
          if (rotationId == 'match-${player.id}') return true;
          return rotationPlayer != null &&
              player.name.trim().toLowerCase() ==
                  rotationPlayer.name.trim().toLowerCase() &&
              (rotationPlayer.number == null ||
                  rotationPlayer.number == player.number);
        }).firstOrNull;
        if (matchPlayer != null) ids.add(matchPlayer.id);
      }
      return ids;
    }

    final initialOnCourtPlayerIds = playerIdsOnCourt(rotation?.left);
    final wasEverOnCourt = sourcePlayer != null &&
        (initialOnCourtPlayerIds.contains(sourcePlayer.id) ||
            events.any((event) {
              if (event.kind == 'substitution' &&
                  event.playerId == sourcePlayer.id) {
                return true;
              }
              return event.kind == 'lineup' &&
                  event.rotationState != null &&
                  playerIdsOnCourt(event.rotationState!.left)
                      .contains(sourcePlayer.id);
            }));
    final playerInMatchRoster = rotation == null
        ? sourcePlayer != null || hasRecordedParticipation
        : wasEverOnCourt || hasRecordedParticipation;
    var onCourtPlayerIds = Set<int>.from(initialOnCourtPlayerIds);
    final playedInSet = <int, bool>{};
    var ourSetScore = 0;
    var opponentSetScore = 0;
    var setNumber = 1;

    bool playerIsOnCourt() {
      if (rotation != null && sourcePlayer != null) {
        return onCourtPlayerIds.contains(sourcePlayer.id);
      }
      return playedInSet[setNumber] ?? false;
    }

    void applyRotationEvent(MatchEvent event, Set<int> ids) {
      if (event.kind == 'lineup' && event.rotationState != null) {
        ids
          ..clear()
          ..addAll(playerIdsOnCourt(event.rotationState!.left));
      } else if (event.kind == 'substitution') {
        if (event.replacedPlayerId != null) {
          ids.remove(event.replacedPlayerId);
        }
        if (event.playerId != null) ids.add(event.playerId!);
      }
    }

    bool setFinishedFor(MatchEvent event, int us, int opponent) =>
        event.kind == _manualSetEndKind || matchSetScoreIsFinished(us, opponent);

    var scanSetNumber = 1;
    var scanUs = 0;
    var scanOpponent = 0;
    for (final event in events) {
      if (eventBelongsToPlayer(event) &&
          (event.kind == 'point' || event.kind == 'error')) {
        playedInSet[scanSetNumber] = true;
      }
      final score = matchScoreAfterEvent(event, scanUs, scanOpponent);
      scanUs = score.us;
      scanOpponent = score.opponent;
      if (setFinishedFor(event, scanUs, scanOpponent)) {
        scanSetNumber++;
        scanUs = 0;
        scanOpponent = 0;
      }
    }

    samples.add(MatchTrendSample(
      time: range.start,
      points: points,
      errors: errors,
      opponentErrors: opponentErrors,
      matchIndex: matchIndex,
      beginsMatch: true,
      playerOnCourt: playerIsOnCourt(),
      playerInMatchRoster: playerInMatchRoster,
      setNumber: setNumber,
    ));
    for (final event in events) {
      applyRotationEvent(event, onCourtPlayerIds);

      if (eventBelongsToPlayer(event)) {
        if (event.kind == 'point') {
          points++;
        } else if (event.kind == 'error') {
          errors++;
        }
      }
      final score = matchScoreAfterEvent(event, ourSetScore, opponentSetScore);
      ourSetScore = score.us;
      opponentSetScore = score.opponent;
      final setFinished = setFinishedFor(event, ourSetScore, opponentSetScore);
      samples.add(MatchTrendSample(
        time: event.occurredAt,
        points: points,
        errors: errors,
        opponentErrors: opponentErrors,
        matchIndex: matchIndex,
        playerOnCourt: playerIsOnCourt(),
        playerInMatchRoster: playerInMatchRoster,
        setNumber: setNumber,
        endsSet: setFinished,
      ));
      if (setFinished) {
        setNumber++;
        ourSetScore = 0;
        opponentSetScore = 0;
        samples.add(MatchTrendSample(
          time: event.occurredAt,
          points: points,
          errors: errors,
          opponentErrors: opponentErrors,
          matchIndex: matchIndex,
          playerOnCourt: playerIsOnCourt(),
          playerInMatchRoster: playerInMatchRoster,
          setNumber: setNumber,
        ));
      }
    }
    samples.add(MatchTrendSample(
      time: range.end,
      points: points,
      errors: errors,
      opponentErrors: opponentErrors,
      matchIndex: matchIndex,
      playerOnCourt: playerIsOnCourt(),
      playerInMatchRoster: playerInMatchRoster,
      setNumber: setNumber,
      endsMatch: true,
    ));
  }
  return samples;
}

List<MatchTrendSample> matchComparisonTrendSamples(
  List<MatchGame> sourceMatches,
) {
  final matches = List<MatchGame>.from(sourceMatches)
    ..sort((first, second) => compareMatchesByGameTime(second, first));
  final samples = <MatchTrendSample>[];
  for (var matchIndex = 0; matchIndex < matches.length; matchIndex++) {
    final match = matches[matchIndex];
    final range = matchTimeRangesFor([match]).single;
    final events = match.events
        .where((event) =>
            event.kind == 'point' ||
            event.kind == 'error' ||
            event.kind == matchScoreCorrectionKind ||
            event.kind == _manualSetEndKind)
        .toList()
      ..sort((first, second) {
        final timeOrder = first.occurredAt.compareTo(second.occurredAt);
        return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
      });
    var points = 0;
    var errors = 0;
    var opponentErrors = 0;
    var ourSetScore = 0;
    var opponentSetScore = 0;
    var setNumber = 1;
    samples.add(
      MatchTrendSample(
        time: range.start,
        points: 0,
        errors: 0,
        opponentErrors: 0,
        matchIndex: matchIndex,
        beginsMatch: true,
        setNumber: setNumber,
      ),
    );
    for (final event in events) {
      if (event.kind == 'point') {
        points++;
        if (event.isOpponentError) opponentErrors++;
      } else if (event.kind == 'error') {
        errors++;
      }
      final score = matchScoreAfterEvent(event, ourSetScore, opponentSetScore);
      ourSetScore = score.us;
      opponentSetScore = score.opponent;
      final endsSet = event.kind == _manualSetEndKind ||
          matchSetScoreIsFinished(ourSetScore, opponentSetScore);
      samples.add(
        MatchTrendSample(
          time: event.occurredAt,
          points: points,
          errors: errors,
          opponentErrors: opponentErrors,
          matchIndex: matchIndex,
          setNumber: setNumber,
          endsSet: endsSet,
        ),
      );
      if (endsSet) {
        setNumber++;
        ourSetScore = 0;
        opponentSetScore = 0;
      }
    }
    samples.add(
      MatchTrendSample(
        time: range.end,
        points: points,
        errors: errors,
        opponentErrors: opponentErrors,
        matchIndex: matchIndex,
        setNumber: setNumber,
        endsMatch: true,
      ),
    );
  }
  return samples;
}

double compressedMatchTimelinePosition(
  DateTime time,
  List<MatchTimeRange> ranges,
) {
  if (ranges.isEmpty) return time.millisecondsSinceEpoch.toDouble();
  var offset = 0.0;
  for (final range in ranges) {
    final duration = range.durationMilliseconds;
    if (time.isBefore(range.start)) return offset;
    if (!time.isAfter(range.end)) {
      final elapsed = range.start == range.end
          ? duration
          : time.difference(range.start).inMilliseconds;
      return offset + elapsed;
    }
    offset += duration;
  }
  return offset;
}

int compareStatisticsPlayers(MatchPlayer first, MatchPlayer second) {
  int rank(MatchPlayer player) {
    if (player.id == _teamScorerId ||
        player.name.trim().toLowerCase() == 'mannschaft') {
      return 0;
    }
    if (player.id == _unknownScorerId ||
        player.name.trim().toLowerCase() == 'unbekannt') {
      return 2;
    }
    return 1;
  }

  final rankComparison = rank(first).compareTo(rank(second));
  if (rankComparison != 0) return rankComparison;
  if (rank(first) == 1) {
    return first.name.trim().toLowerCase().compareTo(
          second.name.trim().toLowerCase(),
        );
  }
  return 0;
}

MatchGame combineMatchesForStatistics(List<MatchGame> matches) {
  if (matches.isEmpty) {
    throw ArgumentError.value(matches, 'matches', 'Must not be empty');
  }

  final playersByKey = <String, MatchPlayer>{};
  final combinedPlayers = <MatchPlayer>[];
  final combinedEvents = <MatchEvent>[];

  for (final match in matches) {
    final playerIds = <int, int>{};
    for (final player in match.players) {
      final identity = player.teamPlayerId != null
          ? 'team:${match.teamId}:${player.teamPlayerId}'
          : 'name:${player.name.trim().toLowerCase()}';
      var combinedPlayer = playersByKey[identity];
      if (combinedPlayer == null) {
        combinedPlayer = MatchPlayer(
          id: combinedPlayers.length + 1,
          name: player.name,
          number: player.number,
          teamPlayerId: player.teamPlayerId,
          sourceTeamId: player.sourceTeamId,
        );
        playersByKey[identity] = combinedPlayer;
        combinedPlayers.add(combinedPlayer);
      }
      playerIds[player.id] = combinedPlayer.id;
    }

    for (final event in match.events) {
      final combinedScorerIds = <int>[];
      for (final scorerId in event.scorerIds) {
        if (scorerId == _unknownScorerId || scorerId == _teamScorerId) {
          final specialKey = 'special:$scorerId';
          var specialPlayer = playersByKey[specialKey];
          if (specialPlayer == null) {
            specialPlayer = MatchPlayer(
              id: combinedPlayers.length + 1,
              name: event.playerName,
              number: 0,
            );
            playersByKey[specialKey] = specialPlayer;
            combinedPlayers.add(specialPlayer);
          }
          combinedScorerIds.add(specialPlayer.id);
        } else {
          final combinedScorerId = playerIds[scorerId];
          if (combinedScorerId != null) {
            combinedScorerIds.add(combinedScorerId);
          }
        }
      }
      final combinedPlayerId = event.playerId == null
          ? null
          : combinedScorerIds.isNotEmpty
              ? combinedScorerIds.first
              : playerIds[event.playerId];
      combinedEvents.add(
        MatchEvent(
          id: combinedEvents.length + 1,
          playerId: combinedPlayerId,
          playerIds: combinedScorerIds,
          playerName: event.playerName,
          playerNumber: event.playerNumber,
          kind: event.kind,
          category: event.category,
          occurredAt: event.occurredAt,
          rotationPosition: event.rotationPosition,
          replacedPlayerId: event.replacedPlayerId == null
              ? null
              : playerIds[event.replacedPlayerId],
          replacedPlayerName: event.replacedPlayerName,
          replacedPlayerNumber: event.replacedPlayerNumber,
          correctedUs: event.correctedUs,
          correctedOpponent: event.correctedOpponent,
        ),
      );
    }
  }

  combinedPlayers.sort(compareStatisticsPlayers);
  final firstMatch = matches.first;
  return MatchGame(
    id: -1,
    createdAt: firstMatch.createdAt,
    location: '',
    opponentTeam: '${matches.length} Spiele',
    matchDateTime: firstMatch.matchDateTime,
    matchTag: '',
    matchType: 'Zusammenfassung',
    players: combinedPlayers,
    events: combinedEvents,
  );
}

List<String> recentOtherCategoryDetails(
  List<MatchGame> matches, {
  int limit = 10,
}) {
  final events = <({DateTime matchTime, MatchEvent event})>[
    for (final match in matches)
      for (final event in match.events)
        if (event.category.contains('Sonstiges:'))
          (matchTime: match.matchDateTime, event: event),
  ]..sort((first, second) {
      final eventTime =
          second.event.occurredAt.compareTo(first.event.occurredAt);
      if (eventTime != 0) return eventTime;
      final matchTime = second.matchTime.compareTo(first.matchTime);
      if (matchTime != 0) return matchTime;
      return second.event.id.compareTo(first.event.id);
    });

  final details = <String>[];
  final seen = <String>{};
  for (final entry in events) {
    final marker = entry.event.category.lastIndexOf('Sonstiges:');
    if (marker < 0) continue;
    final detail =
        entry.event.category.substring(marker + 'Sonstiges:'.length).trim();
    if (detail.isEmpty || !seen.add(detail.toLowerCase())) continue;
    details.add(detail);
    if (details.length >= limit) break;
  }
  return details;
}

ScoreboardRotationState? rotationAfterMatchEvents(MatchGame match) {
  final initialRotation = match.rotationSetup;
  if (initialRotation == null) return null;
  var rotation = initialRotation;
  final events = List<MatchEvent>.from(match.events)
    ..sort((a, b) {
      final timeOrder = a.occurredAt.compareTo(b.occurredAt);
      return timeOrder != 0 ? timeOrder : a.id.compareTo(b.id);
    });
  var ourScore = 0;
  var opponentScore = 0;
  for (final event in events) {
    if (event.kind == 'lineup' && event.rotationState != null) {
      rotation = event.rotationState!;
      ourScore = 0;
      opponentScore = 0;
      continue;
    }
    if (event.kind == 'manual_rotation') {
      rotation = event.rotationState ?? rotation.rotate(0);
      continue;
    }
    if (event.kind == 'serving_side') {
      rotation = event.rotationState ??
          rotation.copyWith(
            servingSide: event.category == 'Eigenes Team' ? 0 : 1,
            consecutiveServePoints: 0,
          );
      continue;
    }
    if (event.kind == 'manual_set_end') {
      ourScore = 0;
      opponentScore = 0;
      rotation = rotation.copyWith(servingSide: -1, consecutiveServePoints: 0);
      continue;
    }
    if (event.kind == 'substitution') {
      final position = event.rotationPosition;
      final playerId = event.playerId;
      if (position != null && playerId != null) {
        rotation = rotation.substitute(
          side: 0,
          position: position,
          playerId: 'match-$playerId',
        );
      }
      continue;
    }
    if (event.kind == matchScoreCorrectionKind) {
      final score = matchScoreAfterEvent(event, ourScore, opponentScore);
      ourScore = score.us;
      opponentScore = score.opponent;
      if (matchSetScoreIsFinished(ourScore, opponentScore)) {
        ourScore = 0;
        opponentScore = 0;
        rotation = rotation.copyWith(servingSide: -1, consecutiveServePoints: 0);
      }
      continue;
    }
    if (event.kind != 'point' && event.kind != 'error') continue;

    final scoringSide = event.kind == 'point' ? 0 : 1;
    rotation = rotation.afterPoint(scoringSide);
    if (scoringSide == 0) {
      ourScore++;
    } else {
      opponentScore++;
    }
    final setFinished = matchSetScoreIsFinished(ourScore, opponentScore);
    if (setFinished) {
      ourScore = 0;
      opponentScore = 0;
      rotation = rotation.copyWith(servingSide: -1, consecutiveServePoints: 0);
    }
  }
  return rotation;
}

ScoreboardRotationState? rotationAtMatchEvent(
  MatchGame match,
  MatchEvent targetEvent,
) {
  if (match.rotationSetup == null) return null;
  final matchAtEvent = _matchThroughEvent(match, targetEvent);
  return matchAtEvent == null ? null : rotationAfterMatchEvents(matchAtEvent);
}

MatchGame? _matchThroughEvent(MatchGame match, MatchEvent targetEvent) {
  final events = List<MatchEvent>.from(match.events)
    ..sort((first, second) {
      final timeOrder = first.occurredAt.compareTo(second.occurredAt);
      return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
    });
  final targetIndex = events.indexWhere((event) => event.id == targetEvent.id);
  if (targetIndex < 0) return null;
  return match.copyWith(events: events.take(targetIndex + 1).toList());
}

int startingServeSideForMatch(MatchGame match) {
  final rotation = rotationAfterMatchEvents(match);
  if (rotation != null) return rotation.servingSide;
  final choices =
      match.events.where((event) => event.kind == 'serving_side').toList()
        ..sort((first, second) {
          final timeOrder = first.occurredAt.compareTo(second.occurredAt);
          return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
        });
  final choice = choices.lastOrNull;
  return choice == null ? -1 : (choice.category == 'Gegner' ? 1 : 0);
}

({int side, int number}) currentMatchServe(MatchGame match) {
  final events = List<MatchEvent>.from(match.events)
    ..sort((first, second) {
      final timeOrder = first.occurredAt.compareTo(second.occurredAt);
      return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
    });
  var side = match.rotationSetup?.servingSide ?? -1;
  var number = 1;
  var teamScore = 0;
  var opponentScore = 0;
  for (final event in events) {
    if (event.kind == 'lineup' && event.rotationState != null) {
      side = event.rotationState!.servingSide;
      number = 1;
    } else if (event.kind == 'serving_side') {
      side = event.rotationState?.servingSide ??
          (event.category == 'Eigenes Team' ? 0 : 1);
      number = 1;
    } else if (event.kind == 'manual_set_end') {
      side = -1;
      number = 1;
      teamScore = 0;
      opponentScore = 0;
    } else if (event.kind == matchScoreCorrectionKind) {
      final score = matchScoreAfterEvent(event, teamScore, opponentScore);
      teamScore = score.us;
      opponentScore = score.opponent;
      if (matchSetScoreIsFinished(teamScore, opponentScore)) {
        side = -1;
        number = 1;
        teamScore = 0;
        opponentScore = 0;
      }
    } else if (event.kind == 'point' || event.kind == 'error') {
      final scoringSide = event.kind == 'point' ? 0 : 1;
      if (scoringSide == 0) {
        teamScore++;
      } else {
        opponentScore++;
      }
      if (side == scoringSide) {
        number++;
        if (match.rotationSetup != null &&
            usesTwoServeRotation(match.rotationSetup!.league) &&
            number > 2) {
          number = 1;
        }
      } else {
        side = scoringSide;
        number = 1;
      }
      if (matchSetScoreIsFinished(teamScore, opponentScore)) {
        side = -1;
        number = 1;
        teamScore = 0;
        opponentScore = 0;
      }
    }
  }
  return (side: side, number: number);
}

List<MatchPlayer> fieldPlayersForScoring(MatchGame match) {
  final rotation = rotationAfterMatchEvents(match);
  if (rotation == null) return match.players;
  final activeRotationIds = rotation.left.positions
      .take(rotationPlayerCount(rotation.league))
      .whereType<String>()
      .toSet();
  return match.players
      .where((player) => activeRotationIds.contains('match-${player.id}'))
      .toList();
}

MatchGame syncMatchPlayerNumbersFromTeam(MatchGame match, Team team) {
  final numbersByTeamPlayerId = <int, int>{
    for (final player in team.players)
      if (player.number != null) player.id: player.number!,
  };
  final updatedPlayers = match.players.map((player) {
    if (player.sourceTeamId != team.id) return player;
    final number = numbersByTeamPlayerId[player.teamPlayerId];
    return number == null ? player : player.copyWith(number: number);
  }).toList();
  final rotation = match.rotationSetup;
  final syncedRotation = rotation?.copyWith(
    left: rotation.left.copyWith(
      players: rotation.left.players.map((rotationPlayer) {
        final playerId = int.tryParse(
          rotationPlayer.id.replaceFirst('match-', ''),
        );
        final player = playerId == null
            ? null
            : updatedPlayers.cast<MatchPlayer?>().firstWhere(
                  (entry) => entry?.id == playerId,
                  orElse: () => null,
                );
        return player == null
            ? rotationPlayer
            : RotationPlayer(
                id: rotationPlayer.id,
                name: rotationPlayer.name,
                number: player.number,
              );
      }).toList(),
    ),
  );
  return match.copyWith(
    players: updatedPlayers,
    rotationSetup: syncedRotation,
  );
}

MatchEvent? lastMatchActionEvent(MatchGame match) {
  final actions = match.events
      .where((event) =>
          event.kind == 'point' ||
          event.kind == 'error' ||
          event.kind == matchScoreCorrectionKind ||
          event.kind == 'timeout' ||
          event.kind == 'manual_set_end' ||
          event.kind == 'substitution' ||
          event.kind == 'manual_rotation' ||
          event.kind == 'serving_side' ||
          event.kind == 'lineup' ||
          event.kind == 'match_end')
      .toList()
    ..sort((first, second) {
      final timeOrder = first.occurredAt.compareTo(second.occurredAt);
      return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
    });
  return actions.lastOrNull;
}

MatchGame undoLastMatchAction(MatchGame match) {
  final lastAction = lastMatchActionEvent(match);
  if (lastAction == null) return match;
  return match.copyWith(
    events: match.events.where((event) => event.id != lastAction.id).toList(),
  );
}

class MatchStatsState {
  const MatchStatsState({required this.matches});

  static const MatchStatsState empty = MatchStatsState(matches: <MatchGame>[]);

  final List<MatchGame> matches;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'matches': matches.map((match) => match.toJson()).toList(),
      };

  static MatchStatsState fromJson(Map<String, dynamic>? data) {
    if (data == null) return empty;

    final matchesData = data['matches'];
    final matches = matchesData is List
        ? matchesData
            .whereType<Map>()
            .map((item) => MatchGame.fromJson(Map<String, dynamic>.from(item)))
            .toList()
        : <MatchGame>[];

    return MatchStatsState(matches: matches);
  }
}

const String _timeoutKind = 'timeout';
const String _manualSetEndKind = 'manual_set_end';
const String _setStartKind = 'set_start';
const String _setEndKind = 'set_end';
const int _unknownScorerId = -1;
const int _teamScorerId = -2;
const Duration _scoringSelectionTimeout = Duration(seconds: 7);
const String _otherCategoryTimeoutResult = '__scoring_timeout__';

class _UndoScoringIntent extends Intent {
  const _UndoScoringIntent();
}

class _RedoScoringIntent extends Intent {
  const _RedoScoringIntent();
}

class _ScoringCategory {
  const _ScoringCategory(
    this.label, {
    this.children = const <_ScoringCategory>[],
    this.requiresText = false,
  });

  final String label;
  final List<_ScoringCategory> children;
  final bool requiresText;
}

const List<_ScoringCategory> _pointCategorySchema = <_ScoringCategory>[
  _ScoringCategory('Aufschlag', children: <_ScoringCategory>[
    _ScoringCategory('Ass'),
    _ScoringCategory('Netzroller'),
    _ScoringCategory('Scharf'),
    _ScoringCategory('Gegenfehler'),
    _ScoringCategory('Sonstiges', requiresText: true),
  ]),
  _ScoringCategory('Angriff', children: <_ScoringCategory>[
    _ScoringCategory('Auge / Lücke'),
    _ScoringCategory('Angriffsschlag'),
    _ScoringCategory('Gegner Annahmefehler'),
    _ScoringCategory('Zuspieler-Finte'),
    _ScoringCategory('Netzroller'),
    _ScoringCategory('Glück'),
    _ScoringCategory('Annahme'),
    _ScoringCategory('Pritsch'),
    _ScoringCategory('Bagger'),
    _ScoringCategory('Rettung'),
    _ScoringCategory('Sonstiges', requiresText: true),
  ]),
  _ScoringCategory('Block'),
  _ScoringCategory('Gegnerfehler', children: <_ScoringCategory>[
    _ScoringCategory('Aufschlagfehler'),
    _ScoringCategory('Annahmefehler'),
    _ScoringCategory('Angrifffehler'),
    _ScoringCategory('Netzfehler'),
    _ScoringCategory('Blockfehler'),
    _ScoringCategory('Provoziert'),
    _ScoringCategory('Sonstiges', requiresText: true),
  ]),
  _ScoringCategory('Sonstiges', requiresText: true),
];

const List<_ScoringCategory> _errorCategorySchema = <_ScoringCategory>[
  _ScoringCategory('Aufschlag', children: <_ScoringCategory>[
    _ScoringCategory('Ball ins seitliche Aus'),
    _ScoringCategory('Ball ins hintere Aus'),
    _ScoringCategory('Ball ins Netz'),
    _ScoringCategory('Ball zu Kurz'),
    _ScoringCategory('Übertritt'),
    _ScoringCategory('Sonstiges', requiresText: true),
  ]),
  _ScoringCategory('Annahme', children: <_ScoringCategory>[
    _ScoringCategory('Zugeschaut'),
    _ScoringCategory('Absprache'),
    _ScoringCategory('Tusch'),
    _ScoringCategory('Untere Annahme'),
    _ScoringCategory('Obere Annahme'),
    _ScoringCategory('Zu langsam'),
    _ScoringCategory('Sonstiges', requiresText: true),
  ]),
  _ScoringCategory('Angriff', children: <_ScoringCategory>[
    _ScoringCategory('Ball ins seitliche Aus'),
    _ScoringCategory('Ball ins hintere Aus'),
    _ScoringCategory('Ball ins Netz'),
    _ScoringCategory('Ball nicht rüber'),
    _ScoringCategory('Absprache'),
    _ScoringCategory('Hinterfeldangriff'),
    _ScoringCategory('Sonstiges', requiresText: true),
  ]),
  _ScoringCategory('Zuspiel', children: <_ScoringCategory>[
    _ScoringCategory('Absprache'),
    _ScoringCategory('Unteres Zuspiel'),
    _ScoringCategory('Oberes Zuspiel'),
    _ScoringCategory('Zu langsam'),
    _ScoringCategory('Sonstiges', requiresText: true),
  ]),
  _ScoringCategory('Netz', children: <_ScoringCategory>[
    _ScoringCategory('Berührung'),
    _ScoringCategory('Übertritt'),
    _ScoringCategory('Sonstiges', requiresText: true),
  ]),
  _ScoringCategory('Sonstiges', requiresText: true),
];

TextSpan scoringCategoryLabelSpan(
  String label, {
  required Color highlightColor,
}) {
  const keywords = <String>[
    'seitliche',
    'hintere',
    'Netz',
    'zu Kurz',
    'nicht rüber',
    'Unteres',
    'Oberes',
    'Untere',
    'Obere',
  ];
  final pattern = RegExp(
    r'(?<![A-Za-zÄÖÜäöüß])(?:'
    '${keywords.map(RegExp.escape).join('|')}'
    r')(?![A-Za-zÄÖÜäöüß])',
    caseSensitive: false,
  );
  final spans = <InlineSpan>[];
  var start = 0;
  for (final match in pattern.allMatches(label)) {
    if (match.start > start) {
      spans.add(TextSpan(text: label.substring(start, match.start)));
    }
    spans.add(
      TextSpan(
        text: match.group(0),
        style: TextStyle(
          color: highlightColor,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
    start = match.end;
  }
  if (start < label.length) spans.add(TextSpan(text: label.substring(start)));
  return TextSpan(
    children: spans,
    style: const TextStyle(fontWeight: FontWeight.normal),
  );
}

class _OtherCategoryDetailsDialog extends StatefulWidget {
  const _OtherCategoryDetailsDialog({required this.recentDetails});

  final List<String> recentDetails;

  @override
  State<_OtherCategoryDetailsDialog> createState() =>
      _OtherCategoryDetailsDialogState();
}

class _OtherCategoryDetailsDialogState
    extends State<_OtherCategoryDetailsDialog> {
  final TextEditingController _controller = TextEditingController();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _restartTimer();
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = Timer(_scoringSelectionTimeout, () {
      final text = _controller.text.trim();
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      final result = text.isEmpty ? _otherCategoryTimeoutResult : text;
      if (route.isCurrent) {
        Navigator.of(context).pop(result);
      } else {
        Navigator.of(context).removeRoute(route, result);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _selectRecentDetail(String detail) {
    Navigator.of(context).pop(detail);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sonstiges beschreiben'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _controller,
                autofocus: true,
                onChanged: (_) => _restartTimer(),
                decoration: const InputDecoration(labelText: 'Beschreibung'),
              ),
              if (widget.recentDetails.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Letzte Eingaben',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final detail in widget.recentDetails)
                      ActionChip(
                        key: ValueKey('recent-other-detail-$detail'),
                        label: Text(detail),
                        onPressed: () => _selectRecentDetail(detail),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Weiter'),
        ),
      ],
    );
  }
}

class _ScoreCorrectionDialog extends StatefulWidget {
  const _ScoreCorrectionDialog({required this.us, required this.opponent});

  final int us;
  final int opponent;

  @override
  State<_ScoreCorrectionDialog> createState() => _ScoreCorrectionDialogState();
}

class _ScoreCorrectionDialogState extends State<_ScoreCorrectionDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _us = TextEditingController(text: '${widget.us}');
  late final _opponent = TextEditingController(text: '${widget.opponent}');

  @override
  void dispose() {
    _us.dispose();
    _opponent.dispose();
    super.dispose();
  }

  String? _validateScore(String? value) {
    final number = int.tryParse(value ?? '');
    return number == null || number < 0 ? 'Gültige Punktzahl eingeben.' : null;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Punktestand korrigieren'),
        content: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  key: const ValueKey('correct-score-us'),
                  controller: _us,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Eigenes Team'),
                  validator: _validateScore,
                ),
                TextFormField(
                  key: const ValueKey('correct-score-opponent'),
                  controller: _opponent,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Gegner'),
                  validator: _validateScore,
                ),
                const SizedBox(height: 12),
                const Text(
                    'Spielerstatistik und Rotation bleiben unverändert. '
                    'Bei Satzende wird der nächste Aufschlag neu gewählt.'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              Navigator.pop(context,
                  (us: int.parse(_us.text), opponent: int.parse(_opponent.text)));
            },
            child: const Text('Speichern'),
          ),
        ],
      );
}

class MatchScorerSelectionView extends StatefulWidget {
  const MatchScorerSelectionView({
    super.key,
    required this.players,
    required this.countdownProgress,
    required this.displayPlayerName,
    required this.onBack,
    required this.onBookUnknown,
    required this.onSelectSpecial,
    required this.onSelectPlayer,
    required this.onSelectPlayers,
    required this.onMultiSelectStarted,
    this.highlightedPlayerId,
    this.highlightLabel = 'Aufschlag',
  });

  final List<MatchPlayer> players;
  final double countdownProgress;
  final String Function(MatchPlayer) displayPlayerName;
  final VoidCallback onBack;
  final VoidCallback onBookUnknown;
  final ValueChanged<int> onSelectSpecial;
  final ValueChanged<MatchPlayer> onSelectPlayer;
  final ValueChanged<List<MatchPlayer>> onSelectPlayers;
  final VoidCallback onMultiSelectStarted;
  final int? highlightedPlayerId;
  final String highlightLabel;

  @override
  State<MatchScorerSelectionView> createState() =>
      _MatchScorerSelectionViewState();
}

class _MatchScorerSelectionViewState extends State<MatchScorerSelectionView> {
  final Set<int> _selectedPlayerIds = <int>{};
  bool _multiSelect = false;

  void _beginMultiSelect(MatchPlayer player) {
    widget.onMultiSelectStarted();
    setState(() {
      _multiSelect = true;
      _selectedPlayerIds
        ..clear()
        ..add(player.id);
    });
  }

  void _togglePlayer(int playerId) {
    setState(() {
      if (!_selectedPlayerIds.add(playerId)) {
        _selectedPlayerIds.remove(playerId);
      }
    });
  }

  void _confirmPlayers() {
    final selectedPlayers = widget.players
        .where((player) => _selectedPlayerIds.contains(player.id))
        .toList();
    if (selectedPlayers.isNotEmpty) widget.onSelectPlayers(selectedPlayers);
  }

  Widget _specialScorerCard({
    required Key key,
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 112,
      child: Card(
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 30),
              const SizedBox(width: 12),
              Text(
                title,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_multiSelect
            ? 'Spieler auswählen (${_selectedPlayerIds.length})'
            : 'Spieler buchen'),
        leading: IconButton(
          tooltip: 'Zur Hauptkategorie',
          icon: const Icon(Icons.arrow_back),
          onPressed: widget.onBack,
        ),
        actions: [
          if (_multiSelect)
            IconButton(
              key: const ValueKey('continue-multi-scorer-selection'),
              tooltip: 'Mit ${_selectedPlayerIds.length} Spielern fortfahren',
              icon: const Icon(Icons.check),
              onPressed: _selectedPlayerIds.isEmpty ? null : _confirmPlayers,
            )
          else
            IconButton(
              key: const ValueKey('book-unknown-scorer'),
              tooltip: 'Ohne Spieler als Unbekannt buchen',
              icon: const Icon(Icons.person_search_outlined),
              onPressed: widget.onBookUnknown,
            ),
        ],
      ),
      bottomNavigationBar: widget.countdownProgress > 0
          ? SizedBox(
              height: 4,
              child: LinearProgressIndicator(
                value: widget.countdownProgress,
                minHeight: 4,
              ),
            )
          : null,
      body: SafeArea(
        child: ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: widget.players.length + (_multiSelect ? 0 : 2),
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            if (!_multiSelect && index == widget.players.length) {
              return _specialScorerCard(
                key: const ValueKey('select-scorer-unknown'),
                icon: Icons.person_search_outlined,
                title: 'Unbekannt',
                onTap: () => widget.onSelectSpecial(_unknownScorerId),
              );
            }
            if (!_multiSelect && index == widget.players.length + 1) {
              return _specialScorerCard(
                key: const ValueKey('select-scorer-team'),
                icon: Icons.groups_outlined,
                title: 'Mannschaft',
                onTap: () => widget.onSelectSpecial(_teamScorerId),
              );
            }

            final player = widget.players[index];
            final isHighlighted = player.id == widget.highlightedPlayerId;
            return SizedBox(
              width: double.infinity,
              height: 140,
              child: Card(
                color: isHighlighted
                    ? Theme.of(context).colorScheme.primaryContainer
                    : null,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: isHighlighted
                      ? BorderSide(
                          color: Theme.of(context).colorScheme.primary,
                          width: 2,
                        )
                      : BorderSide.none,
                ),
                child: InkWell(
                  key: ValueKey('select-player-${player.id}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _multiSelect
                      ? _togglePlayer(player.id)
                      : widget.onSelectPlayer(player),
                  onLongPress: () => _beginMultiSelect(player),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.person, size: 32),
                                const SizedBox(height: 8),
                                Text(
                                  widget.displayPlayerName(player),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text('Trikot ${player.number}'),
                              ],
                            ),
                          ),
                        ),
                        if (_multiSelect)
                          Checkbox(
                            key:
                                ValueKey('select-multiple-player-${player.id}'),
                            value: _selectedPlayerIds.contains(player.id),
                            onChanged: (_) => _togglePlayer(player.id),
                          ),
                        if (!_multiSelect && isHighlighted)
                          Chip(
                            key: ValueKey(widget.highlightLabel == 'Aufschlag'
                                ? 'serving-player-highlight'
                                : 'setter-player-highlight'),
                            avatar:
                                const Icon(Icons.sports_volleyball, size: 18),
                            label: Text(widget.highlightLabel),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class MatchStatsRepository {
  MatchStatsRepository(Database database) : _database = database;

  static const String _recordKey = 'match_stats';
  static final StoreRef<String, Map<String, dynamic>> _store =
      StoreRef<String, Map<String, dynamic>>('analytics');

  final Database _database;

  Future<MatchStatsState> load() async {
    final data = await _store.record(_recordKey).get(_database);
    return MatchStatsState.fromJson(data);
  }

  Future<void> save(MatchStatsState state) async {
    final old = await load();
    for (final match in <MatchGame>{...old.matches, ...state.matches}) {
      await CloudReadonlyGuard.assertEditable(_database, 'matches', match.id);
    }
    await _store.record(_recordKey).put(_database, state.toJson());
  }
}

class MatchStatsPage extends StatefulWidget {
  const MatchStatsPage({
    super.key,
    required this.database,
    this.initialMatchId,
    this.initialSection,
    this.initialTeamId,
  });

  final Database database;
  final int? initialMatchId;
  final String? initialSection;
  final int? initialTeamId;

  @override
  State<MatchStatsPage> createState() => _MatchStatsPageState();
}

class _MatchStatsPageState extends State<MatchStatsPage> {
  static const List<String> _matchTypes = <String>[
    'Liga',
    'Turnier',
    'Freundschaftsspiel',
    'Trainingsspiel',
  ];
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

  static const String _opponentErrorCategory = 'Gegnerfehler';
  static const String _timeoutKind = 'timeout';
  static const List<_ScoringCategory> _pointCategories = _pointCategorySchema;
  static const List<_ScoringCategory> _errorCategories = _errorCategorySchema;

  late final MatchStatsRepository _repository = MatchStatsRepository(
    widget.database,
  );
  late final TeamsRepository _teamsRepository =
      TeamsRepository(widget.database);

  final List<MatchGame> _matches = <MatchGame>[];
  final List<Team> _teams = <Team>[];
  final List<LocalPerson> _people = <LocalPerson>[];
  final Map<int, List<MatchEvent>> _redoEventsByMatchId =
      <int, List<MatchEvent>>{};
  int? _selectedMatchId;
  String? _activeSection;
  String? _reportReturnSection = 'scoring';
  String? _pendingEventKind;
  List<String> _pendingCategoryPath = <String>[];
  int? _pendingScorerId;
  List<int> _pendingScorerIds = <int>[];
  String? _pendingScorerName;
  int _pendingScorerNumber = 0;
  final Set<int> _selectedMatchIds = <int>{};
  String _matchFilter = '';
  int? _teamFilterId;
  bool _isLoaded = false;
  bool _largeScoreVisible = false;
  int _nextMatchId = 1;

  final TextEditingController _playerNameController = TextEditingController();
  final TextEditingController _playerNumberController = TextEditingController();
  final TextEditingController _coachNameController = TextEditingController();
  final TextEditingController _locationController = TextEditingController();
  final TextEditingController _opponentController = TextEditingController();
  final TextEditingController _matchTagController = TextEditingController();
  final TextEditingController _matchFilterController = TextEditingController();
  final TextEditingController _matchReportController = TextEditingController();
  final Map<String, TextEditingController> _teamNumberControllers =
      <String, TextEditingController>{};
  int? _editingMatchPlayerId;

  DateTime _now = DateTime.now();
  Timer? _clockTimer;
  Timer? _scoringSelectionTimer;
  Timer? _scoringProgressTimer;
  double _scoringSelectionProgress = 0;

  @override
  void initState() {
    super.initState();
    _teamFilterId = widget.initialTeamId;
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    final results = await Future.wait<Object>([
      _repository.load(),
      _teamsRepository.load(),
      PeopleRepository(widget.database).load(),
    ]);
    final state = results[0] as MatchStatsState;
    final teams = results[1] as List<Team>;
    final people = results[2] as List<LocalPerson>;
    if (!mounted) return;

    setState(() {
      _matches
        ..clear()
        ..addAll(state.matches)
        ..sort(compareMatchesByGameTime);
      _teams
        ..clear()
        ..addAll(teams);
      _people
        ..clear()
        ..addAll(people);
      _isLoaded = true;
      _nextMatchId = _matches.isEmpty
          ? 1
          : _matches.map((match) => match.id).reduce((a, b) => a > b ? a : b) +
              1;
    });
    if (widget.initialMatchId != null &&
        _matches.any((match) => match.id == widget.initialMatchId)) {
      _showMatchDetail(
        widget.initialMatchId!,
        section: widget.initialSection,
      );
    }
  }

  Future<void> _persist() async {
    final matches = List<MatchGame>.from(_matches)
      ..sort(compareMatchesByGameTime);
    await _repository.save(MatchStatsState(matches: matches));
  }

  Future<void> _importBackup() async {
    final imported =
        await AppBackupService.importMatchBackup(context, widget.database);
    if (imported && mounted) {
      await _load();
    }
  }

  MatchGame? get _selectedMatch {
    for (final match in _matches) {
      if (match.id == _selectedMatchId) return match;
    }
    return null;
  }

  List<MatchGame> get _selectedMatches =>
      _matches.where((match) => _selectedMatchIds.contains(match.id)).toList();

  void _toggleMatchSelection(int matchId) {
    setState(() {
      if (!_selectedMatchIds.add(matchId)) {
        _selectedMatchIds.remove(matchId);
      }
    });
  }

  void _clearMatchSelection() {
    setState(_selectedMatchIds.clear);
  }

  void _openCombinedStats() {
    if (_selectedMatchIds.isEmpty) return;
    setState(() => _activeSection = 'multi-stats');
  }

  MatchGame _combinedStatsMatch(List<MatchGame> matches) {
    return combineMatchesForStatistics(matches);
  }

  MatchGame _matchWithAggregateScorerRows(MatchGame match) {
    final players = List<MatchPlayer>.from(match.players);
    for (final scorer in [
      (_unknownScorerId, 'Unbekannt'),
      (_teamScorerId, 'Mannschaft'),
    ]) {
      if (!match.events.any((event) => event.playerId == scorer.$1) ||
          players.any((player) => player.id == scorer.$1)) {
        continue;
      }
      players.add(MatchPlayer(id: scorer.$1, name: scorer.$2, number: 0));
    }
    return match.copyWith(players: players);
  }

  String _displayPlayerName(MatchGame match, MatchPlayer player) {
    final teamPlayerId = player.teamPlayerId;
    if (teamPlayerId == null || match.teamId == null) return player.name;
    final team = _teams.cast<Team?>().firstWhere(
          (entry) => entry?.id == match.teamId,
          orElse: () => null,
        );
    final teamPlayer = team?.players.cast<TeamPlayer?>().firstWhere(
          (entry) => entry?.id == teamPlayerId,
          orElse: () => null,
        );
    final person =
        _people.where((entry) => entry.id == teamPlayer?.personId).firstOrNull;
    return person?.visibleName ?? teamPlayer?.name ?? player.name;
  }

  Widget _buildMatchIcon(BuildContext context, MatchGame match) {
    final team = match.teamId == null
        ? null
        : _teams.cast<Team?>().firstWhere(
              (entry) => entry?.id == match.teamId,
              orElse: () => null,
            );
    final colorScheme = Theme.of(context).colorScheme;
    final backgroundColor = team?.primaryColorValue == null
        ? colorScheme.primary
        : Color(team!.primaryColorValue!);
    final iconColor = team?.secondaryColorValue == null
        ? colorScheme.surfaceContainerHighest
        : Color(team!.secondaryColorValue!);

    return CircleAvatar(
      backgroundColor: backgroundColor,
      child: Icon(Icons.analytics_outlined, color: iconColor),
    );
  }

  void _showMatchDetail(int matchId, {String? section}) {
    _cancelScoringSelectionTimers();
    if (section == 'info') {
      final match = _matches.firstWhere((entry) => entry.id == matchId);
      _locationController.text = match.location;
      _opponentController.text = match.opponentTeam;
      _matchTagController.text = match.matchTag;
      _matchReportController.text = match.matchReport;
    }
    setState(() {
      _selectedMatchIds.clear();
      _selectedMatchId = matchId;
      _activeSection = section;
      _pendingEventKind = null;
      _pendingCategoryPath = <String>[];
      _pendingScorerId = null;
      _pendingScorerIds = <int>[];
      _pendingScorerName = null;
    });
  }

  void _closeMatchDetail() {
    _cancelScoringSelectionTimers();
    setState(() {
      _selectedMatchIds.clear();
      _selectedMatchId = null;
      _activeSection = null;
      _pendingEventKind = null;
      _pendingCategoryPath = <String>[];
      _pendingScorerId = null;
      _pendingScorerIds = <int>[];
      _pendingScorerName = null;
    });
  }

  void _handleSystemBack() {
    _cancelScoringSelectionTimers();
    if (_activeSection == 'multi-stats') {
      setState(() => _activeSection = null);
      return;
    }
    if (_selectedMatchId == null) return;
    setState(() {
      if (_activeSection == 'player-selection') {
        _pendingEventKind = null;
        _pendingCategoryPath = <String>[];
        _pendingScorerId = null;
        _pendingScorerIds = <int>[];
        _pendingScorerName = null;
        _activeSection = 'scoring';
      } else if (_activeSection == 'category-selection') {
        _pendingEventKind = null;
        _pendingCategoryPath = <String>[];
        _pendingScorerId = null;
        _pendingScorerIds = <int>[];
        _pendingScorerName = null;
        _activeSection = 'scoring';
      } else if (_activeSection == 'info' ||
          _activeSection == 'scoring' ||
          _activeSection == 'stats') {
        _activeSection = null;
      } else if (_activeSection == 'report') {
        _activeSection = _reportReturnSection;
        _reportReturnSection = 'scoring';
      } else {
        _selectedMatchId = null;
        _activeSection = null;
        _pendingEventKind = null;
      }
    });
  }

  void _openNewMatchForm() {
    final match = MatchGame(
      id: _nextMatchId++,
      createdAt: DateTime.now(),
      location: '',
      opponentTeam: '',
      matchDateTime: DateTime.now(),
      matchTag: '',
      matchType: _matchTypes[2],
      teamId: null,
      coaches: const <MatchCoach>[],
      players: const <MatchPlayer>[],
      events: const <MatchEvent>[],
    );
    _locationController.clear();
    _opponentController.clear();
    _matchTagController.clear();
    _matchReportController.clear();
    setState(() {
      _matches.insert(0, match);
      _selectedMatchId = match.id;
      _activeSection = 'info';
    });
    unawaited(_persist());
  }

  void _updateMatchInfo(
    MatchGame match, {
    String? location,
    String? opponentTeam,
    DateTime? matchDateTime,
    String? matchTag,
    String? matchType,
    String? league,
    int? teamId,
    bool clearTeamId = false,
    bool clearRotationSetup = false,
    List<MatchCoach>? coaches,
  }) {
    _replaceMatch(
      match.copyWith(
        location: location,
        opponentTeam: opponentTeam,
        matchDateTime: matchDateTime,
        matchTag: matchTag,
        matchType: matchType,
        league: league,
        teamId: teamId,
        clearTeamId: clearTeamId,
        clearRotationSetup: clearRotationSetup,
        coaches: coaches,
      ),
    );
  }

  void _addPlayerToMatch(MatchGame match) {
    final name = _playerNameController.text.trim();
    final numberText = _playerNumberController.text.trim();

    if (name.isEmpty || numberText.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Name und Trikotnummer sind erforderlich.')),
      );
      return;
    }

    final number = int.tryParse(numberText);
    if (number == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Trikotnummer muss eine Zahl sein.')),
      );
      return;
    }

    final editingId = _editingMatchPlayerId;
    final List<MatchPlayer> players;
    if (editingId == null) {
      final nextId = match.players.isEmpty
          ? 1
          : match.players
                  .map((player) => player.id)
                  .reduce((a, b) => a > b ? a : b) +
              1;
      players = List<MatchPlayer>.from(match.players)
        ..add(MatchPlayer(id: nextId, name: name, number: number));
    } else {
      players = match.players
          .map(
            (player) => player.id == editingId
                ? player.copyWith(name: name, number: number)
                : player,
          )
          .toList();
    }

    _replaceMatch(match.copyWith(
      players: players,
      clearRotationSetup: !_matchHasScoredPoints(match),
    ));
    setState(() => _editingMatchPlayerId = null);
    _playerNameController.clear();
    _playerNumberController.clear();
  }

  void _startEditingMatchPlayer(MatchPlayer player) {
    setState(() {
      _editingMatchPlayerId = player.id;
      _playerNameController.text = player.name;
      _playerNumberController.text = player.number.toString();
    });
  }

  void _cancelEditingMatchPlayer() {
    setState(() {
      _editingMatchPlayerId = null;
      _playerNameController.clear();
      _playerNumberController.clear();
    });
  }

  TextEditingController _teamPlayerNumberController(
    MatchGame match,
    MatchPlayer player,
  ) {
    final key = '${match.id}:${player.id}';
    return _teamNumberControllers.putIfAbsent(
      key,
      () => TextEditingController(text: player.number.toString()),
    );
  }

  void _toggleTeamPlayer(MatchGame match, TeamPlayer player, bool selected) {
    final players = List<MatchPlayer>.from(match.players);
    if (selected) {
      final nextId = players.isEmpty
          ? 1
          : players.map((entry) => entry.id).reduce((a, b) => a > b ? a : b) +
              1;
      players.add(MatchPlayer(
        id: nextId,
        name: player.name,
        number: player.number ?? 0,
        teamPlayerId: player.id,
        sourceTeamId: match.teamId,
      ));
    } else {
      _confirmRemoveTeamPlayer(match, player);
      return;
    }
    _replaceMatch(match.copyWith(
      players: players,
      clearRotationSetup: !_matchHasScoredPoints(match),
    ));
  }

  Future<void> _confirmRemoveTeamPlayer(
    MatchGame match,
    TeamPlayer player,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Spieler entfernen?'),
        content: Text('„${player.name}“ wird aus dieser Wertung entfernt.'),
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
    if (confirmed != true || !mounted) return;
    final players = List<MatchPlayer>.from(match.players)
      ..removeWhere((entry) => entry.teamPlayerId == player.id);
    _replaceMatch(match.copyWith(
      players: players,
      clearRotationSetup: !_matchHasScoredPoints(match),
    ));
  }

  void _selectTeam(MatchGame match, int? teamId) {
    final selectedTeam = teamId == null
        ? null
        : _teams.cast<Team?>().firstWhere(
              (team) => team?.id == teamId,
              orElse: () => null,
            );
    _updateMatchInfo(
      match,
      teamId: teamId,
      clearTeamId: teamId == null,
      clearRotationSetup: !_matchHasScoredPoints(match),
      league: selectedTeam?.league ?? '',
      coaches: const <MatchCoach>[],
    );
  }

  void _toggleCoach(MatchGame match, TeamCoach coach, bool selected) {
    final coaches = List<MatchCoach>.from(match.coaches);
    if (selected) {
      coaches.add(MatchCoach(id: coach.id, name: coach.name));
    } else {
      coaches.removeWhere((entry) => entry.id == coach.id);
    }
    _updateMatchInfo(
      match,
      coaches: coaches,
    );
  }

  void _addCoachToMatch(MatchGame match) {
    final name = _coachNameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Der Trainername ist erforderlich.')),
      );
      return;
    }

    final nextId = match.coaches.isEmpty
        ? -1
        : match.coaches.map((coach) => coach.id).reduce(math.min) - 1;
    final coaches = List<MatchCoach>.from(match.coaches)
      ..add(MatchCoach(id: nextId, name: name));
    _updateMatchInfo(match, coaches: coaches);
    _coachNameController.clear();
  }

  Future<void> _removeCoachFromMatch(
    MatchGame match,
    MatchCoach coach,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Trainer entfernen?'),
        content: Text('„${coach.name}“ wird aus dieser Wertung entfernt.'),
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
    if (confirmed != true || !mounted) return;
    final coaches = List<MatchCoach>.from(match.coaches)
      ..removeWhere((entry) => entry.id == coach.id);
    _updateMatchInfo(match, coaches: coaches);
  }

  void _updateTeamPlayerNumber(
      MatchGame match, MatchPlayer player, String value) {
    final number = int.tryParse(value.trim());
    if (number == null) return;
    _replaceMatch(match.copyWith(
      players: match.players
          .map((entry) =>
              entry.id == player.id ? entry.copyWith(number: number) : entry)
          .toList(),
      clearRotationSetup: !_matchHasScoredPoints(match),
    ));
  }

  Future<void> _syncTeamPlayerNumbers(MatchGame match) async {
    final teamId = match.teamId;
    if (teamId == null) return;
    final teams = await _teamsRepository.load();
    if (!mounted) return;
    final team = teams.cast<Team?>().firstWhere(
          (entry) => entry?.id == teamId,
          orElse: () => null,
        );
    if (team == null) return;
    setState(() {
      _teams
        ..clear()
        ..addAll(teams);
    });
    final updated = syncMatchPlayerNumbersFromTeam(match, team);
    for (final player in updated.players) {
      if (player.sourceTeamId == teamId) {
        _teamNumberControllers['${match.id}:${player.id}']?.text =
            player.number.toString();
      }
    }
    _replaceMatch(updated);
  }

  void _removePlayerFromMatch(MatchGame match, MatchPlayer player) {
    _confirmRemovePlayerFromMatch(match, player);
  }

  Future<void> _confirmRemovePlayerFromMatch(
    MatchGame match,
    MatchPlayer player,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Spieler entfernen?'),
        content: Text('„${player.name}“ und seine Wertungen werden entfernt.'),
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
    if (confirmed != true || !mounted) return;
    final players = List<MatchPlayer>.from(match.players)
      ..removeWhere((entry) => entry.id == player.id);
    final events = <MatchEvent>[];
    for (final event in match.events) {
      if (!event.scorerIds.contains(player.id)) {
        events.add(event);
        continue;
      }
      final remainingIds =
          event.scorerIds.where((scorerId) => scorerId != player.id).toList();
      if (remainingIds.isEmpty) continue;
      final remainingPlayers =
          players.where((entry) => remainingIds.contains(entry.id)).toList();
      events.add(event.copyWith(
        playerId: remainingIds.first,
        playerIds: remainingIds,
        playerName: remainingPlayers.map((entry) => entry.name).join(', '),
        playerNumber: remainingPlayers.firstOrNull?.number ?? 0,
      ));
    }
    _replaceMatch(match.copyWith(players: players, events: events));
  }

  void _replaceMatch(MatchGame updated, {bool clearRedo = true}) {
    setState(() {
      if (clearRedo) _redoEventsByMatchId.remove(updated.id);
      final index = _matches.indexWhere((match) => match.id == updated.id);
      if (index >= 0) {
        _matches[index] = updated;
      } else {
        _matches.insert(0, updated);
      }
      _matches.sort(compareMatchesByGameTime);
      _selectedMatchId = updated.id;
    });
    unawaited(_persist());
  }

  Future<void> _editLastBooking(MatchGame match) async {
    final bookings = match.events
        .where((event) => event.kind == 'point' || event.kind == 'error')
        .toList()
      ..sort((first, second) {
        final timeOrder = first.occurredAt.compareTo(second.occurredAt);
        return timeOrder != 0 ? timeOrder : first.id.compareTo(second.id);
      });
    if (bookings.isEmpty) return;
    final event = bookings.last;
    final updatedEvent = await showDialog<MatchEvent>(
      context: context,
      builder: (context) => _EditMatchEventDialog(
        event: event,
        players: match.players,
      ),
    );
    if (updatedEvent == null || !mounted) return;
    _replaceMatch(
      match.copyWith(
        events: match.events
            .map((entry) => entry.id == updatedEvent.id ? updatedEvent : entry)
            .toList(),
      ),
    );
  }

  Future<void> _deleteMatch(MatchGame match) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Spiel löschen?'),
        content: Text(
          'Das Spiel${match.opponentTeam.isEmpty ? '' : ' gegen ${match.opponentTeam}'} wird unwiderruflich gelöscht.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFB74D),
            ),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );

    if (shouldDelete != true || !mounted) return;

    setState(() {
      _matches.removeWhere((entry) => entry.id == match.id);
      _selectedMatchId = null;
      _activeSection = null;
    });
    unawaited(_persist());
  }

  Future<void> _startEventSelection(
    MatchGame match, {
    required bool isPoint,
  }) async {
    if (matchNeedsStartingServeChoice(match)) {
      final selected = await _askForStartingServe(match);
      if (!selected || !mounted) return;
    }
    _cancelScoringSelectionTimers();
    setState(() {
      _pendingEventKind = isPoint ? 'point' : 'error';
      _pendingCategoryPath = <String>[];
      _pendingScorerId = null;
      _pendingScorerIds = <int>[];
      _pendingScorerName = null;
      _pendingScorerNumber = 0;
      _activeSection = 'category-selection';
    });
  }

  Future<bool> _askForStartingServe(MatchGame match) async {
    final rotation = _rotationAfterEvents(match);
    var initialSide = startingServeSideForMatch(match);
    final side = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Wer hat Aufschlag?'),
          content: SegmentedButton<int>(
            key: const ValueKey('starting-serve-selection'),
            segments: const [
              ButtonSegment<int>(value: 0, label: Text('Eigenes Team')),
              ButtonSegment<int>(value: 1, label: Text('Gegner')),
            ],
            selected: initialSide == -1 ? <int>{} : {initialSide},
            emptySelectionAllowed: true,
            onSelectionChanged: (selection) {
              setDialogState(() => initialSide = selection.firstOrNull ?? -1);
            },
          ),
          actions: [
            TextButton(
              key: const ValueKey('cancel-starting-serve'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              key: const ValueKey('confirm-starting-serve'),
              onPressed: initialSide == -1
                  ? null
                  : () => Navigator.of(dialogContext).pop(initialSide),
              child: const Text('Bestätigen'),
            ),
          ],
        ),
      ),
    );
    if (side == null || !mounted) return false;
    final name = side == 0 ? 'Eigenes Team' : 'Gegner';
    final updatedRotation = rotation?.copyWith(
      servingSide: side,
      consecutiveServePoints: 0,
    );
    final event = MatchEvent(
      id: nextMatchEventId(match),
      playerId: null,
      playerName: name,
      playerNumber: 0,
      kind: 'serving_side',
      category: name,
      occurredAt: DateTime.now(),
      rotationState: updatedRotation,
    );
    _replaceMatch(match.copyWith(events: <MatchEvent>[...match.events, event]));
    return true;
  }

  Future<void> _addTimelineNote(MatchGame match) async {
    var noteText = '';
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Notiz zum Verlauf'),
        content: TextField(
          key: const ValueKey('timeline-note-input'),
          autofocus: true,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Notiz',
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => noteText = value,
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const ValueKey('save-timeline-note'),
            onPressed: () => Navigator.of(dialogContext).pop(noteText),
            child: const Text('Einfügen'),
          ),
        ],
      ),
    );
    if (note == null || note.trim().isEmpty || !mounted) return;
    final events = List<MatchEvent>.from(match.events)
      ..add(
        MatchEvent(
          id: nextMatchEventId(match),
          playerId: null,
          playerName: 'Notiz',
          playerNumber: 0,
          kind: 'note',
          category: note.trim(),
          occurredAt: DateTime.now(),
        ),
      );
    _replaceMatch(match.copyWith(events: events));
  }

  void _undoLastMatchAction(MatchGame match) {
    final action = lastMatchActionEvent(match);
    if (action == null) return;
    final updated = undoLastMatchAction(match);
    _redoEventsByMatchId
        .putIfAbsent(match.id, () => <MatchEvent>[])
        .add(action);
    _replaceMatch(updated, clearRedo: false);
  }

  void _redoLastMatchAction(MatchGame match) {
    final redoEvents = _redoEventsByMatchId[match.id];
    if (redoEvents == null || redoEvents.isEmpty) return;
    final event = redoEvents.removeLast();
    if (redoEvents.isEmpty) _redoEventsByMatchId.remove(match.id);
    _replaceMatch(
      match.copyWith(events: <MatchEvent>[...match.events, event]),
      clearRedo: false,
    );
  }

  void _cancelEventSelection() {
    _cancelScoringSelectionTimers();
    setState(() {
      _pendingEventKind = null;
      _pendingCategoryPath = <String>[];
      _pendingScorerId = null;
      _pendingScorerIds = <int>[];
      _pendingScorerName = null;
      _pendingScorerNumber = 0;
      _activeSection = 'scoring';
    });
  }

  void _endSetManually(MatchGame match) {
    final sets = _computeSets(match);
    final currentSet = sets.lastOrNull;
    if (currentSet == null ||
        currentSet.isFinished ||
        (currentSet.us == 0 && currentSet.opponent == 0)) {
      return;
    }
    final events = List<MatchEvent>.from(match.events)
      ..add(
        MatchEvent(
          id: nextMatchEventId(match),
          playerId: null,
          playerName: 'Satzende',
          playerNumber: 0,
          kind: _manualSetEndKind,
          category: 'Manuell',
          occurredAt: DateTime.now(),
        ),
      );
    _replaceMatch(recordMatchEvent(match, events.last));
  }

  Future<void> _endMatch(MatchGame match) async {
    if (matchIsEnded(match)) return;
    final shouldEnd = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Spiel beenden?'),
        content: Text(
          'Das Spiel${match.opponentTeam.isEmpty ? '' : ' gegen ${match.opponentTeam}'} wird im Verlauf als beendet markiert. Du kannst den Schritt über „Rückgängig“ zurücknehmen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Weiter spielen'),
          ),
          FilledButton(
            key: const ValueKey('confirm-end-match'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Spiel beenden'),
          ),
        ],
      ),
    );
    if (shouldEnd != true || !mounted) return;
    final event = MatchEvent(
      id: nextMatchEventId(match),
      playerId: null,
      playerName: 'Spiel beendet',
      playerNumber: 0,
      kind: 'match_end',
      category: 'Manuell',
      occurredAt: matchEndOccurredAt(match, DateTime.now()),
    );
    _replaceMatch(recordMatchEvent(match, event));
  }

  int? _servingPlayerId(MatchGame match) {
    final rotation = _rotationAfterEvents(match);
    if (rotation == null || rotation.servingSide != 0) return null;
    final id = rotation.left.positions.firstOrNull;
    return id == null ? null : int.tryParse(id.replaceFirst('match-', ''));
  }

  int? _setterPlayerId(MatchGame match) {
    final rotation = _rotationAfterEvents(match);
    if (rotation == null) return null;
    final position = switch (rotation.league) {
      'U13' => 1,
      'U15' => 2,
      _ => null,
    };
    if (position == null || position >= rotation.left.positions.length) {
      return null;
    }
    final id = rotation.left.positions[position];
    return id == null ? null : int.tryParse(id.replaceFirst('match-', ''));
  }

  void _rotateMatchManually(MatchGame match) {
    final rotation = _rotationAfterEvents(match);
    if (rotation == null) return;
    final updatedRotation = rotation.rotate(0);
    final events = List<MatchEvent>.from(match.events)
      ..add(
        MatchEvent(
          id: nextMatchEventId(match),
          playerId: null,
          playerName: 'Mannschaft',
          playerNumber: 0,
          kind: 'manual_rotation',
          category: 'Manuelle Rotation',
          occurredAt: DateTime.now(),
          rotationState: updatedRotation,
        ),
      );
    _replaceMatch(match.copyWith(events: events));
  }

  void _swapMatchRotationPositions(
    MatchGame match,
    int firstPosition,
    int secondPosition,
  ) {
    final rotation = _rotationAfterEvents(match);
    if (rotation == null || firstPosition == secondPosition) return;
    final updatedRotation = rotation.swapPositions(
      side: 0,
      firstPosition: firstPosition,
      secondPosition: secondPosition,
    );
    if (updatedRotation == rotation) return;
    final event = MatchEvent(
      id: nextMatchEventId(match),
      playerId: null,
      playerName: 'Mannschaft',
      playerNumber: 0,
      kind: 'manual_rotation',
      category: 'Positionen getauscht',
      occurredAt: DateTime.now(),
      rotationState: updatedRotation,
    );
    _replaceMatch(match.copyWith(events: <MatchEvent>[...match.events, event]));
  }

  void _changeServingSide(MatchGame match) {
    final rotation = _rotationAfterEvents(match);
    if (rotation == null) return;
    final nextSide = rotation.servingSide == 0 ? 1 : 0;
    final updatedRotation = rotation.copyWith(
      servingSide: nextSide,
      consecutiveServePoints: 0,
    );
    final events = List<MatchEvent>.from(match.events)
      ..add(
        MatchEvent(
          id: nextMatchEventId(match),
          playerId: null,
          playerName: nextSide == 0 ? 'Eigenes Team' : 'Gegner',
          playerNumber: 0,
          kind: 'serving_side',
          category: nextSide == 0 ? 'Eigenes Team' : 'Gegner',
          occurredAt: DateTime.now(),
          rotationState: updatedRotation,
        ),
      );
    _replaceMatch(match.copyWith(events: events));
  }

  Future<void> _recordTimeout(MatchGame match) async {
    final timeoutCounts = currentSetTimeoutCounts(match);
    final teamTimeouts = timeoutCounts.team;
    final opponentTimeouts = timeoutCounts.opponent;
    final teamAvailable = teamTimeouts < 2;
    final opponentAvailable = opponentTimeouts < 2;
    final side = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Auszeit nehmen'),
        content:
            const Text('Für welches Team soll die Auszeit notiert werden?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: teamAvailable
                ? () => Navigator.of(dialogContext).pop('Team')
                : null,
            style: FilledButton.styleFrom(
              disabledForegroundColor: Colors.red,
              disabledBackgroundColor: Colors.grey.shade300,
            ),
            child: Text('Team ($teamTimeouts/2)'),
          ),
          FilledButton(
            onPressed: opponentAvailable
                ? () => Navigator.of(dialogContext).pop('Gegner')
                : null,
            style: FilledButton.styleFrom(
              disabledForegroundColor: Colors.red,
              disabledBackgroundColor: Colors.grey.shade300,
            ),
            child: Text('Gegner ($opponentTimeouts/2)'),
          ),
        ],
      ),
    );

    if (side == null || !mounted) return;

    final events = List<MatchEvent>.from(match.events)
      ..add(
        MatchEvent(
          id: nextMatchEventId(match),
          playerId: null,
          playerName: side,
          playerNumber: 0,
          kind: _timeoutKind,
          category: side,
          occurredAt: DateTime.now(),
        ),
      );
    _replaceMatch(match.copyWith(events: events));
  }

  Future<void> _showQuickMatchStats(MatchGame match) async {
    final stats = quickMatchPlayerStats(match);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.72,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  'Schnellstatistik · aktueller Satz',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              Expanded(
                child: stats.isEmpty
                    ? const Center(child: Text('Keine Spieler im Spielkader.'))
                    : ListView.builder(
                        itemCount: stats.length,
                        itemBuilder: (context, index) {
                          final entry = stats[index];
                          return ListTile(
                            leading: CircleAvatar(
                              child: Text('${entry.player.number}'),
                            ),
                            title:
                                Text(_displayPlayerName(match, entry.player)),
                            subtitle: entry.mostCommonError == null
                                ? const Text('Noch keine Fehler im Satz')
                                : Text(
                                    'Häufigster Fehler: ${entry.mostCommonError}',
                                  ),
                            trailing: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${entry.points} P',
                                    style: const TextStyle(
                                      color: AppPalette.green,
                                    ),
                                  ),
                                  const TextSpan(text: ' - '),
                                  TextSpan(
                                    text: '${entry.errors} F',
                                    style: const TextStyle(
                                      color: AppPalette.red,
                                    ),
                                  ),
                                ],
                              ),
                              key: ValueKey(
                                'quick-match-stats-count-${entry.player.id}',
                              ),
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _selectPlayerForEvent(MatchGame match, MatchPlayer player) {
    _selectScorersForEvent(
      match,
      scorerIds: [player.id],
      scorerName: _displayPlayerName(match, player),
      scorerNumber: player.number,
    );
  }

  List<MatchPlayer> _fieldPlayersForScoring(MatchGame match) {
    return fieldPlayersForScoring(match);
  }

  void _selectSpecialScorer(MatchGame match, int scorerId) {
    final playerName =
        scorerId == _unknownScorerId ? 'Unbekannt' : 'Mannschaft';
    _selectScorersForEvent(
      match,
      scorerIds: [scorerId],
      scorerName: playerName,
      scorerNumber: 0,
    );
  }

  Future<void> _selectScorersForEvent(
    MatchGame match, {
    required List<int> scorerIds,
    required String scorerName,
    required int scorerNumber,
  }) async {
    if (scorerIds.isEmpty) return;
    final scorerId = scorerIds.first;
    var categories =
        _pendingEventKind == 'point' ? _pointCategories : _errorCategories;
    _ScoringCategory? leafCategory;
    for (final label in _pendingCategoryPath) {
      leafCategory =
          categories.firstWhere((category) => category.label == label);
      categories = leafCategory.children;
    }
    final requiresText = leafCategory?.requiresText ?? false;
    if (categories.isNotEmpty) {
      setState(() {
        _pendingScorerId = scorerId;
        _pendingScorerIds = scorerIds;
        _pendingScorerName = scorerName;
        _pendingScorerNumber = scorerNumber;
        _activeSection = 'category-selection';
      });
      _scheduleScoringSelectionTimeout(match);
      return;
    }

    var category = _pendingCategoryPath.join(' · ');
    if (requiresText) {
      _cancelScoringSelectionTimers();
      final details = await _requestOtherCategoryDetails();
      if (!mounted) return;
      if (details == _otherCategoryTimeoutResult) {
        _createMainCategoryEvent(match);
        return;
      }
      if (details == null) {
        _scheduleScoringSelectionTimeout(match);
        return;
      }
      category = '$category: $details';
    }
    _createEvent(
      match,
      playerId: scorerId,
      playerName: scorerName,
      playerNumber: scorerNumber,
      playerIds: scorerIds,
      category: category,
    );
  }

  Future<String?> _requestOtherCategoryDetails() async {
    final recentDetails = recentOtherCategoryDetails(_matches);
    final details = await showDialog<String>(
      context: context,
      builder: (_) => _OtherCategoryDetailsDialog(
        recentDetails: recentDetails,
      ),
    );
    if (!mounted || details == null || details.isEmpty) return details;
    return details;
  }

  void _scheduleScoringSelectionTimeout(MatchGame match) {
    _cancelScoringSelectionTimers();
    var elapsedMilliseconds = 0;
    setState(() => _scoringSelectionProgress = 1);
    _scoringProgressTimer = Timer.periodic(
      const Duration(milliseconds: 100),
      (timer) {
        elapsedMilliseconds += 100;
        if (!mounted ||
            elapsedMilliseconds >= _scoringSelectionTimeout.inMilliseconds) {
          timer.cancel();
          return;
        }
        setState(() {
          _scoringSelectionProgress =
              1 - elapsedMilliseconds / _scoringSelectionTimeout.inMilliseconds;
        });
      },
    );
    _scoringSelectionTimer = Timer(_scoringSelectionTimeout, () {
      _scoringProgressTimer?.cancel();
      _scoringSelectionProgress = 0;
      if (!mounted || _pendingCategoryPath.isEmpty) return;
      _createMainCategoryEvent(match);
    });
  }

  void _cancelScoringSelectionTimers() {
    _scoringSelectionTimer?.cancel();
    _scoringProgressTimer?.cancel();
    _scoringSelectionProgress = 0;
  }

  void _createMainCategoryEvent(MatchGame match) {
    if (_pendingCategoryPath.isEmpty) return;
    final isOpponentError = _pendingEventKind == 'point' &&
        _pendingCategoryPath.first == _opponentErrorCategory;
    if (isOpponentError) {
      _createEvent(
        match,
        playerId: null,
        playerName: 'Gegner',
        playerIds: const <int>[],
        category: _pendingCategoryPath.first,
      );
      return;
    }
    final scorerIds =
        _pendingScorerIds.isEmpty ? <int>[_unknownScorerId] : _pendingScorerIds;
    _createEvent(
      match,
      playerId: _pendingScorerId ?? _unknownScorerId,
      playerName: _pendingScorerName ?? 'Unbekannt',
      playerNumber: _pendingScorerNumber,
      playerIds: scorerIds,
      category: _pendingCategoryPath.first,
    );
  }

  List<_ScoringCategory> _categoriesAtPendingPath() {
    var categories =
        _pendingEventKind == 'point' ? _pointCategories : _errorCategories;
    for (final label in _pendingCategoryPath) {
      categories =
          categories.firstWhere((category) => category.label == label).children;
    }
    return categories;
  }

  Future<void> _selectCategoryForEvent(
    MatchGame match,
    _ScoringCategory selected,
  ) async {
    final path = <String>[..._pendingCategoryPath, selected.label];
    if (_pendingCategoryPath.isEmpty) {
      setState(() {
        _pendingCategoryPath = path;
        _activeSection = _pendingEventKind == 'point' &&
                selected.label == _opponentErrorCategory
            ? 'category-selection'
            : 'player-selection';
      });
      _scheduleScoringSelectionTimeout(match);
      return;
    }

    if (selected.children.isNotEmpty) {
      setState(() => _pendingCategoryPath = path);
      _scheduleScoringSelectionTimeout(match);
      return;
    }

    final isOpponentError = _pendingEventKind == 'point' &&
        _pendingCategoryPath.firstOrNull == _opponentErrorCategory;
    if (_pendingScorerId == null && !isOpponentError) {
      setState(() {
        _pendingCategoryPath = path;
        _activeSection = 'player-selection';
      });
      _scheduleScoringSelectionTimeout(match);
      return;
    }

    var category = path.join(' · ');
    if (selected.requiresText) {
      _cancelScoringSelectionTimers();
      final details = await _requestOtherCategoryDetails();
      if (!mounted) return;
      if (details == _otherCategoryTimeoutResult) {
        _createMainCategoryEvent(match);
        return;
      }
      if (details == null) {
        _scheduleScoringSelectionTimeout(match);
        return;
      }
      category = '$category: $details';
    }

    _createEvent(
      match,
      playerId: _pendingScorerId,
      playerName: isOpponentError ? 'Gegner' : _pendingScorerName,
      playerNumber: _pendingScorerNumber,
      playerIds: _pendingScorerIds,
      category: category,
    );
  }

  void _createEvent(
    MatchGame match, {
    required int? playerId,
    required String category,
    String? playerName,
    int? playerNumber,
    List<int>? playerIds,
  }) {
    _cancelScoringSelectionTimers();
    final player = match.players.cast<MatchPlayer?>().firstWhere(
          (entry) => entry?.id == playerId,
          orElse: () => null,
        );
    final displayName = playerName ??
        (player != null ? _displayPlayerName(match, player) : 'Unbekannt');
    final displayNumber = playerNumber ?? player?.number ?? 0;

    final events = List<MatchEvent>.from(match.events)
      ..add(
        MatchEvent(
          id: nextMatchEventId(match),
          playerId: playerId,
          playerIds:
              playerIds ?? (playerId == null ? const <int>[] : <int>[playerId]),
          playerName: displayName,
          playerNumber: displayNumber,
          kind: _pendingEventKind ?? 'point',
          category: category,
          occurredAt: DateTime.now(),
        ),
      );
    _replaceMatch(recordMatchEvent(match, events.last));
    setState(() {
      _pendingEventKind = null;
      _pendingCategoryPath = <String>[];
      _pendingScorerId = null;
      _pendingScorerIds = <int>[];
      _pendingScorerName = null;
      _pendingScorerNumber = 0;
      _activeSection = 'scoring';
    });
  }

  void _bookPendingEventAsUnknown(MatchGame match) {
    _selectSpecialScorer(match, _unknownScorerId);
  }

  void _backFromPlayerSelection() {
    _cancelScoringSelectionTimers();
    if (_pendingCategoryPath.isEmpty) {
      _cancelEventSelection();
      return;
    }
    setState(() {
      _pendingCategoryPath = <String>[];
      _pendingScorerId = null;
      _pendingScorerIds = <int>[];
      _pendingScorerName = null;
      _pendingScorerNumber = 0;
      _activeSection = 'category-selection';
    });
  }

  void _backToScorerSelection(MatchGame match) {
    setState(() => _activeSection = 'player-selection');
    _scheduleScoringSelectionTimeout(match);
  }

  List<DateTime> _timeoutMarkers(MatchGame match) {
    return match.events
        .where((event) => event.kind == _timeoutKind)
        .map((event) => event.occurredAt)
        .toList();
  }

  // Replays events chronologically: 'point' scores for us, 'error' scores for
  // the opponent, sets end at 25 with two points lead (same rule as the
  // scoreboard).
  List<_SetScore> _computeSets(MatchGame match) {
    return computeMatchSetResults(match);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isLoaded) {
      return const PopScope(
        child: Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    final selectedMatch = _selectedMatch;
    final Widget page;
    if (_activeSection == 'multi-stats' && _selectedMatches.isNotEmpty) {
      final selectedMatches = _selectedMatches;
      page = _buildStatsView(
        _combinedStatsMatch(selectedMatches),
        title: 'Statistik · ${selectedMatches.length} Spiele',
        onBack: _handleSystemBack,
        showSets: false,
        sourceMatches: selectedMatches,
      );
    } else if (selectedMatch != null && _activeSection == null) {
      page = _buildMatchDetailView(selectedMatch);
    } else if (selectedMatch != null && _activeSection == 'info') {
      page = _buildMatchInfoView(selectedMatch);
    } else if (selectedMatch != null && _activeSection == 'scoring') {
      page = _buildScoringView(selectedMatch);
    } else if (selectedMatch != null && _activeSection == 'report') {
      page = _buildMatchReportView(selectedMatch);
    } else if (selectedMatch != null && _activeSection == 'player-selection') {
      page = _buildPlayerSelectionView(selectedMatch);
    } else if (selectedMatch != null &&
        _activeSection == 'category-selection') {
      page = _buildCategorySelectionView(selectedMatch);
    } else if (selectedMatch != null && _activeSection == 'stats') {
      page = _buildStatsView(selectedMatch);
    } else {
      page = _buildMatchListView();
    }
    final scoringPage = selectedMatch != null && _activeSection == 'scoring'
        ? Actions(
            actions: <Type, Action<Intent>>{
              _UndoScoringIntent: CallbackAction<_UndoScoringIntent>(
                onInvoke: (_) {
                  _undoLastMatchAction(_selectedMatch ?? selectedMatch);
                  return null;
                },
              ),
              _RedoScoringIntent: CallbackAction<_RedoScoringIntent>(
                onInvoke: (_) {
                  _redoLastMatchAction(_selectedMatch ?? selectedMatch);
                  return null;
                },
              ),
            },
            child: Shortcuts(
              shortcuts: <ShortcutActivator, Intent>{
                const SingleActivator(
                  LogicalKeyboardKey.keyZ,
                  control: true,
                ): const _UndoScoringIntent(),
                const SingleActivator(
                  LogicalKeyboardKey.keyY,
                  control: true,
                ): const _RedoScoringIntent(),
                const SingleActivator(
                  LogicalKeyboardKey.keyZ,
                  control: true,
                  shift: true,
                ): const _RedoScoringIntent(),
              },
              child: Focus(autofocus: true, child: page),
            ),
          )
        : page;
    return PopScope(
      canPop: _selectedMatchId == null && _activeSection != 'multi-stats',
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleSystemBack();
      },
      child: scoringPage,
    );
  }

  Widget _buildMatchListView() {
    final matches = filterMatchesForOverview(
      _matches,
      query: _matchFilter,
    )
        .where(
            (match) => _teamFilterId == null || match.teamId == _teamFilterId)
        .toList()
      ..sort(compareMatchesByGameTime);
    final matchesByDate = <DateTime, List<MatchGame>>{};
    for (final match in matches) {
      final date = DateTime(
        match.matchDateTime.year,
        match.matchDateTime.month,
        match.matchDateTime.day,
      );
      matchesByDate.putIfAbsent(date, () => <MatchGame>[]).add(match);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selectedMatchIds.isEmpty
              ? 'Punktewertung'
              : '${_selectedMatchIds.length} Spiele ausgewählt',
        ),
        actions: [
          if (_selectedMatchIds.isNotEmpty) ...[
            IconButton(
              key: const ValueKey('multi-match-statistics-button'),
              tooltip: 'Statistik für ${_selectedMatchIds.length} Spiele',
              icon: const Icon(Icons.bar_chart),
              onPressed: _openCombinedStats,
            ),
            IconButton(
              key: const ValueKey('export-selected-matches-button'),
              tooltip: '${_selectedMatchIds.length} Spiele exportieren',
              icon: const Icon(Icons.file_download_outlined),
              onPressed: () =>
                  AppBackupService.shareMatches(context, _selectedMatches),
            ),
            IconButton(
              key: const ValueKey('clear-match-selection-button'),
              tooltip: 'Auswahl aufheben',
              icon: const Icon(Icons.close),
              onPressed: _clearMatchSelection,
            ),
          ],
          IconButton(
            tooltip: 'Import',
            icon: const Icon(Icons.upload_outlined),
            onPressed: _importBackup,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                key: const ValueKey('new-game-button'),
                leading: const CircleAvatar(
                  child: Icon(Icons.add),
                ),
                title: const Text('Neues Spiel erfassen'),
                subtitle: const Text('Spielinfos anlegen'),
                onTap: _openNewMatchForm,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('match-filter'),
              controller: _matchFilterController,
              decoration: InputDecoration(
                labelText: 'Spiele filtern',
                hintText: 'Gegner, Ort, Spieler, Stichwort ...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _matchFilter.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Filter löschen',
                        onPressed: () {
                          _matchFilterController.clear();
                          setState(() => _matchFilter = '');
                        },
                        icon: const Icon(Icons.clear),
                      ),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) => setState(() => _matchFilter = value),
            ),
            if (_teamFilterId != null)
              Align(
                alignment: Alignment.centerLeft,
                child: InputChip(
                  key: const ValueKey('match-team-filter'),
                  label: Text(_teams
                          .where((team) => team.id == _teamFilterId)
                          .firstOrNull
                          ?.name ??
                      'Mannschaft'),
                  onDeleted: () => setState(() => _teamFilterId = null),
                ),
              ),
            const SizedBox(height: 12),
            if (matches.isEmpty && _matches.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Noch keine Spiele erfasst.'),
                ),
              )
            else if (matches.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Keine Spiele für diese Filter gefunden.'),
                ),
              )
            else
              for (final group in matchesByDate.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.calendar_month_outlined,
                        size: 18,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _formatDate(group.key),
                        key: ValueKey(
                          'match-date-group-${group.key.year}-${group.key.month}-${group.key.day}',
                        ),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Divider(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                for (var index = 0; index < group.value.length; index++)
                  Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              margin: const EdgeInsets.only(top: 20),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                            if (index < group.value.length - 1)
                              Container(
                                width: 2,
                                height: 72,
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant,
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: ListTile(
                            key: ValueKey('match-row-${group.value[index].id}'),
                            leading: _selectedMatchIds.isEmpty
                                ? _buildMatchIcon(context, group.value[index])
                                : Checkbox(
                                    key: ValueKey(
                                      'select-match-${group.value[index].id}',
                                    ),
                                    value: _selectedMatchIds
                                        .contains(group.value[index].id),
                                    onChanged: (_) => _toggleMatchSelection(
                                      group.value[index].id,
                                    ),
                                  ),
                            title: Text(
                              group.value[index].opponentTeam.isEmpty
                                  ? 'Neues Spiel'
                                  : 'vs. ${group.value[index].opponentTeam}',
                            ),
                            subtitle: Text(_matchSubtitle(group.value[index])),
                            trailing: _selectedMatchIds.isNotEmpty
                                ? null
                                : const Icon(Icons.chevron_right),
                            selected: _selectedMatchIds
                                .contains(group.value[index].id),
                            onLongPress: () =>
                                _toggleMatchSelection(group.value[index].id),
                            onTap: _selectedMatchIds.isNotEmpty
                                ? () => _toggleMatchSelection(
                                      group.value[index].id,
                                    )
                                : () => _showMatchDetail(
                                      group.value[index].id,
                                    ),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
          ],
        ),
      ),
    );
  }

  Widget _buildMatchDetailView(MatchGame match) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
            match.opponentTeam.isEmpty ? 'Spiel' : 'vs. ${match.opponentTeam}'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _closeMatchDetail,
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _DetailTile(
              title: 'Spielinfos',
              subtitle:
                  '${match.matchType} • ${match.location.isEmpty ? 'Ort offen' : match.location}',
              icon: Icons.info_outline,
              onTap: () => _showMatchDetail(match.id, section: 'info'),
            ),
            const SizedBox(height: 12),
            _DetailTile(
              title: 'Punktewertung',
              subtitle:
                  '${match.players.length} Spieler • ${match.events.length} Einträge',
              icon: Icons.sports_volleyball,
              onTap: () => _showMatchDetail(match.id, section: 'scoring'),
            ),
            const SizedBox(height: 12),
            _DetailTile(
              title: 'Spielbericht',
              subtitle: match.matchReport.trim().isEmpty
                  ? 'Freitext zum Spiel verfassen'
                  : 'Spielbericht lesen oder bearbeiten',
              icon: Icons.description_outlined,
              onTap: () => _openMatchReport(match, returnSection: null),
            ),
            const SizedBox(height: 12),
            _DetailTile(
              title: 'Statistik',
              subtitle: 'Punkte und Fehler nach Art',
              icon: Icons.bar_chart,
              onTap: () => _showMatchDetail(match.id, section: 'stats'),
            ),
            const SizedBox(height: 12),
            _DetailTile(
              title: 'Verlauf',
              subtitle:
                  '${match.events.length} Einträge chronologisch anzeigen',
              icon: Icons.history,
              onTap: () => _openMatchHistory(match),
            ),
            const SizedBox(height: 12),
            _DetailTile(
              title: 'Spiel teilen',
              subtitle: 'Punktewertung als Backup teilen oder speichern',
              icon: Icons.share_outlined,
              onTap: () => AppBackupService.shareMatch(context, match),
            ),
            const SizedBox(height: 12),
            _DetailTile(
              title: 'Export',
              subtitle: 'Statistik, Spielverlauf und Spielbericht',
              icon: Icons.picture_as_pdf_outlined,
              onTap: () =>
                  AppBackupService.exportCompleteMatchPdf(context, match),
            ),
            const SizedBox(height: 12),
            _DetailTile(
              title: 'Spiel löschen',
              subtitle: 'Spiel und Statistik unwiderruflich entfernen',
              icon: Icons.delete_outline,
              color: const Color(0xFFFFB74D),
              onTap: () => _deleteMatch(match),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMatchInfoView(MatchGame match) {
    final selectedTeam = match.teamId == null
        ? null
        : _teams.cast<Team?>().firstWhere(
              (team) => team?.id == match.teamId,
              orElse: () => null,
            );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Spielinfos'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => _showMatchDetail(match.id),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              key: const ValueKey('match-location-input'),
              controller: _locationController,
              onChanged: (value) =>
                  _updateMatchInfo(match, location: value.trim()),
              decoration: const InputDecoration(
                labelText: 'Spielort',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              key: const ValueKey('match-team-select'),
              initialValue: match.teamId,
              decoration: const InputDecoration(
                labelText: 'Eigenes Team',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Kein Team auswählen'),
                ),
                ..._teams.map(
                  (team) => DropdownMenuItem<int?>(
                    value: team.id,
                    child: Text(
                        team.name.isEmpty ? 'Unbenanntes Team' : team.name),
                  ),
                ),
              ],
              onChanged: (teamId) => _selectTeam(match, teamId),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: const ValueKey('match-league-select'),
              initialValue: match.league.isEmpty ? null : match.league,
              decoration: const InputDecoration(
                labelText: 'Spielklasse',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Keine Spielklasse auswählen'),
                ),
                ..._leagues.map(
                  (league) => DropdownMenuItem<String?>(
                    value: league,
                    child: Text(league),
                  ),
                ),
              ],
              onChanged: (league) =>
                  _updateMatchInfo(match, league: league ?? ''),
            ),
            const SizedBox(height: 12),
            if (selectedTeam != null) ...[
              const Text(
                'Trainer beim Spiel',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              if (selectedTeam.coaches.isEmpty)
                const Text('Im ausgewählten Team sind keine Trainer angelegt.')
              else
                for (final coach in selectedTeam.coaches)
                  Row(
                    children: [
                      Checkbox(
                        key: ValueKey('select-match-coach-${coach.id}'),
                        value:
                            match.coaches.any((entry) => entry.id == coach.id),
                        onChanged: (selected) =>
                            _toggleCoach(match, coach, selected ?? false),
                      ),
                      Expanded(child: Text(coach.name)),
                    ],
                  ),
            ],
            if (selectedTeam != null) const SizedBox(height: 12),
            Row(
              children: [
                IconButton.filled(
                  key: const ValueKey('add-coach-button'),
                  onPressed: () => _addCoachToMatch(match),
                  style: IconButton.styleFrom(
                    backgroundColor: AppPalette.green,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.add, color: Colors.white),
                  tooltip: 'Trainer hinzufügen',
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const ValueKey('coach-name-input'),
                    controller: _coachNameController,
                    decoration: const InputDecoration(
                      labelText: 'Trainername',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            for (final coach in match.coaches.where(
              (entry) =>
                  selectedTeam?.coaches.every(
                    (teamCoach) => teamCoach.id != entry.id,
                  ) ??
                  true,
            ))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(coach.name),
                subtitle: const Text('Zusätzlicher Trainer'),
                trailing: IconButton(
                  onPressed: () => _removeCoachFromMatch(match, coach),
                  icon: const Icon(Icons.remove_circle_outline),
                  tooltip: 'Trainer entfernen',
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('match-opponent-input'),
              controller: _opponentController,
              onChanged: (value) =>
                  _updateMatchInfo(match, opponentTeam: value.trim()),
              decoration: const InputDecoration(
                labelText: 'Gegnerteam',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: match.matchType,
              decoration: const InputDecoration(
                labelText: 'Spieltyp',
                border: OutlineInputBorder(),
              ),
              items: _matchTypes
                  .map(
                    (type) => DropdownMenuItem<String>(
                      value: type,
                      child: Text(type),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  _updateMatchInfo(match, matchType: value);
                }
              },
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Datum',
                border: OutlineInputBorder(),
              ),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today),
                title: Text(_formatDate(match.matchDateTime)),
                onTap: () async {
                  final selectedDate = await showDatePicker(
                    context: context,
                    initialDate: match.matchDateTime,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (selectedDate != null && mounted) {
                    _updateMatchInfo(
                      match,
                      matchDateTime: DateTime(
                        selectedDate.year,
                        selectedDate.month,
                        selectedDate.day,
                        match.matchDateTime.hour,
                        match.matchDateTime.minute,
                      ),
                    );
                  }
                },
              ),
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Uhrzeit',
                border: OutlineInputBorder(),
              ),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule),
                title: Text(_formatTime(match.matchDateTime)),
                onTap: () async {
                  final selectedTime = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.fromDateTime(match.matchDateTime),
                  );
                  if (selectedTime != null && mounted) {
                    _updateMatchInfo(
                      match,
                      matchDateTime: DateTime(
                        match.matchDateTime.year,
                        match.matchDateTime.month,
                        match.matchDateTime.day,
                        selectedTime.hour,
                        selectedTime.minute,
                      ),
                    );
                  }
                },
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('match-tag-input'),
              controller: _matchTagController,
              onChanged: (value) =>
                  _updateMatchInfo(match, matchTag: value.trim()),
              decoration: const InputDecoration(
                labelText: 'Spieltag / Stichwort',
                hintText: 'z. B. Samstag, Liga, Testspiel',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            _InfoRow(
                label: 'Angelegt', value: _formatDateTime(match.createdAt)),
            const SizedBox(height: 24),
            const Text(
              'Team / Spieler',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            _buildPlayerEditor(match),
            const SizedBox(height: 16),
            _buildRotationSetupButton(match),
          ],
        ),
      ),
    );
  }

  ScoreboardRotationState _initialRotationForMatch(MatchGame match) {
    final league = _leagues.contains(match.league) ? match.league : 'Herren';
    final count = rotationPlayerCount(league);
    final team = _teams.cast<Team?>().firstWhere(
          (entry) => entry?.id == match.teamId,
          orElse: () => null,
        );
    final players = match.players
        .map(
          (player) => RotationPlayer(
            id: 'match-${player.id}',
            name: _displayPlayerName(match, player),
            number: player.number > 0 ? player.number : null,
          ),
        )
        .toList();
    return ScoreboardRotationState(
      league: league,
      left: RotationTeamState(
        name: team?.name ?? 'Eigenes Team',
        players: players,
        positions: List<String?>.generate(
          count,
          (index) => index < players.length ? players[index].id : null,
        ),
      ),
      right: RotationTeamState(
        name: match.opponentTeam,
        positions: List<String?>.filled(count, null),
      ),
      servingSide: -1,
    );
  }

  Future<bool> _configureMatchRotation(
    MatchGame match, {
    bool isSetStart = false,
  }) async {
    if (matchIsEnded(match)) return false;
    final canSetNextLineup = _lastSetIsFinished(match);
    final current = canSetNextLineup
        ? (_rotationAfterEvents(match) ?? _initialRotationForMatch(match))
        : match.rotationSetup ?? _initialRotationForMatch(match);
    final initial = rotationWithMatchRoster(
      current,
      match,
      displayPlayerName: (player) => _displayPlayerName(match, player),
    );
    final result = await Navigator.of(context).push<RotationSetupResult>(
      MaterialPageRoute<RotationSetupResult>(
        builder: (_) => RotationSetupPage(
          database: widget.database,
          initial: initial,
          singleSideCourt: true,
          showOnLeft: match.rotationIsOnLeft,
        ),
      ),
    );
    if (result == null || !mounted) return false;
    final updated = result.rotation;
    if (jsonEncode(match.rotationSetup?.toJson()) ==
            jsonEncode(updated.toJson()) &&
        match.rotationIsOnLeft == result.showOnLeft &&
        !isSetStart) {
      return true;
    }
    final event = MatchEvent(
      id: nextMatchEventId(match),
      playerId: null,
      playerName: 'Aufstellung',
      playerNumber: 0,
      kind: 'lineup',
      category: 'Startaufstellung',
      occurredAt: DateTime.now(),
      rotationState: updated,
    );
    _replaceMatch(
      match.copyWith(
        rotationSetup: match.rotationSetup ?? updated,
        rotationIsOnLeft: result.showOnLeft,
        events: <MatchEvent>[...match.events, event],
      ),
    );
    return true;
  }

  bool _matchHasScoredPoints(MatchGame match) => match.events.any(
        (event) =>
            event.kind == 'point' ||
            event.kind == 'error' ||
            event.kind == matchScoreCorrectionKind,
      );

  bool _lastSetIsFinished(MatchGame match) =>
      _computeSets(match).lastOrNull?.isFinished == true;

  Widget _buildRotationSetupButton(MatchGame match) {
    return OutlinedButton.icon(
      key: const ValueKey('match-rotation-setup-button'),
      onPressed: matchIsEnded(match) ||
              (_matchHasScoredPoints(match) && !_lastSetIsFinished(match))
          ? null
          : () => _configureMatchRotation(match),
      icon: const Icon(Icons.rotate_right),
      label: Text(
        matchIsEnded(match)
            ? 'Spiel beendet'
            : _lastSetIsFinished(match)
                ? 'Startaufstellung für nächsten Satz festlegen'
                : match.rotationSetup == null
                    ? 'Startaufstellung und Rotation festlegen'
                    : 'Startaufstellung bearbeiten',
      ),
    );
  }

  ScoreboardRotationState? _rotationAfterEvents(MatchGame match) {
    return rotationAfterMatchEvents(match);
  }

  Widget _buildMatchRotation(MatchGame match) {
    final rotation = _rotationAfterEvents(match)!;
    final isMatchEnded = matchIsEnded(match);
    final sourceTeam = match.teamId == null
        ? null
        : _teams.cast<Team?>().firstWhere(
              (entry) => entry?.id == match.teamId,
              orElse: () => null,
            );
    return MatchRotationView(
      rotation: rotation,
      serveNumber: currentMatchServe(match).number,
      teamName: rotation.left.name,
      teamColor: sourceTeam?.primaryColorValue == null
          ? const Color(0xFF1976D2)
          : Color(sourceTeam!.primaryColorValue!),
      showOnLeft: match.rotationIsOnLeft,
      onSideChanged: isMatchEnded
          ? null
          : (showOnLeft) => _replaceMatch(
                match.copyWith(rotationIsOnLeft: showOnLeft),
              ),
      onSubstitute: isMatchEnded
          ? null
          : (position) => _chooseSubstituteForPosition(match, position),
      onEdit: isMatchEnded ||
              (_matchHasScoredPoints(match) && !_lastSetIsFinished(match))
          ? null
          : () => _configureMatchRotation(match),
      onManualRotate: isMatchEnded ? null : () => _rotateMatchManually(match),
      onPositionSwap: isMatchEnded
          ? null
          : (first, second) =>
              _swapMatchRotationPositions(match, first, second),
      onServingSideChanged:
          isMatchEnded ? null : () => _changeServingSide(match),
    );
  }

  Future<void> _chooseSubstituteForPosition(
    MatchGame match,
    int position,
  ) async {
    if (matchIsEnded(match)) return;
    final rotation = _rotationAfterEvents(match);
    if (rotation == null) return;
    final outgoingId = position < rotation.left.positions.length
        ? rotation.left.positions[position]
        : null;
    final outgoingPlayer = outgoingId == null
        ? null
        : rotation.left.players
            .where((player) => player.id == outgoingId)
            .firstOrNull;
    final activeRotationIds = rotation.left.positions.toSet();
    final benchPlayers = match.players
        .where((player) => !activeRotationIds.contains('match-${player.id}'))
        .toList();
    if (benchPlayers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Keine weiteren Bankspieler verfügbar.')),
      );
      return;
    }

    final selectedPlayer = await showModalBottomSheet<MatchPlayer>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text('Einwechseln auf Position ${position + 1}')),
            for (final player in benchPlayers)
              ListTile(
                key: ValueKey('substitute-match-player-${player.id}'),
                leading: CircleAvatar(child: Text('${player.number}')),
                title: Text(player.name),
                subtitle: const Text('Bank'),
                onTap: () => Navigator.of(sheetContext).pop(player),
              ),
          ],
        ),
      ),
    );
    if (selectedPlayer == null || !mounted) return;

    final events = List<MatchEvent>.from(match.events)
      ..add(
        MatchEvent(
          id: nextMatchEventId(match),
          playerId: selectedPlayer.id,
          playerName: selectedPlayer.name,
          playerNumber: selectedPlayer.number,
          kind: 'substitution',
          category: 'Spielerwechsel',
          occurredAt: DateTime.now(),
          rotationPosition: position,
          replacedPlayerId: outgoingPlayer == null
              ? null
              : int.tryParse(outgoingPlayer.id.replaceFirst('match-', '')),
          replacedPlayerName: outgoingPlayer?.name,
          replacedPlayerNumber: outgoingPlayer?.number,
        ),
      );
    _replaceMatch(match.copyWith(events: events));
  }

  Widget _buildPlayerEditor(MatchGame match) {
    final team = match.teamId == null
        ? null
        : _teams.cast<Team?>().firstWhere(
              (entry) => entry?.id == match.teamId,
              orElse: () => null,
            );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (team != null) ...[
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Kader für dieses Spiel',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                key: const ValueKey('sync-team-player-numbers'),
                tooltip: 'Trikotnummern aus Team übernehmen',
                onPressed: () => _syncTeamPlayerNumbers(match),
                icon: const Icon(Icons.sync),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (team.players.isEmpty)
            const Text('Im ausgewählten Team sind noch keine Spieler angelegt.')
          else
            for (final teamPlayer in team.players)
              Builder(
                builder: (context) {
                  final matchPlayer =
                      match.players.cast<MatchPlayer?>().firstWhere(
                            (entry) =>
                                entry?.sourceTeamId == team.id &&
                                entry?.teamPlayerId == teamPlayer.id,
                            orElse: () => null,
                          );
                  final isSelected = matchPlayer != null;
                  return Row(
                    children: [
                      Checkbox(
                        key: ValueKey('select-team-player-${teamPlayer.id}'),
                        value: isSelected,
                        onChanged: (selected) => _toggleTeamPlayer(
                          match,
                          teamPlayer,
                          selected ?? false,
                        ),
                      ),
                      Expanded(child: Text(teamPlayer.name)),
                      SizedBox(
                        width: 96,
                        child: TextFormField(
                          key: ValueKey('team-player-number-${teamPlayer.id}'),
                          enabled: isSelected,
                          controller: matchPlayer == null
                              ? null
                              : _teamPlayerNumberController(match, matchPlayer),
                          initialValue: matchPlayer == null
                              ? teamPlayer.number?.toString() ?? ''
                              : null,
                          keyboardType: TextInputType.number,
                          onFieldSubmitted: (value) {
                            if (matchPlayer != null) {
                              _updateTeamPlayerNumber(
                                  match, matchPlayer, value);
                            }
                          },
                          onTapOutside: (_) {
                            if (matchPlayer != null) {
                              _updateTeamPlayerNumber(
                                match,
                                matchPlayer,
                                _teamPlayerNumberController(match, matchPlayer)
                                    .text,
                              );
                            }
                          },
                          decoration: const InputDecoration(labelText: 'Nr.'),
                        ),
                      ),
                    ],
                  );
                },
              ),
          const Divider(height: 32),
        ],
        Row(
          children: [
            IconButton.filled(
              key: const ValueKey('add-player-button'),
              onPressed: () => _addPlayerToMatch(match),
              style: IconButton.styleFrom(
                backgroundColor: AppPalette.green,
                foregroundColor: Colors.white,
              ),
              icon: Icon(
                _editingMatchPlayerId == null ? Icons.add : Icons.save,
                color: Colors.white,
              ),
              tooltip: _editingMatchPlayerId == null
                  ? 'Spieler hinzufügen'
                  : 'Spieler speichern',
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                key: const ValueKey('player-name-input'),
                controller: _playerNameController,
                decoration: const InputDecoration(
                  labelText: 'Spielername',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 110,
              child: TextField(
                key: const ValueKey('player-number-input'),
                controller: _playerNumberController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Nr.',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            if (_editingMatchPlayerId != null)
              IconButton(
                key: const ValueKey('cancel-edit-match-player'),
                tooltip: 'Bearbeitung abbrechen',
                onPressed: _cancelEditingMatchPlayer,
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (match.players.isEmpty)
          const Text('Noch keine Spieler angelegt.')
        else
          for (final player in match.players)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(player.name),
              subtitle: Text('Trikot ${player.number}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: ValueKey('edit-match-player-${player.id}'),
                    onPressed: () => _startEditingMatchPlayer(player),
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: 'Spieler bearbeiten',
                  ),
                  IconButton(
                    onPressed: () => _removePlayerFromMatch(match, player),
                    icon: const Icon(Icons.remove_circle_outline),
                    tooltip: 'Spieler entfernen',
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Future<void> _correctScore(MatchGame match) async {
    final initial = matchScoringDisplaySets(_computeSets(match)).last;
    final result = await showDialog<({int us, int opponent})>(
      context: context,
      builder: (_) =>
          _ScoreCorrectionDialog(us: initial.us, opponent: initial.opponent),
    );
    if (result == null || !mounted) return;
    final current = _matches.where((entry) => entry.id == match.id).firstOrNull;
    if (current == null || matchIsEnded(current)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Der Punktestand kann nicht mehr geändert werden.')));
      return;
    }
    final previous = matchScoringDisplaySets(_computeSets(current)).last;
    if (previous.us == result.us && previous.opponent == result.opponent) {
      return;
    }
    final now = DateTime.now();
    final lastEventAt = current.events.fold<DateTime?>(
        null,
        (latest, event) => latest == null || event.occurredAt.isAfter(latest)
            ? event.occurredAt
            : latest);
    final event = MatchEvent(
      id: nextMatchEventId(current),
      playerId: null,
      playerName: 'Punktestand',
      playerNumber: 0,
      kind: matchScoreCorrectionKind,
      category:
          '${previous.us}:${previous.opponent} → ${result.us}:${result.opponent}',
      occurredAt: lastEventAt != null && now.isBefore(lastEventAt)
          ? lastEventAt
          : now,
      correctedUs: result.us,
      correctedOpponent: result.opponent,
    );
    _replaceMatch(recordMatchEvent(current, event));
  }

  Widget _buildScoringView(MatchGame match) {
    final isMatchEnded = matchIsEnded(match);
    final sets = _computeSets(match);
    final timeoutCounts = currentSetTimeoutCounts(match);
    final teamTimeouts = timeoutCounts.team;
    final opponentTimeouts = timeoutCounts.opponent;
    final timeoutsAvailable = teamTimeouts < 2 || opponentTimeouts < 2;
    final serve = currentMatchServe(match);
    final rotation = _rotationAfterEvents(match);
    final servingPlayerId =
        serve.side == 0 ? rotation?.left.positions.firstOrNull : null;
    final servingPlayer = rotation?.left.players
        .where((player) => player.id == servingPlayerId)
        .firstOrNull;
    final scoreSets = matchScoringDisplaySets(sets);
    final scoringBody = Scaffold(
      appBar: AppBar(
        title: const Text('Punktewertung'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => _showMatchDetail(match.id),
        ),
        actions: [
          IconButton(
            key: const ValueKey('quick-match-stats-button'),
            tooltip: 'Schnellstatistik',
            onPressed: () => _showQuickMatchStats(match),
            icon: const Icon(Icons.insights_outlined),
          ),
          IconButton(
            key: const ValueKey('add-timeline-note'),
            tooltip: 'Notiz in Verlauf einfügen',
            onPressed: () => _addTimelineNote(match),
            icon: const Icon(Icons.note_add_outlined),
          ),
          IconButton(
            key: const ValueKey('undo-last-match-action'),
            tooltip: 'Rückgängig (Ctrl+Z)',
            onPressed: lastMatchActionEvent(match) == null
                ? null
                : () => _undoLastMatchAction(match),
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            key: const ValueKey('redo-last-match-action'),
            tooltip: 'Wiederholen (Ctrl+Y)',
            onPressed: _redoEventsByMatchId[match.id]?.isNotEmpty == true
                ? () => _redoLastMatchAction(match)
                : null,
            icon: const Icon(Icons.redo),
          ),
          IconButton(
            key: const ValueKey('edit-last-booking'),
            tooltip: 'Letzte Buchung bearbeiten',
            onPressed: match.events.any(
              (event) => event.kind == 'point' || event.kind == 'error',
            )
                ? () => _editLastBooking(match)
                : null,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            key: const ValueKey('match-history-appbar-button'),
            icon: const Icon(Icons.history),
            tooltip: 'Verlauf',
            onPressed: () => _openMatchHistory(match),
          ),
          IconButton(
            key: const ValueKey('end-match-button'),
            tooltip: isMatchEnded ? 'Spiel ist beendet' : 'Spiel beenden',
            onPressed: isMatchEnded ? null : () => _endMatch(match),
            icon: Icon(
              isMatchEnded ? Icons.flag : Icons.flag_outlined,
            ),
          ),
          PopupMenuButton<String>(
            key: const ValueKey('scoring-more-menu'),
            tooltip: 'Weitere Aktionen',
            onSelected: (value) {
              if (value == 'report') _openMatchReport(match);
            },
            itemBuilder: (context) => [
              const PopupMenuItem<String>(
                value: 'report',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.description_outlined),
                  title: Text('Spielbericht'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isMatchEnded)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Card(
                    child: ListTile(
                      leading: Icon(Icons.flag),
                      title: Text('Spiel beendet'),
                      subtitle: Text('Mit „Rückgängig“ wieder fortsetzen.'),
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(child: _ClockTile(clockText: _clockText)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StopwatchTile(
                      stopwatchText: _stopwatchTextFor(match),
                      stopwatchRunning: match.stopwatchRunning,
                      onToggle: () => _toggleStopwatch(match),
                      onReset: () => _resetStopwatch(match),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                serve.side == -1
                    ? 'Aufschlag: noch nicht ausgewählt'
                    : 'Aufschlag: ${serve.side == 0 ? 'Eigenes Team${servingPlayer == null ? '' : ' · ${servingPlayer.name}'}' : 'Gegner'} · ${serve.number}. Aufschlag',
                key: const ValueKey('match-current-serve'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 140,
                child: FilledButton.icon(
                  key: const ValueKey('record-point-button'),
                  onPressed: isMatchEnded
                      ? null
                      : () => _startEventSelection(match, isPoint: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFaed581),
                    foregroundColor: Colors.white,
                    textStyle: TextStyle(
                      fontFamily:
                          Theme.of(context).textTheme.labelLarge?.fontFamily,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.add_circle, size: 40),
                  label: const Text('Punkt'),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 140,
                child: FilledButton.icon(
                  key: const ValueKey('record-error-button'),
                  onPressed: isMatchEnded
                      ? null
                      : () => _startEventSelection(match, isPoint: false),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFe57373),
                    foregroundColor: Colors.white,
                    textStyle: TextStyle(
                      fontFamily:
                          Theme.of(context).textTheme.labelLarge?.fontFamily,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.error_outline, size: 40),
                  label: const Text('Fehler'),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 92,
                child: FilledButton.icon(
                  key: const ValueKey('record-timeout-button'),
                  onPressed: !isMatchEnded && timeoutsAvailable
                      ? () => _recordTimeout(match)
                      : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFfff176),
                    foregroundColor: Colors.black,
                    disabledBackgroundColor: Colors.grey.shade300,
                    disabledForegroundColor: Colors.red,
                    textStyle: TextStyle(
                      fontFamily:
                          Theme.of(context).textTheme.labelLarge?.fontFamily,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.schedule, size: 40),
                  label: Text(
                    'Auszeit\n$teamTimeouts:$opponentTimeouts',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('finish-set-button'),
                  onPressed: isMatchEnded ? null : () => _endSetManually(match),
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Satz beenden'),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _SetsTile(sets: scoreSets)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _PointsTile(
                      sets: scoreSets,
                      onTap: () => setState(
                        () => _largeScoreVisible = true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('correct-match-score'),
                  onPressed: isMatchEnded ? null : () => _correctScore(match),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Punktestand korrigieren'),
                ),
              ),
              const SizedBox(height: 20),
              if (match.rotationSetup == null)
                _buildRotationSetupButton(match)
              else
                _buildMatchRotation(match),
            ],
          ),
        ),
      ),
    );

    if (_largeScoreVisible) {
      final finishedSets = scoreSets.where((set) => set.isFinished).toList();
      final setsWonByUs =
          finishedSets.where((set) => set.us > set.opponent).length;
      final setsWonByOpponent =
          finishedSets.where((set) => set.opponent > set.us).length;
      final currentSet = scoreSets.last;
      return Stack(
        children: [
          scoringBody,
          Positioned.fill(
            child: GestureDetector(
              key: const ValueKey('large-score-overlay'),
              onTap: () => setState(() => _largeScoreVisible = false),
              behavior: HitTestBehavior.opaque,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                child: SafeArea(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32,
                          vertical: 16,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.contain,
                                  child: Text(
                                    '${currentSet.us}',
                                    key: const ValueKey('large-score-left'),
                                    style: const TextStyle(
                                      fontSize: 300,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            FittedBox(
                              fit: BoxFit.contain,
                              child: Text(
                                '$setsWonByUs : $setsWonByOpponent',
                                key: const ValueKey('large-set-score'),
                                style: const TextStyle(
                                  fontSize: 72,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.grey,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.contain,
                                  child: Text(
                                    '${currentSet.opponent}',
                                    key: const ValueKey('large-score-right'),
                                    style: const TextStyle(
                                      fontSize: 300,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return scoringBody;
  }

  void _openMatchReport(
    MatchGame match, {
    String? returnSection = 'scoring',
  }) {
    _matchReportController.text = match.matchReport;
    setState(() {
      _reportReturnSection = returnSection;
      _activeSection = 'report';
    });
  }

  void _updateMatchReport(MatchGame match, String report) {
    _replaceMatch(match.copyWith(matchReport: report));
  }

  Widget _buildMatchReportView(MatchGame match) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Spielbericht'),
        leading: IconButton(
          tooltip: _reportReturnSection == null
              ? 'Zur Spielübersicht'
              : 'Zur Punktewertung',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => setState(() {
            _activeSection = _reportReturnSection;
            _reportReturnSection = 'scoring';
          }),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: const ValueKey('match-report-input'),
            controller: _matchReportController,
            onChanged: (value) => _updateMatchReport(match, value),
            minLines: null,
            maxLines: null,
            expands: true,
            textAlign: TextAlign.left,
            textAlignVertical: TextAlignVertical.top,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Spielbericht verfassen ...',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
        ),
      ),
    );
  }

  void _openMatchHistory(MatchGame match) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => _MatchHistoryPage(
          match: match,
          onMatchChanged: _replaceMatch,
        ),
      ),
    );
  }

  Widget _buildPlayerSelectionView(MatchGame match) {
    final category = _pendingCategoryPath.firstOrNull;
    final isServe = category == 'Aufschlag';
    final isSet = category == 'Zuspiel';
    final highlightedId =
        isServe ? _servingPlayerId(match) : isSet ? _setterPlayerId(match) : null;
    final players = _fieldPlayersForScoring(match);
    final orderedPlayers = isServe && highlightedId != null
        ? [
            ...players.where((player) => player.id == highlightedId),
            ...players.where((player) => player.id != highlightedId),
          ]
        : players;
    return MatchScorerSelectionView(
      players: orderedPlayers,
      highlightedPlayerId: highlightedId,
      highlightLabel: isSet ? 'Zuspieler' : 'Aufschlag',
      countdownProgress: _scoringSelectionProgress,
      displayPlayerName: (player) => _displayPlayerName(match, player),
      onBack: _backFromPlayerSelection,
      onBookUnknown: () => _bookPendingEventAsUnknown(match),
      onMultiSelectStarted: () {
        _cancelScoringSelectionTimers();
        setState(() {});
      },
      onSelectSpecial: (scorerId) => _selectSpecialScorer(match, scorerId),
      onSelectPlayer: (player) => _selectPlayerForEvent(match, player),
      onSelectPlayers: (players) => _selectScorersForEvent(
        match,
        scorerIds: players.map((player) => player.id).toList(),
        scorerName: players.map((player) => player.name).join(', '),
        scorerNumber: players.first.number,
      ),
    );
  }

  Widget _buildCategorySelectionView(MatchGame match) {
    final isPoint = _pendingEventKind == 'point';
    final hideServePoint = isPoint &&
        _pendingCategoryPath.isEmpty &&
        currentMatchServe(match).side == 1;
    final categories = _categoriesAtPendingPath()
        .where((category) => !hideServePoint || category.label != 'Aufschlag')
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _pendingCategoryPath.isEmpty
              ? isPoint
                  ? 'Punktart auswählen'
                  : 'Fehler auswählen'
              : _pendingScorerId != null
                  ? '${_pendingCategoryPath.last} spezifizieren'
                  : _pendingCategoryPath.last,
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _pendingCategoryPath.isEmpty
              ? _cancelEventSelection
              : _pendingScorerId != null && _pendingCategoryPath.length == 1
                  ? () => _backToScorerSelection(match)
                  : () => setState(() {
                        _pendingCategoryPath = _pendingCategoryPath.sublist(
                            0, _pendingCategoryPath.length - 1);
                      }),
        ),
      ),
      bottomNavigationBar: _scoringSelectionProgress > 0
          ? SizedBox(
              height: 4,
              child: LinearProgressIndicator(
                value: _scoringSelectionProgress,
                minHeight: 4,
              ),
            )
          : null,
      body: SafeArea(
        child: ListView.separated(
          key: ValueKey('scoring-categories-${_pendingCategoryPath.join('/')}'),
          padding: const EdgeInsets.all(16),
          itemCount: categories.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final category = categories[index];
            final categoryPath = <String>[
              ..._pendingCategoryPath,
              category.label,
            ];
            return SizedBox(
              width: double.infinity,
              height: 140,
              child: Card(
                child: InkWell(
                  key: ValueKey(
                    'select-category-${categoryPath.join('-')}',
                  ),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _selectCategoryForEvent(match, category),
                  child: Center(
                    child: ListTile(
                      title: Text.rich(
                        scoringCategoryLabelSpan(
                          category.label,
                          highlightColor: Theme.of(context).iconTheme.color ??
                              Theme.of(context).colorScheme.primary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      trailing:
                          category.children.isNotEmpty || category.requiresText
                              ? const Icon(Icons.chevron_right)
                              : null,
                      minVerticalPadding: 24,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildStatsView(
    MatchGame match, {
    String title = 'Statistik',
    VoidCallback? onBack,
    bool showSets = true,
    List<MatchGame>? sourceMatches,
  }) {
    final statisticsMatch = _matchWithAggregateScorerRows(match);
    final totalPoints =
        match.events.where((event) => event.kind == 'point').length;
    final totalErrors =
        match.events.where((event) => event.kind == 'error').length;
    final opponentErrorEvents =
        match.events.where((event) => event.isOpponentError).toList();
    final sets = _computeSets(match);
    final comparisonMatches = List<MatchGame>.from(sourceMatches ?? [])
      ..sort((first, second) => compareMatchesByGameTime(second, first));
    final matchRanges = sourceMatches == null
        ? const <MatchTimeRange>[]
        : matchTimeRangesFor(sourceMatches);
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: onBack ?? () => _showMatchDetail(match.id),
        ),
        actions: [
          IconButton(
            key: const ValueKey('export-match-stats-pdf'),
            tooltip: 'Export',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => _exportStatisticsPdf(
              statisticsMatch,
              title: title,
              sourceMatches: sourceMatches,
            ),
          ),
          if (sourceMatches != null && sourceMatches.length > 1)
            IconButton(
              key: const ValueKey('export-complete-multiexport-pdf'),
              tooltip: 'Komplettexport',
              icon: const Icon(Icons.library_books_outlined),
              onPressed: () => AppBackupService.exportCompleteMatchPdf(
                context,
                statisticsMatch,
                sourceMatches: sourceMatches,
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (sourceMatches != null && sourceMatches.isNotEmpty) ...[
              _SelectedMatchesSummary(
                matches: sourceMatches,
                teams: _teams,
              ),
              const SizedBox(height: 12),
            ],
            if (showSets && sets.isNotEmpty) ...[
              _SetsOverview(sets: sets),
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                Expanded(
                  child: _StatisticsTotalCard(
                    key: const ValueKey('statistics-total-points'),
                    title: 'Punkte gesamt',
                    value: totalPoints,
                    color: Colors.green,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatisticsTotalCard(
                    key: const ValueKey('statistics-total-errors'),
                    title: 'Fehler gesamt',
                    value: totalErrors,
                    color: const Color(0xFFc62828),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatisticsTotalCard(
                    key: const ValueKey('statistics-total-opponent-errors'),
                    title: 'Gegnerfehler gesamt',
                    value: opponentErrorEvents.length,
                    color: const Color(0xFF64B5F6),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final pointTable = _CategoryTreeStatsTable(
                  title: 'Punkte gesamt',
                  tree: categoryStatisticsTree(
                    match.events,
                    statisticsMatch.players,
                    kind: 'point',
                  ),
                  players: statisticsMatch.players,
                  kind: 'point',
                  totalsOnly: true,
                );
                final errorTable = _CategoryTreeStatsTable(
                  title: 'Fehler gesamt',
                  tree: categoryStatisticsTree(
                    match.events,
                    statisticsMatch.players,
                    kind: 'error',
                  ),
                  players: statisticsMatch.players,
                  kind: 'error',
                  totalsOnly: true,
                );
                final opponentErrorTable = _CategoryTreeStatsTable(
                  title: 'Gegnerfehler gesamt',
                  tree: categoryStatisticsTree(
                    opponentErrorEvents,
                    statisticsMatch.players,
                    kind: 'point',
                  ),
                  players: statisticsMatch.players,
                  kind: 'point',
                  totalsOnly: true,
                );
                if (constraints.maxWidth < 680) {
                  return Column(
                    children: [
                      pointTable,
                      const SizedBox(height: 8),
                      errorTable,
                      const SizedBox(height: 8),
                      opponentErrorTable,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: pointTable),
                    const SizedBox(width: 12),
                    Expanded(child: errorTable),
                    const SizedBox(width: 12),
                    Expanded(child: opponentErrorTable),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            _TrendChartCard(
              title: 'Zeitverlauf gesamt',
              samples: _trendSamples(match, sourceMatches: sourceMatches),
              timeoutMarkers: _timeoutMarkers(match),
              matchRanges: matchRanges,
              showTimeLabels: sourceMatches == null,
              height: 220,
            ),
            if (sourceMatches != null && sourceMatches.length > 1) ...[
              const SizedBox(height: 12),
              _TrendChartCard(
                title: 'Spielvergleich · je Partie ab 0',
                samples: matchComparisonTrendSamples(sourceMatches),
                timeoutMarkers: const <DateTime>[],
                matchRanges: matchRanges,
                comparisonMode: true,
                matchLabels: comparisonMatches
                    .map((source) => source.opponentTeam.isEmpty
                        ? _formatDateTime(source.matchDateTime)
                        : source.opponentTeam)
                    .toList(),
                height: 220,
              ),
            ],
            const SizedBox(height: 12),
            if (statisticsMatch.players.isNotEmpty) ...[
              const Text(
                'Spielerübersicht',
                key: ValueKey('combined-player-summary'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              _PlayerGameCategoryTables(
                matches: <MatchGame>[statisticsMatch],
                sourceMatches: sourceMatches,
              ),
            ],
            if (sourceMatches != null && sourceMatches.length > 1) ...[
              const SizedBox(height: 20),
              const Text(
                'Einzelspiele',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              for (final sourceMatch in sourceMatches)
                Card(
                  key: ValueKey('individual-match-stats-${sourceMatch.id}'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          sourceMatch.opponentTeam.isEmpty
                              ? 'Einzelspiel'
                              : 'Einzelspiel · ${sourceMatch.opponentTeam}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        _buildIndividualMatchPlayerStats(sourceMatch),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildIndividualMatchPlayerStats(MatchGame match) {
    final playerMatch = _matchWithAggregateScorerRows(match);
    if (playerMatch.players.isEmpty) {
      return const Text('Keine Spielerdaten erfasst.');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Spielerzusammenfassung',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        _PlayerGameCategoryTables(matches: [playerMatch]),
      ],
    );
  }

  Future<void> _exportStatisticsPdf(
    MatchGame match, {
    required String title,
    List<MatchGame>? sourceMatches,
  }) async {
    try {
      await AppBackupService.exportMatchStatsPdf(
        context,
        match,
        title: title,
        sourceMatches: sourceMatches,
        landscape: true,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PDF konnte nicht erstellt werden: $error')),
      );
    }
  }

  List<MatchTrendSample> _trendSamples(
    MatchGame match, {
    int? playerId,
    List<MatchGame>? sourceMatches,
  }) {
    if (playerId != null) {
      return matchPlayerTrendSamples(
        match,
        sourceMatches ?? <MatchGame>[match],
        playerId,
      );
    }
    final events = match.events
        .where(
            (event) => playerId == null || event.scorerIds.contains(playerId))
        .toList()
      ..sort((a, b) {
        final timeComparison = a.occurredAt.compareTo(b.occurredAt);
        if (timeComparison != 0) return timeComparison;
        return a.id.compareTo(b.id);
      });

    if (events.isEmpty) {
      return const <MatchTrendSample>[];
    }

    final matchEndTimes = sourceMatches == null
        ? <DateTime>{events.last.occurredAt}
        : <DateTime>{
            for (final sourceMatch in sourceMatches)
              if (sourceMatch.events.isNotEmpty)
                (List<MatchEvent>.from(sourceMatch.events)
                      ..sort((first, second) {
                        final timeOrder =
                            first.occurredAt.compareTo(second.occurredAt);
                        return timeOrder != 0
                            ? timeOrder
                            : first.id.compareTo(second.id);
                      }))
                    .last
                    .occurredAt,
          };

    final samples = <MatchTrendSample>[
      MatchTrendSample(
        time: events.first.occurredAt,
        points: 0,
        errors: 0,
        opponentErrors: 0,
        beginsMatch: true,
        setNumber: 1,
      ),
    ];
    var points = 0;
    var errors = 0;
    var opponentErrors = 0;
    var ourSetScore = 0;
    var opponentSetScore = 0;
    var setNumber = 1;
    for (final event in events) {
      if (event.kind == 'point') {
        points++;
        if (event.isOpponentError) opponentErrors++;
      } else if (event.kind == 'error') {
        errors++;
      }
      final score = matchScoreAfterEvent(event, ourSetScore, opponentSetScore);
      ourSetScore = score.us;
      opponentSetScore = score.opponent;
      final setFinished = event.kind == _manualSetEndKind ||
          matchSetScoreIsFinished(ourSetScore, opponentSetScore);
      final matchFinished = matchEndTimes.contains(event.occurredAt);
      samples.add(
        MatchTrendSample(
          time: event.occurredAt,
          points: points,
          errors: errors,
          opponentErrors: opponentErrors,
          setNumber: setNumber,
          endsSet: setFinished,
          endsMatch: matchFinished,
        ),
      );
      if (setFinished) {
        setNumber++;
        ourSetScore = 0;
        opponentSetScore = 0;
      }
      if (matchFinished) {
        setNumber = 1;
        ourSetScore = 0;
        opponentSetScore = 0;
      }
    }
    return samples;
  }

  String _formatDate(DateTime value) {
    return '${value.day.toString().padLeft(2, '0')}.${value.month.toString().padLeft(2, '0')}.${value.year}';
  }

  String _formatTime(DateTime value) {
    return '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
  }

  String _matchSubtitle(MatchGame match) => <String>[
        if (_teams
                .where((team) => team.id == match.teamId)
                .firstOrNull
                ?.name
                .trim()
                .isNotEmpty ==
            true)
          _teams.firstWhere((team) => team.id == match.teamId).name,
        match.matchType,
        _formatTime(match.matchDateTime),
        if (match.matchTag.isNotEmpty) match.matchTag,
        match.location.isEmpty ? 'Ort offen' : match.location,
      ].join(' • ');

  String _formatDateTime(DateTime value) {
    return '${_formatDate(value)} ${_formatTime(value)}';
  }

  String get _clockText {
    final hh = _now.hour.toString().padLeft(2, '0');
    final mm = _now.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  Duration _stopwatchDurationFor(MatchGame match) {
    if (match.stopwatchRunning && match.stopwatchStartedAt != null) {
      return match.stopwatchElapsed +
          _now.difference(match.stopwatchStartedAt!);
    }
    return match.stopwatchElapsed;
  }

  String _stopwatchTextFor(MatchGame match) {
    final total = _stopwatchDurationFor(match);
    final mm = total.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = total.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  Future<void> _toggleStopwatch(MatchGame match) async {
    if (match.stopwatchRunning) {
      _replaceMatch(
        match.copyWith(
          stopwatchElapsed: _stopwatchDurationFor(match),
          stopwatchRunning: false,
          clearStopwatchStartedAt: true,
        ),
      );
    } else {
      if (matchNeedsStartingServeChoice(match)) {
        if (!await _askForStartingServe(match) || !mounted) return;
        match = _selectedMatch ?? match;
      }
      _replaceMatch(
        match.copyWith(
          stopwatchRunning: true,
          stopwatchStartedAt: DateTime.now(),
        ),
      );
    }
  }

  Future<void> _resetStopwatch(MatchGame match) async {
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

    _replaceMatch(
      match.copyWith(
        stopwatchElapsed: Duration.zero,
        stopwatchRunning: false,
        clearStopwatchStartedAt: true,
      ),
    );
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _scoringSelectionTimer?.cancel();
    _scoringProgressTimer?.cancel();
    _playerNameController.dispose();
    _playerNumberController.dispose();
    _coachNameController.dispose();
    _locationController.dispose();
    _opponentController.dispose();
    _matchTagController.dispose();
    _matchFilterController.dispose();
    _matchReportController.dispose();
    for (final controller in _teamNumberControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }
}

class MatchRotationView extends StatefulWidget {
  const MatchRotationView({
    super.key,
    required this.rotation,
    required this.teamName,
    this.serveNumber,
    this.teamColor = const Color(0xFF1976D2),
    this.showOnLeft = true,
    this.onSideChanged,
    this.onSubstitute,
    this.onEdit,
    this.onManualRotate,
    this.onPositionSwap,
    this.onServingSideChanged,
  });

  final ScoreboardRotationState rotation;
  final String teamName;
  final int? serveNumber;
  final Color teamColor;
  final bool showOnLeft;
  final ValueChanged<bool>? onSideChanged;
  final ValueChanged<int>? onSubstitute;
  final VoidCallback? onEdit;
  final VoidCallback? onManualRotate;
  final void Function(int firstPosition, int secondPosition)? onPositionSwap;
  final VoidCallback? onServingSideChanged;

  @override
  State<MatchRotationView> createState() => _MatchRotationViewState();
}

class _MatchRotationViewState extends State<MatchRotationView> {
  late bool _showOnLeft = widget.showOnLeft;

  @override
  void didUpdateWidget(covariant MatchRotationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showOnLeft != widget.showOnLeft) {
      _showOnLeft = widget.showOnLeft;
    }
  }

  @override
  Widget build(BuildContext context) {
    final rotation = widget.rotation;
    final team = rotation.left;
    final count = rotationPlayerCount(rotation.league);
    final isComplete = team.positions.length >= count &&
        team.positions.take(count).every((id) =>
            id != null && team.players.any((player) => player.id == id));
    final sideName = widget.teamName.isEmpty ? 'Eigenes Team' : widget.teamName;

    return Card(
      key: const ValueKey('match-rotation-panel'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Sollaufstellung · $sideName',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                if (widget.onEdit != null)
                  IconButton(
                    key: const ValueKey('match-rotation-edit-button'),
                    tooltip: 'Aufstellung bearbeiten',
                    onPressed: widget.onEdit,
                    icon: const Icon(Icons.edit_outlined),
                  ),
                if (widget.onManualRotate != null)
                  IconButton(
                    key: const ValueKey('match-manual-rotate-button'),
                    tooltip: 'Eigenes Team manuell rotieren',
                    onPressed: widget.onManualRotate,
                    icon: const Icon(Icons.rotate_90_degrees_ccw),
                  ),
                if (widget.onServingSideChanged != null)
                  IconButton(
                    key: const ValueKey('match-serving-side-button'),
                    tooltip: 'Aufschlagteam korrigieren',
                    onPressed: widget.onServingSideChanged,
                    icon: const Icon(Icons.swap_horiz),
                  ),
              ],
            ),
            SegmentedButton<bool>(
              key: const ValueKey('match-rotation-side-selector'),
              segments: const [
                ButtonSegment<bool>(
                  value: true,
                  icon: Icon(Icons.keyboard_double_arrow_left),
                  label: Text('Links'),
                ),
                ButtonSegment<bool>(
                  value: false,
                  icon: Icon(Icons.keyboard_double_arrow_right),
                  label: Text('Rechts'),
                ),
              ],
              selected: {_showOnLeft},
              onSelectionChanged: (selection) {
                final showOnLeft = selection.single;
                setState(() => _showOnLeft = showOnLeft);
                widget.onSideChanged?.call(showOnLeft);
              },
            ),
            const SizedBox(height: 8),
            Text(
              'Aufschlag: ${rotation.servingSide == -1 ? 'noch nicht ausgewählt' : rotation.servingSide == 0 ? 'eigenes Team' : 'Gegner'}',
              key: const ValueKey('match-rotation-serving-side'),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final courtSize = math.min(420.0, constraints.maxWidth);
                return Center(
                  child: SizedBox(
                    key: const ValueKey('match-rotation-court'),
                    width: courtSize,
                    height: courtSize,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFD89B5B),
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: CustomPaint(
                        painter: _MatchRotationCourtPainter(
                          netOnLeft: !_showOnLeft,
                        ),
                        child: Stack(
                          children: [
                            for (final slot
                                in rotationCourtPositions(rotation.league))
                              Builder(builder: (context) {
                                final coordinates = rotationCourtScreenPosition(
                                  slot,
                                  showOnLeft: _showOnLeft,
                                  courtWidth: courtSize,
                                );
                                final baseMarker = InkWell(
                                  key: ValueKey(
                                    'edit-rotation-position-${slot.position}',
                                  ),
                                  borderRadius: BorderRadius.circular(36),
                                  onTap: widget.onSubstitute == null
                                      ? null
                                      : () => widget.onSubstitute!(
                                            slot.position,
                                          ),
                                  child: _playerMarker(
                                    team: team,
                                    position: slot.position,
                                    serving: slot.position == 0 &&
                                        rotation.servingSide == 0,
                                  ),
                                );
                                final Widget marker = widget.onPositionSwap ==
                                        null
                                    ? baseMarker
                                    : DragTarget<int>(
                                        key: ValueKey(
                                          'drop-rotation-position-${slot.position}',
                                        ),
                                        onWillAcceptWithDetails: (details) =>
                                            details.data != slot.position,
                                        onAcceptWithDetails: (details) =>
                                            widget.onPositionSwap!(
                                          details.data,
                                          slot.position,
                                        ),
                                        builder:
                                            (context, candidates, rejected) =>
                                                Draggable<int>(
                                          key: ValueKey(
                                            'drag-rotation-position-${slot.position}',
                                          ),
                                          data: slot.position,
                                          feedback: Material(
                                            color: Colors.transparent,
                                            child: _playerMarker(
                                              team: team,
                                              position: slot.position,
                                              serving: slot.position == 0 &&
                                                  rotation.servingSide == 0,
                                            ),
                                          ),
                                          childWhenDragging: Opacity(
                                            opacity: 0.35,
                                            child: baseMarker,
                                          ),
                                          child: baseMarker,
                                        ),
                                      );
                                return Align(
                                  alignment: Alignment(
                                    coordinates.x * 2 - 1,
                                    coordinates.y * 2 - 1,
                                  ),
                                  child: SizedBox(
                                    width: math.min(88, courtSize * 0.25),
                                    child: marker,
                                  ),
                                );
                              }),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (!isComplete)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Aufstellung unvollständig: Rotation noch nicht aktiv.',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _playerMarker({
    required RotationTeamState team,
    required int position,
    required bool serving,
  }) {
    final playerId =
        position < team.positions.length ? team.positions[position] : null;
    final player =
        team.players.where((entry) => entry.id == playerId).firstOrNull;
    final markerTextColor =
        ThemeData.estimateBrightnessForColor(widget.teamColor) ==
                Brightness.dark
            ? Colors.white
            : Colors.black87;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              key: ValueKey('match-rotation-player-$position'),
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: player == null ? Colors.white24 : widget.teamColor,
                shape: BoxShape.circle,
                border: Border.all(
                  color: serving ? Colors.white : markerTextColor,
                  width: serving ? 3 : 2,
                ),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 3),
                ],
              ),
              child: player == null
                  ? const Icon(Icons.person_outline, color: Colors.white)
                  : Text(
                      '${player.number ?? position + 1}',
                      style: TextStyle(
                        color: markerTextColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
            Positioned(
              top: -3,
              left: -4,
              child: Container(
                key: ValueKey('match-rotation-position-badge-$position'),
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: widget.teamColor,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${position + 1}',
                  key: ValueKey('match-rotation-position-number-$position'),
                  style: TextStyle(
                    color: markerTextColor,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            if (serving)
              Positioned(
                top: -5,
                right: -14,
                child: Tooltip(
                  message: widget.serveNumber == null
                      ? 'Aufschlag'
                      : '${widget.serveNumber}. Aufschlag',
                  child: Row(
                    key: const ValueKey('match-rotation-server-indicator'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.sports_volleyball,
                        color: Colors.white,
                        size: 18,
                        shadows: [Shadow(color: Colors.black87, blurRadius: 3)],
                      ),
                      if (widget.serveNumber != null)
                        Text(
                          '${widget.serveNumber}',
                          key: const ValueKey('match-rotation-serve-number'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            shadows: [
                              Shadow(color: Colors.black87, blurRadius: 3)
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          player?.name ?? 'Offen',
          key: ValueKey('match-rotation-position-$position'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            shadows: [Shadow(color: Colors.black54, blurRadius: 2)],
          ),
        ),
      ],
    );
  }
}

class _MatchRotationCourtPainter extends CustomPainter {
  const _MatchRotationCourtPainter({required this.netOnLeft});

  final bool netOnLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRect(
      Rect.fromLTWH(1, 1, size.width - 2, size.height - 2),
      paint,
    );
    final netX = netOnLeft ? 0.0 : size.width;
    final attackLineX = netOnLeft ? size.width / 3 : size.width * 2 / 3;
    canvas.drawLine(
      Offset(attackLineX, 0),
      Offset(attackLineX, size.height),
      paint,
    );
    final netPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 4;
    canvas.drawLine(Offset(netX, 0), Offset(netX, size.height), netPaint);
  }

  @override
  bool shouldRepaint(covariant _MatchRotationCourtPainter oldDelegate) =>
      oldDelegate.netOnLeft != netOnLeft;
}

class _DetailTile extends StatelessWidget {
  const _DetailTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.color,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(title, style: TextStyle(color: color)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

typedef _SetScore = MatchSetResult;

class _SelectedMatchesSummary extends StatelessWidget {
  const _SelectedMatchesSummary({
    required this.matches,
    required this.teams,
  });

  final List<MatchGame> matches;
  final List<Team> teams;

  String _formatDateTime(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}.${value.month.toString().padLeft(2, '0')}.${value.year} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const ValueKey('selected-match-summary'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ausgewählte Partien (${matches.length})',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            for (var index = 0; index < matches.length; index++)
              Builder(builder: (context) {
                final match = matches[index];
                final team = teams
                    .where((entry) => entry.id == match.teamId)
                    .firstOrNull;
                final teamName = team?.name ??
                    (match.rotationSetup?.left.name.isNotEmpty == true
                        ? match.rotationSetup!.left.name
                        : '');
                final setScores = computeMatchSetResults(match)
                    .where((set) => set.us > 0 || set.opponent > 0)
                    .map((set) => '${set.us}:${set.opponent}')
                    .join('  ');
                final matchInfo = <String>[
                  '${match.matchType} · ${_formatDateTime(match.matchDateTime)}',
                  'Spielort: ${match.location.isEmpty ? 'Ort offen' : match.location}',
                  if (match.matchTag.isNotEmpty) 'Stichwort: ${match.matchTag}',
                  if (teamName.isNotEmpty) 'Eigenes Team: $teamName',
                  if (match.coaches.isNotEmpty)
                    'Trainer: ${match.coaches.map((coach) => coach.name).join(', ')}',
                  if (match.players.isNotEmpty)
                    'Spieler: ${match.players.map((player) => '${player.name} · ${player.number}').join(', ')}',
                  if (setScores.isNotEmpty) 'Sätze: $setScores',
                ];
                return ListTile(
                  key: ValueKey('selected-match-summary-${match.id}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 14,
                    child: Text('${index + 1}'),
                  ),
                  title: Text(
                    match.opponentTeam.isEmpty
                        ? 'Spiel ohne Gegner'
                        : 'vs. ${match.opponentTeam}',
                  ),
                  subtitle: Text(
                    matchInfo.join('\n'),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

double trendChartMaxTimeScale(int sampleCount) =>
    (sampleCount / 4).clamp(16.0, 64.0).toDouble();

const Color _onCourtBandColor = Color(0xFF43A047);
const Color _benchBandColor = Color(0xFFF9A825);
const Color _notPlayedBandColor = Color(0xFFE53935);

Color? _playerStatusBandColor(MatchTrendSample sample) {
  if (sample.playerInMatchRoster == null) return null;
  if (sample.playerOnCourt == true) return _onCourtBandColor;
  return sample.playerInMatchRoster! ? _benchBandColor : _notPlayedBandColor;
}

class _TrendChartCard extends StatefulWidget {
  const _TrendChartCard({
    required this.title,
    required this.samples,
    required this.timeoutMarkers,
    this.matchRanges = const <MatchTimeRange>[],
    this.comparisonMode = false,
    this.matchLabels = const <String>[],
    this.showOpponentErrors = true,
    this.showTimeLabels = true,
    required this.height,
  });

  final String title;
  final List<MatchTrendSample> samples;
  final List<DateTime> timeoutMarkers;
  final List<MatchTimeRange> matchRanges;
  final bool comparisonMode;
  final List<String> matchLabels;
  final bool showOpponentErrors;
  final bool showTimeLabels;
  final double height;

  @override
  State<_TrendChartCard> createState() => _TrendChartCardState();
}

class _TrendChartCardState extends State<_TrendChartCard> {
  double _scale = 1;

  double get _maxScale => trendChartMaxTimeScale(widget.samples.length);

  void _setScale(double scale) {
    final nextScale = scale.clamp(1.0, _maxScale).toDouble();
    setState(() => _scale = nextScale);
  }

  @override
  Widget build(BuildContext context) {
    final hasPlayerStatus =
        widget.samples.any((sample) => sample.playerInMatchRoster != null);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Zeitachse verkürzen',
                  onPressed: _scale <= 1 ? null : () => _setScale(_scale / 1.5),
                  icon: const Icon(Icons.zoom_out),
                ),
                IconButton(
                  tooltip: 'Zeitachse nach rechts erweitern',
                  onPressed: _scale >= _maxScale
                      ? null
                      : () => _setScale(_scale * 1.5),
                  icon: const Icon(Icons.zoom_in),
                ),
                IconButton(
                  tooltip: 'Zeitachse zurücksetzen',
                  onPressed: _scale == 1 ? null : () => _setScale(1),
                  icon: const Icon(Icons.zoom_out_map),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                const _TrendLegendDot(
                  color: Colors.greenAccent,
                  label: 'Punkte',
                ),
                const _TrendLegendDot(
                  color: Color(0xFFe57373),
                  label: 'Fehler',
                ),
                if (widget.showOpponentErrors)
                  const _TrendLegendDot(
                    color: Color(0xFF64B5F6),
                    label: 'Gegnerfehler',
                  ),
                if (!widget.comparisonMode)
                  _TrendLegendLine(
                    color: Color(0xFFFFB74D),
                    label: 'Auszeit',
                  ),
                const _TrendLegendLine(
                  color: Color(0xFF9E9E9E),
                  label: 'Satzende',
                ),
                const _TrendLegendDoubleLine(
                  color: Color(0xFF64B5F6),
                  label: 'Spielende',
                ),
                if (hasPlayerStatus) ...[
                  const _TrendLegendBand(
                    color: _onCourtBandColor,
                    label: 'Auf dem Feld',
                  ),
                  const _TrendLegendBand(
                    color: _benchBandColor,
                    label: 'Bank · gespielt',
                  ),
                  const _TrendLegendBand(
                    color: _notPlayedBandColor,
                    label: 'Nicht eingesetzt',
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: widget.height,
              width: double.infinity,
              child: widget.samples.isEmpty
                  ? const Center(child: Text('Noch keine Diagrammdaten.'))
                  : LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        key: ValueKey('trend-chart-scroll-${widget.title}'),
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          key: ValueKey('trend-chart-content-${widget.title}'),
                          width: constraints.maxWidth * _scale,
                          height: widget.height,
                          child: CustomPaint(
                            painter: _TrendChartPainter(
                              samples: widget.samples,
                              timeoutMarkers: widget.timeoutMarkers,
                              matchRanges: widget.matchRanges,
                              comparisonMode: widget.comparisonMode,
                              matchLabels: widget.matchLabels,
                              showOpponentErrors: widget.showOpponentErrors,
                              showTimeLabels: widget.showTimeLabels,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class MatchStatsTrendChart extends StatelessWidget {
  const MatchStatsTrendChart({
    super.key,
    required this.title,
    required this.samples,
    required this.timeoutMarkers,
    this.matchRanges = const <MatchTimeRange>[],
    this.comparisonMode = false,
    this.matchLabels = const <String>[],
    this.showOpponentErrors = true,
    this.showTimeLabels = true,
    required this.height,
  });

  final String title;
  final List<MatchTrendSample> samples;
  final List<DateTime> timeoutMarkers;
  final List<MatchTimeRange> matchRanges;
  final bool comparisonMode;
  final List<String> matchLabels;
  final bool showOpponentErrors;
  final bool showTimeLabels;
  final double height;

  @override
  Widget build(BuildContext context) => _TrendChartCard(
        title: title,
        samples: samples,
        timeoutMarkers: timeoutMarkers,
        matchRanges: matchRanges,
        comparisonMode: comparisonMode,
        matchLabels: matchLabels,
        showOpponentErrors: showOpponentErrors,
        showTimeLabels: showTimeLabels,
        height: height,
      );
}

class _TrendLegendDot extends StatelessWidget {
  const _TrendLegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(label)),
      ],
    );
  }
}

class _TrendLegendLine extends StatelessWidget {
  const _TrendLegendLine({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 2, height: 12, color: color),
        const SizedBox(width: 6),
        Flexible(child: Text(label)),
      ],
    );
  }
}

class _TrendLegendBand extends StatelessWidget {
  const _TrendLegendBand({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.22),
              border: Border.all(color: color),
            ),
          ),
          const SizedBox(width: 6),
          Text(label),
        ],
      );
}

class _TrendLegendDoubleLine extends StatelessWidget {
  const _TrendLegendDoubleLine({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 2, height: 12, color: color),
          const SizedBox(width: 2),
          Container(width: 2, height: 12, color: color),
          const SizedBox(width: 6),
          Text(label),
        ],
      );
}

class _TrendChartPainter extends CustomPainter {
  _TrendChartPainter({
    required this.samples,
    required this.timeoutMarkers,
    required this.matchRanges,
    required this.comparisonMode,
    required this.matchLabels,
    required this.showOpponentErrors,
    required this.showTimeLabels,
  });

  final List<MatchTrendSample> samples;
  final List<DateTime> timeoutMarkers;
  final List<MatchTimeRange> matchRanges;
  final bool comparisonMode;
  final bool showOpponentErrors;
  final bool showTimeLabels;

  final List<String> matchLabels;

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.isEmpty) return;

    const leftPadding = 36.0;
    const topPadding = 12.0;
    const rightPadding = 12.0;
    const bottomPadding = 38.0;

    final chartRect = Rect.fromLTWH(
      leftPadding,
      topPadding,
      math.max(0, size.width - leftPadding - rightPadding),
      math.max(0, size.height - topPadding - bottomPadding),
    );

    final firstTime = samples.first.time;
    final lastTime = samples.last.time;
    double timePosition(DateTime time) => matchRanges.length > 1
        ? compressedMatchTimelinePosition(time, matchRanges)
        : time.millisecondsSinceEpoch.toDouble();
    final firstPosition = timePosition(firstTime);
    final lastPosition = timePosition(lastTime);
    final span = math.max(1.0, lastPosition - firstPosition);

    double xFor(DateTime time) {
      final relative = (timePosition(time) - firstPosition) / span;
      return chartRect.left + chartRect.width * relative;
    }

    double xForSample(MatchTrendSample sample) {
      if (!comparisonMode || matchRanges.length < 2) {
        return xFor(sample.time);
      }
      final range = matchRanges[sample.matchIndex];
      final duration = math.max(1, range.durationMilliseconds);
      final elapsed = sample.time.isBefore(range.start)
          ? 0
          : sample.time.isAfter(range.end)
              ? duration
              : sample.time.difference(range.start).inMilliseconds;
      final position =
          (sample.matchIndex + elapsed / duration) / matchRanges.length;
      return chartRect.left + chartRect.width * position;
    }

    for (var index = 0; index < samples.length - 1; index++) {
      final sample = samples[index];
      final statusColor = _playerStatusBandColor(sample);
      if (statusColor == null) continue;
      final left = xForSample(sample);
      final right = xForSample(samples[index + 1]);
      if (right <= left) continue;
      canvas.drawRect(
        Rect.fromLTRB(
          left.clamp(chartRect.left, chartRect.right),
          chartRect.top,
          right.clamp(chartRect.left, chartRect.right),
          chartRect.bottom,
        ),
        Paint()..color = statusColor.withValues(alpha: 0.2),
      );
    }

    final axisPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1.5;

    canvas.drawLine(chartRect.bottomLeft, chartRect.topLeft, axisPaint);
    canvas.drawLine(chartRect.bottomLeft, chartRect.bottomRight, axisPaint);

    final maxValue = samples.fold<int>(0, (max, sample) {
      final primary = math.max(sample.points, sample.errors);
      final value = showOpponentErrors
          ? math.max(primary, sample.opponentErrors)
          : primary;
      return math.max(max, value);
    });
    final maxY = math.max(1, maxValue);

    double yFor(int value) {
      final relative = value / maxY;
      return chartRect.bottom - chartRect.height * relative;
    }

    String formatTime(DateTime value) {
      return '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
    }

    final markOnlyIncreases =
        samples.any((sample) => sample.playerInMatchRoster != null);

    void paintSeries(List<Offset> points, Color color) {
      if (points.length < 2) return;
      final linePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(path, linePaint);

      final pointPaint = Paint()..color = color;
      for (var index = 0; index < points.length; index++) {
        if (markOnlyIncreases &&
            (index == 0 || points[index].dy >= points[index - 1].dy)) {
          continue;
        }
        canvas.drawCircle(points[index], 3.5, pointPaint);
      }
    }

    void paintTimeoutMarkers(List<DateTime> markers) {
      if (markers.isEmpty) return;
      final markerPaint = Paint()
        ..color = const Color(0xFFFFB74D).withValues(alpha: 0.95)
        ..strokeWidth = 2;
      for (final time in markers) {
        final x = xFor(time);
        canvas.drawLine(
          Offset(x, chartRect.top),
          Offset(x, chartRect.bottom),
          markerPaint,
        );
      }
    }

    final pointSeries = samples
        .map((sample) => Offset(xForSample(sample), yFor(sample.points)))
        .toList();
    final errorSeries = samples
        .map((sample) => Offset(xForSample(sample), yFor(sample.errors)))
        .toList();
    final opponentErrorSeries = samples
        .map(
            (sample) => Offset(xForSample(sample), yFor(sample.opponentErrors)))
        .toList();

    paintTimeoutMarkers(timeoutMarkers);
    if (comparisonMode) {
      final matchIndexes =
          samples.map((sample) => sample.matchIndex).toSet().toList()..sort();
      for (final matchIndex in matchIndexes) {
        final matchSamples =
            samples.where((sample) => sample.matchIndex == matchIndex).toList();
        paintSeries(
          matchSamples
              .map((sample) => Offset(xForSample(sample), yFor(sample.points)))
              .toList(),
          Colors.greenAccent,
        );
        paintSeries(
          matchSamples
              .map((sample) => Offset(xForSample(sample), yFor(sample.errors)))
              .toList(),
          const Color(0xFFe57373),
        );
        if (showOpponentErrors)
          paintSeries(
            matchSamples
                .map((sample) =>
                    Offset(xForSample(sample), yFor(sample.opponentErrors)))
                .toList(),
            const Color(0xFF64B5F6),
          );
      }
    } else {
      paintSeries(pointSeries, Colors.greenAccent);
      paintSeries(errorSeries, const Color(0xFFe57373));
      if (showOpponentErrors)
        paintSeries(opponentErrorSeries, const Color(0xFF64B5F6));
    }

    final setEndPaint = Paint()
      ..color = const Color(0xFF9E9E9E)
      ..strokeWidth = 3;
    final matchEndPaint = Paint()
      ..color = const Color(0xFF64B5F6)
      ..strokeWidth = 3;
    for (final sample in samples) {
      if (sample.endsMatch) {
        final x = xForSample(sample);
        canvas.drawLine(
          Offset(x - 3, chartRect.top),
          Offset(x - 3, chartRect.bottom),
          matchEndPaint,
        );
        canvas.drawLine(
          Offset(x + 3, chartRect.top),
          Offset(x + 3, chartRect.bottom),
          matchEndPaint,
        );
      } else if (sample.endsSet) {
        final x = xForSample(sample);
        canvas.drawLine(
          Offset(x, chartRect.top),
          Offset(x, chartRect.bottom),
          setEndPaint,
        );
      }
    }

    const labelStyle = TextStyle(
      color: Colors.white70,
      fontSize: 10,
      fontWeight: FontWeight.w600,
    );
    final topLabel = TextPainter(
      text: TextSpan(text: '$maxY', style: labelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    topLabel.paint(canvas, Offset(4, chartRect.top - 2));

    final bottomLabel = TextPainter(
      text: const TextSpan(text: '0', style: labelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    bottomLabel.paint(canvas, Offset(8, chartRect.bottom - 14));

    const axisLabelStyle = TextStyle(
      color: Colors.white70,
      fontSize: 10,
      fontWeight: FontWeight.w600,
    );
    if (comparisonMode && matchLabels.isNotEmpty) {
      final segmentWidth = chartRect.width / matchLabels.length;
      for (var index = 0; index < matchLabels.length; index++) {
        final label = TextPainter(
          text: TextSpan(text: matchLabels[index], style: axisLabelStyle),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '...',
        )..layout(maxWidth: math.max(0, segmentWidth - 8));
        label.paint(
          canvas,
          Offset(
            chartRect.left + segmentWidth * (index + 0.5) - label.width / 2,
            chartRect.bottom + 4,
          ),
        );
      }
      return;
    }
    if (!showTimeLabels) return;
    final startLabel = TextPainter(
      text: TextSpan(text: formatTime(firstTime), style: axisLabelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    startLabel.paint(canvas, Offset(chartRect.left, chartRect.bottom + 4));

    final middlePosition = firstPosition + span / 2;
    final middleTime = samples.reduce((closest, sample) {
      final closestDistance =
          (timePosition(closest.time) - middlePosition).abs();
      final sampleDistance = (timePosition(sample.time) - middlePosition).abs();
      return sampleDistance < closestDistance ? sample : closest;
    }).time;
    final middleLabel = TextPainter(
      text: TextSpan(text: formatTime(middleTime), style: axisLabelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    middleLabel.paint(
      canvas,
      Offset(
        chartRect.left + chartRect.width / 2 - middleLabel.width / 2,
        chartRect.bottom + 4,
      ),
    );

    final endLabel = TextPainter(
      text: TextSpan(text: formatTime(lastTime), style: axisLabelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    endLabel.paint(
      canvas,
      Offset(chartRect.right - endLabel.width, chartRect.bottom + 4),
    );
  }

  @override
  bool shouldRepaint(covariant _TrendChartPainter oldDelegate) {
    return oldDelegate.samples != samples ||
        oldDelegate.comparisonMode != comparisonMode ||
        oldDelegate.matchLabels != matchLabels ||
        oldDelegate.timeoutMarkers != timeoutMarkers ||
        oldDelegate.matchRanges != matchRanges ||
        oldDelegate.showTimeLabels != showTimeLabels ||
        oldDelegate.showOpponentErrors != showOpponentErrors;
  }
}

class _HistoryEntry {
  const _HistoryEntry({
    required this.event,
    required this.setNumber,
    required this.ourScore,
    required this.opponentScore,
  });

  final MatchEvent event;
  final int setNumber;
  final int ourScore;
  final int opponentScore;
}

class _MatchHistoryPage extends StatefulWidget {
  const _MatchHistoryPage({
    required this.match,
    required this.onMatchChanged,
  });

  final MatchGame match;
  final ValueChanged<MatchGame> onMatchChanged;

  @override
  State<_MatchHistoryPage> createState() => _MatchHistoryPageState();
}

class _MatchHistoryPageState extends State<_MatchHistoryPage> {
  late MatchGame _match = widget.match;
  final TextEditingController _filterController = TextEditingController();
  String _filter = '';

  String _kindGroup(MatchEvent event) {
    switch (event.kind) {
      case 'point':
        return 'Punkte';
      case 'error':
        return 'Fehler';
      case 'substitution':
        return 'Spielerwechsel';
      case 'note':
        return 'Notizen';
      case _timeoutKind:
        return 'Auszeiten';
      case _manualSetEndKind:
        return 'Satzende';
      case _setStartKind:
        return 'Satzstart';
      case _setEndKind:
        return 'Satzende';
      case 'manual_rotation':
        return 'Rotation';
      case 'serving_side':
        return 'Aufschlag';
      case 'lineup':
        return 'Aufstellung';
      case 'match_end':
        return 'Spielende';
      case matchScoreCorrectionKind:
        return 'Punktestandkorrektur';
      default:
        return 'Sonstige';
    }
  }

  String _formatHistoryDateTime(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}.${value.month.toString().padLeft(2, '0')}.${value.year} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  List<_HistoryEntry> _filterEntries(List<_HistoryEntry> entries) {
    final query = _filter.trim().toLowerCase();
    if (query.isEmpty) return entries;
    return entries.where((entry) {
      final event = entry.event;
      final searchableText = <String>[
        _kindGroup(event),
        event.kind,
        event.category,
        event.playerName,
        if (event.replacedPlayerName != null) event.replacedPlayerName!,
        if (event.playerNumber > 0) '${event.playerNumber}',
        if (event.replacedPlayerNumber != null) '${event.replacedPlayerNumber}',
        'Satz ${entry.setNumber}',
        '${entry.ourScore}:${entry.opponentScore}',
      ].join(' ').toLowerCase();
      return searchableText.contains(query);
    }).toList();
  }

  List<_HistoryEntry> _historyEntries() {
    final sortedEvents = List<MatchEvent>.from(_match.events)
      ..sort((a, b) {
        final timeOrder = a.occurredAt.compareTo(b.occurredAt);
        return timeOrder != 0 ? timeOrder : a.id.compareTo(b.id);
      });
    final entries = <_HistoryEntry>[];
    var setNumber = 1;
    var ourScore = 0;
    var opponentScore = 0;
    var syntheticId = -1000;

    MatchEvent setMarker(String kind, DateTime occurredAt) => MatchEvent(
          id: syntheticId--,
          playerId: null,
          playerName: kind == _setStartKind ? 'Satzstart' : 'Satzende',
          playerNumber: 0,
          kind: kind,
          category: 'Satz $setNumber',
          occurredAt: occurredAt,
        );

    entries.add(
      _HistoryEntry(
        event: setMarker(_setStartKind, _match.matchDateTime),
        setNumber: setNumber,
        ourScore: 0,
        opponentScore: 0,
      ),
    );

    for (final event in sortedEvents) {
      if (event.kind == _manualSetEndKind) {
        entries.add(
          _HistoryEntry(
            event: event,
            setNumber: setNumber,
            ourScore: ourScore,
            opponentScore: opponentScore,
          ),
        );
        setNumber++;
        ourScore = 0;
        opponentScore = 0;
        entries.add(
          _HistoryEntry(
            event: setMarker(_setStartKind, event.occurredAt),
            setNumber: setNumber,
            ourScore: 0,
            opponentScore: 0,
          ),
        );
        continue;
      }
      final score = matchScoreAfterEvent(event, ourScore, opponentScore);
      ourScore = score.us;
      opponentScore = score.opponent;
      entries.add(
        _HistoryEntry(
          event: event,
          setNumber: setNumber,
          ourScore: ourScore,
          opponentScore: opponentScore,
        ),
      );

      final setFinished = matchSetScoreIsFinished(ourScore, opponentScore);
      if (setFinished) {
        entries.add(
          _HistoryEntry(
            event: setMarker(_setEndKind, event.occurredAt),
            setNumber: setNumber,
            ourScore: ourScore,
            opponentScore: opponentScore,
          ),
        );
        setNumber++;
        ourScore = 0;
        opponentScore = 0;
        entries.add(
          _HistoryEntry(
            event: setMarker(_setStartKind, event.occurredAt),
            setNumber: setNumber,
            ourScore: 0,
            opponentScore: 0,
          ),
        );
      }
    }
    return entries;
  }

  Future<void> _editEvent(MatchEvent event) async {
    final updatedEvent = await showDialog<MatchEvent>(
      context: context,
      builder: (context) => _EditMatchEventDialog(
        event: event,
        players: _match.players,
      ),
    );
    if (updatedEvent == null || !mounted) return;
    final updated = _match.copyWith(
      events: _match.events
          .map((entry) => entry.id == updatedEvent.id ? updatedEvent : entry)
          .toList(),
    );
    widget.onMatchChanged(updated);
    setState(() => _match = updated);
  }

  Future<void> _deleteEvent(MatchEvent event) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Verlaufseintrag löschen?'),
        content: Text(
          event.kind == matchScoreCorrectionKind
              ? 'Die Punktestandkorrektur wird gelöscht. Nachfolgende Spielstände und Satzgrenzen werden neu berechnet.'
              : '„${event.playerName} · ${event.category}“ wird aus Verlauf und Statistik entfernt.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final updated = _match.copyWith(
      events: _match.events.where((entry) => entry.id != event.id).toList(),
    );
    widget.onMatchChanged(updated);
    setState(() => _match = updated);
  }

  Future<void> _showLineupAtEvent(MatchEvent event) async {
    final rotation = rotationAtMatchEvent(_match, event);
    if (rotation == null) return;
    final matchAtEvent = _matchThroughEvent(_match, event);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final width = MediaQuery.sizeOf(dialogContext).width;
        final height = MediaQuery.sizeOf(dialogContext).height;
        return Dialog(
          child: SizedBox(
            width: math.min(540, width * 0.9),
            height: math.min(650, height * 0.85),
            child: Column(
              children: [
                ListTile(
                  title: const Text('Aufstellung zu diesem Zeitpunkt'),
                  subtitle: Text(
                    '${_formatHistoryDateTime(event.occurredAt)} · ${_kindGroup(event)}',
                  ),
                  trailing: IconButton(
                    tooltip: 'Schließen',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    child: MatchRotationView(
                      rotation: rotation,
                      serveNumber: matchAtEvent == null
                          ? null
                          : currentMatchServe(matchAtEvent).number,
                      teamName: rotation.left.name,
                      showOnLeft: _match.rotationIsOnLeft,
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

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _historyEntries();
    final visibleEntries = _filterEntries(entries);
    final finishedSets = entries
        .where((entry) =>
            entry.event.kind == _manualSetEndKind ||
            entry.event.kind == _setEndKind)
        .length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Verlauf'),
        actions: [
          IconButton(
            tooltip: 'Export',
            onPressed: () =>
                AppBackupService.exportMatchHistoryPdf(context, _match),
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: entries.isEmpty
            ? const Center(
                child: Text('Noch keine Verlaufseinträge vorhanden.'))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  Text(
                    '${visibleEntries.length} von ${entries.length} Aktionen',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$finishedSets abgeschlossene Sätze',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    key: const ValueKey('history-filter'),
                    controller: _filterController,
                    decoration: InputDecoration(
                      labelText: 'Verlauf filtern',
                      hintText: 'Spieler, Punktart, Spielerwechsel ...',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _filter.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Filter löschen',
                              onPressed: () {
                                _filterController.clear();
                                setState(() => _filter = '');
                              },
                              icon: const Icon(Icons.clear),
                            ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (value) => setState(() => _filter = value),
                  ),
                  const SizedBox(height: 16),
                  if (visibleEntries.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text('Keine passenden Verlaufseinträge.'),
                      ),
                    )
                  else
                    _MatchHistoryTimeline(
                      entries: visibleEntries,
                      onEdit: _editEvent,
                      onDelete: _deleteEvent,
                      onViewLineup: _match.rotationSetup == null
                          ? null
                          : _showLineupAtEvent,
                    ),
                ],
              ),
      ),
    );
  }
}

class _MatchHistoryTimeline extends StatelessWidget {
  const _MatchHistoryTimeline({
    required this.entries,
    required this.onEdit,
    required this.onDelete,
    required this.onViewLineup,
  });

  final List<_HistoryEntry> entries;
  final ValueChanged<MatchEvent> onEdit;
  final ValueChanged<MatchEvent> onDelete;
  final ValueChanged<MatchEvent>? onViewLineup;

  String _formatTimestamp(DateTime value) {
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '$day.$month. $hour:$minute';
  }

  String _kindLabel(MatchEvent entry) {
    if (entry.kind == 'match_end') return 'Spielende';
    if (entry.kind == _timeoutKind) return 'Auszeit';
    if (entry.kind == _manualSetEndKind || entry.kind == _setEndKind) {
      return 'Satzende';
    }
    if (entry.kind == _setStartKind) return 'Satzstart';
    if (entry.kind == 'substitution') return 'Spielerwechsel';
    if (entry.kind == 'note') return 'Notiz';
    if (entry.kind == 'manual_rotation') return 'Manuelle Rotation';
    if (entry.kind == 'serving_side') return 'Aufschlagteam';
    if (entry.kind == 'lineup') return 'Startaufstellung';
    if (entry.kind == matchScoreCorrectionKind) {
      return 'Punktestandkorrektur';
    }
    return entry.kind == 'point' ? 'Punkt' : 'Fehler';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lineColor = theme.colorScheme.outlineVariant;
    return Column(
      children: [
        for (var index = 0; index < entries.length; index++)
          _HistoryTimelineRow(
            entry: entries[index],
            previousSetNumber: index == 0 ? null : entries[index - 1].setNumber,
            lineColor: lineColor,
            formatTimestamp: _formatTimestamp,
            kindLabel: _kindLabel,
            onEdit: entries[index].event.kind == matchScoreCorrectionKind
                ? null
                : () => onEdit(entries[index].event),
            onDelete: entries[index].event.kind == _setStartKind ||
                    entries[index].event.kind == _setEndKind
                ? null
                : () => onDelete(entries[index].event),
            onViewLineup: onViewLineup == null
                ? null
                : () => onViewLineup!(entries[index].event),
          ),
      ],
    );
  }
}

class _EditMatchEventDialog extends StatefulWidget {
  const _EditMatchEventDialog({
    required this.event,
    required this.players,
  });

  final MatchEvent event;
  final List<MatchPlayer> players;

  @override
  State<_EditMatchEventDialog> createState() => _EditMatchEventDialogState();
}

class _EditMatchEventDialogState extends State<_EditMatchEventDialog> {
  late String _kind = widget.event.kind;
  late String _selectedScorer = _initialScorerKey(widget.event);
  late DateTime _occurredAt = widget.event.occurredAt;
  late final TextEditingController _categoryController =
      TextEditingController(text: widget.event.category);

  bool get _isScoringEvent =>
      widget.event.kind == 'point' || widget.event.kind == 'error';

  String get _formattedDate =>
      '${_occurredAt.day.toString().padLeft(2, '0')}.${_occurredAt.month.toString().padLeft(2, '0')}.${_occurredAt.year}';

  String get _formattedTime =>
      '${_occurredAt.hour.toString().padLeft(2, '0')}:${_occurredAt.minute.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _occurredAt = updateMatchEventDateTime(_occurredAt, date: selected);
    });
  }

  Future<void> _pickTime() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _occurredAt = updateMatchEventDateTime(_occurredAt, time: selected);
    });
  }

  String _initialScorerKey(MatchEvent event) {
    if (event.playerId == _unknownScorerId) return 'unknown';
    if (event.playerId == _teamScorerId) return 'team';
    if (event.playerId == null) {
      return event.playerName == 'Gegner' ? 'opponent' : 'unknown';
    }
    return widget.players.any((player) => player.id == event.playerId)
        ? 'player:${event.playerId}'
        : 'unknown';
  }

  void _save() {
    final category = _categoryController.text.trim();
    if (!_isScoringEvent) {
      Navigator.of(context).pop(widget.event.copyWith(
        category: category,
        occurredAt: _occurredAt,
      ));
      return;
    }
    final scorerKey = _selectedScorer;
    final MatchEvent updated;
    if (scorerKey == 'unknown') {
      updated = widget.event.copyWith(
        playerId: _unknownScorerId,
        playerIds: const [_unknownScorerId],
        playerName: 'Unbekannt',
        playerNumber: 0,
        kind: _kind,
        category: category,
        occurredAt: _occurredAt,
      );
    } else if (scorerKey == 'team') {
      updated = widget.event.copyWith(
        playerId: _teamScorerId,
        playerIds: const [_teamScorerId],
        playerName: 'Mannschaft',
        playerNumber: 0,
        kind: _kind,
        category: category,
        occurredAt: _occurredAt,
      );
    } else if (scorerKey == 'opponent') {
      updated = widget.event.copyWith(
        clearPlayerId: true,
        playerIds: const [],
        playerName: 'Gegner',
        playerNumber: 0,
        kind: _kind,
        category: category,
        occurredAt: _occurredAt,
      );
    } else {
      final playerId = int.tryParse(scorerKey.substring('player:'.length));
      final player = widget.players.cast<MatchPlayer?>().firstWhere(
            (entry) => entry?.id == playerId,
            orElse: () => null,
          );
      if (player == null) return;
      updated = widget.event.copyWith(
        playerId: player.id,
        playerIds: [player.id],
        playerName: player.name,
        playerNumber: player.number,
        kind: _kind,
        category: category,
        occurredAt: _occurredAt,
      );
    }
    Navigator.of(context).pop(updated);
  }

  @override
  void dispose() {
    _categoryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Statistik bearbeiten'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_isScoringEvent)
              DropdownButtonFormField<String>(
                initialValue: _kind,
                decoration: const InputDecoration(labelText: 'Wertung'),
                items: const [
                  DropdownMenuItem(value: 'point', child: Text('Punkt')),
                  DropdownMenuItem(value: 'error', child: Text('Fehler')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _kind = value);
                },
              ),
            TextField(
              key: const ValueKey('match-event-description-input'),
              controller: _categoryController,
              decoration: InputDecoration(
                labelText: _isScoringEvent ? 'Kategorie' : 'Beschreibung',
              ),
            ),
            if (_isScoringEvent)
              DropdownButtonFormField<String>(
                initialValue: _selectedScorer,
                decoration: const InputDecoration(labelText: 'Scorer'),
                items: [
                  for (final player in widget.players)
                    DropdownMenuItem(
                      value: 'player:${player.id}',
                      child: Text('${player.name} · ${player.number}'),
                    ),
                  const DropdownMenuItem(
                    value: 'unknown',
                    child: Text('Unbekannt'),
                  ),
                  const DropdownMenuItem(
                    value: 'team',
                    child: Text('Mannschaft'),
                  ),
                  const DropdownMenuItem(
                    value: 'opponent',
                    child: Text('Gegner'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _selectedScorer = value);
                },
              ),
            const SizedBox(height: 8),
            ListTile(
              key: const ValueKey('match-event-date-input'),
              leading: const Icon(Icons.calendar_today),
              title: const Text('Datum'),
              subtitle: Text(_formattedDate),
              onTap: _pickDate,
            ),
            ListTile(
              key: const ValueKey('match-event-time-input'),
              leading: const Icon(Icons.access_time),
              title: const Text('Uhrzeit'),
              subtitle: Text(_formattedTime),
              onTap: _pickTime,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(onPressed: _save, child: const Text('Speichern')),
      ],
    );
  }
}

String rotationHistoryDescription(MatchEvent event) {
  final rotation = event.rotationState;
  if (rotation == null) return event.category;

  String describeTeam(String side, RotationTeamState team) {
    final playerCount = rotationPlayerCount(rotation.league);
    final positions = List<String>.generate(playerCount, (index) {
      final playerId =
          index < team.positions.length ? team.positions[index] : null;
      final player =
          team.players.where((entry) => entry.id == playerId).firstOrNull;
      if (player == null) return 'Pos. ${index + 1}: offen';
      final number = player.number == null ? '' : ' · ${player.number}';
      return 'Pos. ${index + 1}: ${player.name}$number';
    });
    final name = team.name.isEmpty ? side : team.name;
    return '$name: ${positions.join(', ')}';
  }

  final servingSide = rotation.servingSide == 0
      ? (rotation.left.name.isEmpty ? 'Eigenes Team' : rotation.left.name)
      : (rotation.right.name.isEmpty ? 'Gegner' : rotation.right.name);
  final action = switch (event.kind) {
    'lineup' => 'Startaufstellung',
    'manual_rotation' => 'Manuelle Rotation',
    'serving_side' => 'Aufschlag korrigiert',
    _ => event.category,
  };
  return '$action · ${describeTeam('Eigenes Team', rotation.left)} · '
      '${describeTeam('Gegner', rotation.right)} · Aufschlag: $servingSide';
}

class _HistoryTimelineRow extends StatelessWidget {
  const _HistoryTimelineRow({
    required this.entry,
    required this.previousSetNumber,
    required this.lineColor,
    required this.formatTimestamp,
    required this.kindLabel,
    required this.onEdit,
    required this.onDelete,
    required this.onViewLineup,
  });

  final _HistoryEntry entry;
  final int? previousSetNumber;
  final Color lineColor;
  final String Function(DateTime) formatTimestamp;
  final String Function(MatchEvent) kindLabel;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onViewLineup;

  @override
  Widget build(BuildContext context) {
    final event = entry.event;
    final isPoint = event.kind == 'point';
    final isTimeout = event.kind == _timeoutKind;
    final isManualSetEnd = event.kind == _manualSetEndKind;
    final isMatchEnd = event.kind == 'match_end';
    final isScoreCorrection = event.kind == matchScoreCorrectionKind;
    final isSetMarker =
        event.kind == _setStartKind || event.kind == _setEndKind;
    final isSubstitution = event.kind == 'substitution';
    final isRotationHistory = event.kind == 'lineup' ||
        event.kind == 'manual_rotation' ||
        event.kind == 'serving_side';
    final eventColor = isTimeout
        ? AppPalette.orange
        : isManualSetEnd ||
                isMatchEnd ||
                isScoreCorrection ||
                isSetMarker ||
                isSubstitution ||
                isRotationHistory
            ? Theme.of(context).colorScheme.primary
            : isPoint
                ? AppPalette.green
                : AppPalette.red;
    final textTheme = Theme.of(context).textTheme;
    final scoreText = isMatchEnd
        ? 'Spiel beendet'
        : isSetMarker
            ? 'Satz ${entry.setNumber}'
            : isTimeout || isManualSetEnd
                ? 'Satz ${entry.setNumber}'
                : '${entry.ourScore} : ${entry.opponentScore}';

    return Column(
      children: [
        if (previousSetNumber != null && previousSetNumber != entry.setNumber)
          Padding(
            padding: const EdgeInsets.only(left: 48, bottom: 10, top: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Satz ${entry.setNumber}',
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
                          Text(
                            kindLabel(event),
                            style: textTheme.titleSmall?.copyWith(
                              color: eventColor,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            scoreText,
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (onViewLineup != null)
                            IconButton(
                              key: ValueKey(
                                  'view-match-event-lineup-${event.id}'),
                              tooltip: 'Aufstellung zu diesem Zeitpunkt',
                              onPressed: onViewLineup,
                              icon:
                                  const Icon(Icons.groups_2_outlined, size: 20),
                            ),
                          if (onEdit != null)
                            IconButton(
                              key: ValueKey('edit-match-event-${event.id}'),
                              tooltip: 'Statistik bearbeiten',
                              onPressed: onEdit,
                              icon: const Icon(Icons.edit_outlined, size: 20),
                            ),
                          if (onDelete != null)
                            IconButton(
                              key: ValueKey('delete-match-event-${event.id}'),
                              tooltip: 'Verlaufseintrag löschen',
                              onPressed: onDelete,
                              icon: const Icon(Icons.delete_outline, size: 20),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isMatchEnd
                            ? 'Spiel manuell beendet'
                            : isSetMarker
                                ? event.kind == _setStartKind
                                    ? 'Satz ${entry.setNumber} gestartet'
                                    : 'Satz ${entry.setNumber} beendet'
                                : isTimeout
                                    ? 'Team-Auszeit'
                                    : isSubstitution
                                        ? '${event.replacedPlayerName ?? 'Unbekannt'}${event.replacedPlayerNumber == null ? '' : ' · ${event.replacedPlayerNumber}'} → ${event.playerName} · Position ${(event.rotationPosition ?? 0) + 1}'
                                        : isScoreCorrection
                                            ? event.category
                                        : isRotationHistory
                                            ? rotationHistoryDescription(event)
                                            : '${event.playerName}  •  ${event.category}',
                        style: textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatTimestamp(event.occurredAt),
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

class _ClockTile extends StatelessWidget {
  const _ClockTile({required this.clockText});

  final String clockText;

  @override
  Widget build(BuildContext context) {
    return _ValueTile(title: 'Uhrzeit', value: clockText);
  }
}

class _StopwatchTile extends StatelessWidget {
  const _StopwatchTile({
    required this.stopwatchText,
    required this.stopwatchRunning,
    required this.onToggle,
    required this.onReset,
  });

  final String stopwatchText;
  final bool stopwatchRunning;
  final VoidCallback onToggle;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onToggle,
      onLongPress: onReset,
      child: _ValueTile(
        title: 'Stoppuhr',
        value: stopwatchText,
        icon: stopwatchRunning
            ? Icons.pause_circle_filled
            : Icons.play_circle_fill,
      ),
    );
  }
}

class _SetsTile extends StatelessWidget {
  const _SetsTile({required this.sets});

  final List<_SetScore> sets;

  @override
  Widget build(BuildContext context) {
    final finishedSets = sets.where((set) => set.isFinished);
    final setsWonByUs =
        finishedSets.where((set) => set.us > set.opponent).length;
    final setsWonByOpponent =
        finishedSets.where((set) => set.opponent > set.us).length;
    return _ValueTile(
      title: 'Sätze',
      value: '$setsWonByUs : $setsWonByOpponent',
    );
  }
}

class _PointsTile extends StatelessWidget {
  const _PointsTile({required this.sets, this.onTap});

  final List<_SetScore> sets;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final currentSet = sets.last;
    final tile = _ValueTile(
      title: currentSet.isFinished ? 'Letzter Satz' : 'Punktestand',
      value: '${currentSet.us} : ${currentSet.opponent}',
    );
    if (onTap == null) return tile;
    return InkWell(
      key: const ValueKey('open-large-score'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: tile,
    );
  }
}

class _ValueTile extends StatelessWidget {
  const _ValueTile({
    required this.title,
    required this.value,
    this.icon,
  });

  final String title;
  final String value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: SizedBox(
        width: double.infinity,
        height: 140,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(title, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 44),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      value,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 44,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SetsOverview extends StatelessWidget {
  const _SetsOverview({required this.sets});

  final List<_SetScore> sets;

  @override
  Widget build(BuildContext context) {
    final finishedSets = sets.where((set) => set.isFinished);
    final setsWonByUs =
        finishedSets.where((set) => set.us > set.opponent).length;
    final setsWonByOpponent =
        finishedSets.where((set) => set.opponent > set.us).length;
    final currentSet = sets.last;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Satzstand',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(
              '$setsWonByUs : $setsWonByOpponent',
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              currentSet.isFinished ? 'Letzter Satz' : 'Aktueller Satz',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              '${currentSet.us} : ${currentSet.opponent}',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (sets.length > 1) ...[
              const SizedBox(height: 12),
              const Text('Sätze im Verlauf'),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var index = 0; index < sets.length; index++)
                    Chip(
                      label: Text(
                        '${sets[index].us}:${sets[index].opponent}',
                      ),
                      backgroundColor: !sets[index].isFinished
                          ? null
                          : sets[index].us > sets[index].opponent
                              ? Colors.green.withValues(alpha: 0.2)
                              : const Color(0xFFe57373).withValues(alpha: 0.2),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CategoryTreeStatsTable extends StatefulWidget {
  const _CategoryTreeStatsTable({
    required this.title,
    required this.tree,
    required this.players,
    this.kind,
    this.totalsOnly = false,
  });

  final String title;
  final List<CategoryStatisticNode> tree;
  final List<MatchPlayer> players;
  final String? kind;
  final bool totalsOnly;

  @override
  State<_CategoryTreeStatsTable> createState() =>
      _CategoryTreeStatsTableState();
}

class _CategoryTreeStatsTableState extends State<_CategoryTreeStatsTable> {
  final Set<String> _expandedPaths = <String>{};

  String _path(CategoryStatisticNode node) => '${node.depth}:${node.label}';

  TextStyle _rowStyle(CategoryStatisticNode node) => TextStyle(
        fontSize: node.depth == 0 ? null : 12,
        fontWeight: node.depth == 0 ? FontWeight.bold : FontWeight.normal,
        fontStyle: node.depth >= 2 ? FontStyle.italic : FontStyle.normal,
      );

  double _rowHeight(
    BuildContext context,
    CategoryStatisticNode node,
    String metricLabel,
  ) {
    final style =
        Theme.of(context).textTheme.bodyMedium!.merge(_rowStyle(node));
    final painter = TextPainter(
      text: TextSpan(text: '${node.label} · $metricLabel', style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(
        maxWidth: (185 - node.depth * 4 - (node.children.isEmpty ? 40 : 48))
            .clamp(1.0, 185.0)
            .toDouble(),
      );
    return painter.height < 48 ? 48 : painter.height;
  }

  List<CategoryStatisticNode> get _rows {
    final rows = <CategoryStatisticNode>[];
    void addVisible(CategoryStatisticNode node) {
      if (!node.hasData) return;
      rows.add(node);
      if (!_expandedPaths.contains(_path(node))) return;
      for (final child in node.children) {
        addVisible(child);
      }
    }

    for (final root in widget.tree) {
      if (!root.hasData) continue;
      rows.add(root);
      for (final rootChild in root.children) {
        if (!rootChild.hasData) continue;
        if (_expandedPaths.contains(_path(root))) {
          addVisible(rootChild);
        }
      }
    }
    return rows;
  }

  Iterable<CategoryStatisticNode> get _allRows sync* {
    for (final node in widget.tree) {
      yield node;
      yield* _descendants(node);
    }
  }

  Iterable<CategoryStatisticNode> _descendants(
    CategoryStatisticNode node,
  ) sync* {
    for (final child in node.children) {
      yield child;
      yield* _descendants(child);
    }
  }

  bool get _hasUnassigned => _allRows.any((node) =>
      node.pointsByPlayer.containsKey(null) ||
      node.errorsByPlayer.containsKey(null));

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final metrics = [
      if (widget.kind == null || widget.kind == 'point')
        (label: 'Punkte', color: Colors.green),
      if (widget.kind == null || widget.kind == 'error')
        (label: 'Fehler', color: const Color(0xFFc62828)),
    ];
    final tableRows = [
      for (final node in rows)
        for (final metric in metrics) (node: node, metric: metric),
    ];
    final rowHeights = [
      for (final row in tableRows)
        _rowHeight(context, row.node, row.metric.label),
    ];
    if (_rows.isEmpty) {
      return Card(
        key: ValueKey(
            'category-tree-stats-${widget.kind ?? 'all'}-${widget.title}'),
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Noch keine Punkte oder Fehler erfasst.'),
        ),
      );
    }
    return Card(
      key: ValueKey(
          'category-tree-stats-${widget.kind ?? 'all'}-${widget.title}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 205,
                  child: DataTable(
                    key: ValueKey(
                        'category-tree-category-table-${widget.title}'),
                    dataRowMinHeight: 48,
                    dataRowMaxHeight: double.infinity,
                    columns: const [
                      DataColumn(label: Text('Art / Wertung')),
                    ],
                    rows: [
                      for (var index = 0; index < tableRows.length; index++)
                        DataRow(
                          cells: [
                            DataCell(
                              SizedBox(
                                width: 185,
                                height: rowHeights[index],
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      key: ValueKey(
                                        'indent-category-${widget.title}-${tableRows[index].node.depth}-${tableRows[index].node.label}',
                                      ),
                                      width: tableRows[index].node.depth * 4,
                                    ),
                                    if (tableRows[index]
                                        .node
                                        .children
                                        .isNotEmpty)
                                      IconButton(
                                        key: ValueKey(
                                          'toggle-category-${widget.title}-${tableRows[index].node.label}-${tableRows[index].metric.label}',
                                        ),
                                        tooltip: _expandedPaths.contains(
                                                _path(tableRows[index].node))
                                            ? '${tableRows[index].node.label} zuklappen'
                                            : '${tableRows[index].node.label} aufklappen',
                                        onPressed: () => setState(() {
                                          final path =
                                              _path(tableRows[index].node);
                                          if (_expandedPaths.contains(path)) {
                                            _expandedPaths.remove(path);
                                          } else {
                                            _expandedPaths.add(path);
                                          }
                                        }),
                                        icon: Icon(
                                          _expandedPaths.contains(
                                                  _path(tableRows[index].node))
                                              ? Icons.expand_less
                                              : Icons.expand_more,
                                          size: 18,
                                        ),
                                      ),
                                    if (tableRows[index].node.children.isEmpty)
                                      const SizedBox(width: 40),
                                    Flexible(
                                      child: Text(
                                        '${tableRows[index].node.label} · ${tableRows[index].metric.label}',
                                        softWrap: true,
                                        style: _rowStyle(
                                          tableRows[index].node,
                                        ).copyWith(
                                          color: tableRows[index].metric.color,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      key:
                          ValueKey('category-tree-value-table-${widget.title}'),
                      dataRowMinHeight: 48,
                      dataRowMaxHeight: double.infinity,
                      columns: [
                        if (widget.totalsOnly)
                          const DataColumn(label: Text('Gesamt'), numeric: true)
                        else ...[
                          for (final player
                              in List<MatchPlayer>.from(widget.players)
                                ..sort(compareStatisticsPlayers))
                            DataColumn(
                              label: Text(player.id == -1
                                  ? 'Unbekannt'
                                  : player.id == -2
                                      ? 'Mannschaft'
                                      : '${player.name} · ${player.number}'),
                            ),
                          if (_hasUnassigned)
                            const DataColumn(label: Text('Nicht zugeordnet')),
                        ],
                      ],
                      rows: [
                        for (var index = 0; index < tableRows.length; index++)
                          DataRow(
                            cells: [
                              if (widget.totalsOnly)
                                DataCell(
                                  SizedBox(
                                    height: rowHeights[index],
                                    child: Center(
                                      child: Text(
                                        '${widget.kind == 'point' ? tableRows[index].node.pointsCount : tableRows[index].node.errorsCount}',
                                        style: _rowStyle(
                                          tableRows[index].node,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              else ...[
                                for (final player
                                    in List<MatchPlayer>.from(widget.players)
                                      ..sort(compareStatisticsPlayers))
                                  DataCell(
                                    SizedBox(
                                      height: rowHeights[index],
                                      child: Center(
                                        child: Text(
                                          '${(tableRows[index].metric.label == 'Punkte' ? tableRows[index].node.pointsByPlayer : tableRows[index].node.errorsByPlayer)[player.id] ?? 0}',
                                          style: TextStyle(
                                            fontWeight: tableRows[index]
                                                    .node
                                                    .children
                                                    .isEmpty
                                                ? FontWeight.normal
                                                : FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_hasUnassigned)
                                  DataCell(
                                    SizedBox(
                                      height: rowHeights[index],
                                      child: Center(
                                        child: Text(
                                          '${(tableRows[index].metric.label == 'Punkte' ? tableRows[index].node.pointsByPlayer : tableRows[index].node.errorsByPlayer)[null] ?? 0}',
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerGameCategoryTables extends StatelessWidget {
  const _PlayerGameCategoryTables({
    required this.matches,
    this.sourceMatches,
  });

  final List<MatchGame> matches;
  final List<MatchGame>? sourceMatches;

  String _formatDateTime(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}.${value.month.toString().padLeft(2, '0')}.${value.year}';

  String _matchLabel(MatchGame match) {
    final opponent =
        match.opponentTeam.isEmpty ? 'Spiel' : 'vs. ${match.opponentTeam}';
    return '$opponent · ${_formatDateTime(match.matchDateTime)}';
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          for (final match in matches)
            for (final player
                in List<MatchPlayer>.from(match.players)
                  ..sort(compareStatisticsPlayers))
              Builder(builder: (context) {
                final isMatchComparison =
                    sourceMatches != null && sourceMatches!.length > 1;
                final trendMatches =
                    isMatchComparison ? sourceMatches! : <MatchGame>[match];
                final orderedTrendMatches = List<MatchGame>.from(trendMatches)
                  ..sort((first, second) =>
                      compareMatchesByGameTime(second, first));
                final playerEvents = match.events
                    .where((event) => event.scorerIds.contains(player.id))
                    .toList();
                final timeoutMarkers = trendMatches
                    .expand((source) => source.events
                        .where((event) => event.kind == 'timeout')
                        .map((event) => event.occurredAt))
                    .toList();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    key: ValueKey(
                        'player-game-category-section-${match.id}-${player.id}'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MatchStatsTrendChart(
                        key: ValueKey(
                            'player-game-chart-${match.id}-${player.id}'),
                        title: isMatchComparison
                            ? '${player.name} · Spielvergleich · je Partie ab 0'
                            : '${player.name} · ${_matchLabel(match)} · Punkte und Fehler',
                        samples: matchPlayerTrendSamples(
                          match,
                          trendMatches,
                          player.id,
                          resetPerMatch: isMatchComparison,
                        ),
                        timeoutMarkers: timeoutMarkers,
                        matchRanges: matchTimeRangesFor(trendMatches),
                        comparisonMode: isMatchComparison,
                        matchLabels: isMatchComparison
                            ? orderedTrendMatches
                                .map((source) => source.opponentTeam.isEmpty
                                    ? _formatDateTime(source.matchDateTime)
                                    : source.opponentTeam)
                                .toList()
                            : const <String>[],
                        showOpponentErrors: false,
                        showTimeLabels: sourceMatches == null,
                        height: 180,
                      ),
                      const SizedBox(height: 8),
                      _PlayerCategoryStatsTable(
                        key: ValueKey(
                            'player-game-tree-${match.id}-${player.id}'),
                        title:
                            '${player.name} · ${_matchLabel(match)} · Punkte und Fehler',
                        pointTree: categoryStatisticsTree(
                          playerEvents,
                          [player],
                          kind: 'point',
                        ),
                        errorTree: categoryStatisticsTree(
                          playerEvents,
                          [player],
                          kind: 'error',
                        ),
                        players: [player],
                      ),
                    ],
                  ),
                );
              }),
        ],
      );
}

class _PlayerCategoryStatsTable extends StatefulWidget {
  const _PlayerCategoryStatsTable({
    super.key,
    required this.title,
    required this.pointTree,
    required this.errorTree,
    required this.players,
  });

  final String title;
  final List<CategoryStatisticNode> pointTree;
  final List<CategoryStatisticNode> errorTree;
  final List<MatchPlayer> players;

  @override
  State<_PlayerCategoryStatsTable> createState() =>
      _PlayerCategoryStatsTableState();
}

class _PlayerCategoryStatsTableState extends State<_PlayerCategoryStatsTable> {
  final Set<String> _expandedPaths = <String>{};

  String _path(CategoryStatisticNode node) => '${node.depth}:${node.label}';

  String _expansionKey(String kind, CategoryStatisticNode node) =>
      '$kind:${_path(node)}';

  TextStyle _rowStyle(CategoryStatisticNode node) => TextStyle(
        fontSize: node.depth == 0 ? null : 12,
        fontWeight: node.depth == 0 ? FontWeight.bold : FontWeight.normal,
        fontStyle: node.depth >= 2 ? FontStyle.italic : FontStyle.normal,
      );

  double _rowHeight(
      BuildContext context, ({CategoryStatisticNode node, String kind}) row) {
    final style = Theme.of(context).textTheme.bodyMedium!.merge(
          _rowStyle(row.node),
        );
    final label =
        '${row.node.label} · ${row.kind == 'point' ? 'Punkte' : 'Fehler'}';
    final textWidth =
        (185 - row.node.depth * 4 - (row.node.children.isNotEmpty ? 48 : 40))
            .clamp(1.0, 185.0)
            .toDouble();
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: textWidth);
    return painter.height < 48 ? 48 : painter.height;
  }

  List<({CategoryStatisticNode node, String kind})> _rowsForTree(
    List<CategoryStatisticNode> tree,
    String kind,
  ) {
    final rows = <({CategoryStatisticNode node, String kind})>[];

    void addVisible(CategoryStatisticNode node) {
      if (!node.hasData) return;
      rows.add((node: node, kind: kind));
      if (!_expandedPaths.contains(_expansionKey(kind, node))) return;
      for (final child in node.children) {
        addVisible(child);
      }
    }

    for (final root in tree) {
      if (!root.hasData) continue;
      rows.add((node: root, kind: kind));
      if (!_expandedPaths.contains(_expansionKey(kind, root))) continue;
      for (final child in root.children) {
        addVisible(child);
      }
    }
    return rows;
  }

  Iterable<CategoryStatisticNode> _allNodes(
    List<CategoryStatisticNode> tree,
  ) sync* {
    for (final node in tree) {
      yield node;
      for (final child in _allNodes(node.children)) {
        yield child;
      }
    }
  }

  bool get _hasUnassigned => [
        ..._allNodes(widget.pointTree),
        ..._allNodes(widget.errorTree),
      ].any((node) =>
          node.pointsByPlayer.containsKey(null) ||
          node.errorsByPlayer.containsKey(null));

  @override
  Widget build(BuildContext context) {
    final rows = [
      ..._rowsForTree(widget.pointTree, 'point'),
      ..._rowsForTree(widget.errorTree, 'error'),
    ];
    final rowHeights = [
      for (final row in rows) _rowHeight(context, row),
    ];
    if (rows.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Noch keine Punkte oder Fehler erfasst.'),
        ),
      );
    }

    return Card(
      key: const ValueKey('category-tree-player-stats'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 205,
                  child: DataTable(
                    key: const ValueKey('category-tree-player-category-table'),
                    dataRowMinHeight: 48,
                    dataRowMaxHeight: double.infinity,
                    columns: const [
                      DataColumn(label: Text('Art / Wertung')),
                    ],
                    rows: [
                      for (var index = 0; index < rows.length; index++)
                        DataRow(
                          cells: [
                            DataCell(
                              SizedBox(
                                width: 185,
                                height: rowHeights[index],
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      key: ValueKey(
                                        'indent-player-category-${rows[index].kind}-${rows[index].node.depth}-${rows[index].node.label}',
                                      ),
                                      width: rows[index].node.depth * 4,
                                    ),
                                    if (rows[index].node.children.isNotEmpty)
                                      IconButton(
                                        key: ValueKey(
                                          'toggle-player-category-${rows[index].kind}-${rows[index].node.depth}-${rows[index].node.label}',
                                        ),
                                        tooltip: _expandedPaths.contains(
                                                _expansionKey(rows[index].kind,
                                                    rows[index].node))
                                            ? '${rows[index].node.label} zuklappen'
                                            : '${rows[index].node.label} aufklappen',
                                        onPressed: () => setState(() {
                                          final key = _expansionKey(
                                              rows[index].kind,
                                              rows[index].node);
                                          if (!_expandedPaths.add(key)) {
                                            _expandedPaths.remove(key);
                                          }
                                        }),
                                        icon: Icon(
                                          _expandedPaths.contains(_expansionKey(
                                                  rows[index].kind,
                                                  rows[index].node))
                                              ? Icons.expand_less
                                              : Icons.expand_more,
                                          size: 18,
                                        ),
                                      ),
                                    if (rows[index].node.children.isEmpty)
                                      const SizedBox(width: 40),
                                    Flexible(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minHeight: 48,
                                        ),
                                        child: Text(
                                          '${rows[index].node.label} · ${rows[index].kind == 'point' ? 'Punkte' : 'Fehler'}',
                                          softWrap: true,
                                          style: _rowStyle(rows[index].node)
                                              .copyWith(
                                            color: rows[index].kind == 'point'
                                                ? Colors.green
                                                : const Color(0xFFc62828),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      key: const ValueKey('category-tree-player-value-table'),
                      dataRowMinHeight: 48,
                      dataRowMaxHeight: double.infinity,
                      columns: [
                        for (final player
                            in List<MatchPlayer>.from(widget.players)
                              ..sort(compareStatisticsPlayers))
                          DataColumn(
                            label: Text(player.id == -1
                                ? 'Unbekannt'
                                : player.id == -2
                                    ? 'Mannschaft'
                                    : '${player.name} · ${player.number}'),
                          ),
                        if (_hasUnassigned)
                          const DataColumn(label: Text('Nicht zugeordnet')),
                      ],
                      rows: [
                        for (var index = 0; index < rows.length; index++)
                          DataRow(
                            cells: [
                              for (final player
                                  in List<MatchPlayer>.from(widget.players)
                                    ..sort(compareStatisticsPlayers))
                                DataCell(
                                  SizedBox(
                                    height: rowHeights[index],
                                    child: Center(
                                      child: Text(
                                        '${(rows[index].kind == 'point' ? rows[index].node.pointsByPlayer : rows[index].node.errorsByPlayer)[player.id] ?? 0}',
                                        style: _rowStyle(rows[index].node)
                                            .copyWith(
                                          color: rows[index].kind == 'point'
                                              ? Colors.green
                                              : const Color(0xFFc62828),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (_hasUnassigned)
                                DataCell(
                                  SizedBox(
                                    height: rowHeights[index],
                                    child: Center(
                                      child: Text(
                                        '${(rows[index].kind == 'point' ? rows[index].node.pointsByPlayer : rows[index].node.errorsByPlayer)[null] ?? 0}',
                                        style: _rowStyle(rows[index].node),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatisticsTotalCard extends StatelessWidget {
  const _StatisticsTotalCard({
    super.key,
    required this.title,
    required this.value,
    required this.color,
  });

  final String title;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 4),
              Text(
                '$value',
                key: ValueKey('statistics-total-value-$title'),
                style: TextStyle(
                  color: color,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      );
}
