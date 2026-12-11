import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sembast/sembast.dart';

import '../settings/app_settings.dart';
import '../settings/server_connection_client.dart';
import '../teams/teams_page.dart';
import 'team_publication.dart';

abstract interface class TeamKeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureTeamKeyStore implements TeamKeyStore {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class CloudTeam {
  const CloudTeam(
      {required this.id,
      required this.origin,
      required this.revision,
      required this.payload,
      required this.owner,
      this.localTeamId,
      this.updatedAt});

  final String id;
  final String origin;
  final int revision;
  final Map<String, dynamic> payload;
  final bool owner;
  final int? localTeamId;
  final String? updatedAt;
  String get name => '${(payload['team'] as Map)['name']}';
  String get recordKey => sha256.convert(utf8.encode('$origin/$id')).toString();
  String keyName(String role) => 'volleyace.team.$recordKey.$role';

  Map<String, dynamic> toJson() => {
        'id': id,
        'origin': origin,
        'revision': revision,
        'payload': payload,
        'owner': owner,
        'localTeamId': localTeamId,
        'updatedAt': updatedAt,
      };

  static CloudTeam fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final origin = json['origin'];
    final revision = json['revision'];
    final payload = json['payload'];
    if (id is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ||
        origin is! String ||
        revision is! int ||
        revision < 0 ||
        payload is! Map) {
      throw const FormatException('Ungültiger Cloud-Teamstand.');
    }
    TeamPublication.validate(Map<String, dynamic>.from(payload));
    return CloudTeam(
        id: id,
        origin: ServerConnectionClient.originFor(origin),
        revision: revision,
        payload: Map<String, dynamic>.from(payload),
        owner: json['owner'] == true,
        localTeamId:
            json['localTeamId'] is int ? json['localTeamId'] as int : null,
        updatedAt:
            json['updatedAt'] is String ? json['updatedAt'] as String : null);
  }
}

class TeamSharingRepository {
  TeamSharingRepository(this.database,
      {required this.settings,
      TeamKeyStore? keyStore,
      ServerConnectionClient? client})
      : _keys = keyStore ?? SecureTeamKeyStore(),
        _client = client ?? ServerConnectionClient();

  static final _store = StoreRef<String, Map<String, dynamic>>('cloud_teams');
  final Database database;
  final AppSettings settings;
  final TeamKeyStore _keys;
  final ServerConnectionClient _client;

  Future<List<CloudTeam>> load() => loadCached(database);

  static Future<List<CloudTeam>> loadCached(Database database) async =>
      (await _store.find(database))
          .map((row) => CloudTeam.fromJson(row.value))
          .toList();

  static Stream<List<CloudTeam>> watchCache(Database database) => _store
      .query()
      .onSnapshots(database)
      .map((rows) => rows.map((row) => CloudTeam.fromJson(row.value)).toList());

  String _origin() {
    try {
      return ServerConnectionClient.originFor(settings.serverUrl);
    } on FormatException {
      throw const ServerRequestException(
          'Bitte zuerst die HTTPS-Serveradresse in den Einstellungen einrichten.');
    }
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? payload,
    Map<String, String> headers = const {},
    String? origin,
  }) async {
    final configured = _origin();
    if (origin != null && configured != origin) {
      throw const ServerRequestException(
          'Dieses Team gehört zu einem anderen Server. Bitte zuerst die passende Serververbindung einstellen.');
    }
    return await _client.requestJson(
            serverUrl: configured,
            method: method,
            path: path,
            payload: payload,
            headers: headers,
            allowUntrustedCertificate:
                settings.allowUntrustedServerCertificate) ??
        {};
  }

  Future<void> _save(CloudTeam team) =>
      _store.record(team.recordKey).put(database, team.toJson());

  Future<String> _key(CloudTeam team, String role) async {
    final value = await _keys.read(team.keyName(role));
    if (value == null || value.isEmpty) {
      throw const ServerRequestException(
          'Team-Zugang fehlt im sicheren Gerätespeicher. Bitte den gesicherten Zugang wiederherstellen.');
    }
    return value;
  }

  CloudTeam _response(Map<String, dynamic> value,
      {required CloudTeam previous, int? localTeamId}) {
    if (value['id'] != previous.id ||
        value['revision'] is! int ||
        (value['revision'] as int) < 1 ||
        (value['revision'] as int) < previous.revision) {
      throw const FormatException(
          'Unerwartete Team-ID oder Revision vom Server.');
    }
    return CloudTeam.fromJson({
      ...value,
      'origin': previous.origin,
      'owner': previous.owner,
      'localTeamId': localTeamId ?? previous.localTeamId
    });
  }

  Future<CloudTeam> publish(Team localTeam, {CloudTeam? existing}) async {
    final payload = await TeamPublication.build(database, localTeam);
    final origin = _origin();
    var entry = existing;
    if (entry == null) {
      final matches = (await load()).where((item) =>
          item.owner &&
          item.origin == origin &&
          item.localTeamId == localTeam.id);
      entry = matches.firstOrNull;
    }
    if (entry != null && !entry.owner) {
      throw const ServerRequestException(
          'Ein lesendes Abonnement darf nicht veröffentlichen.');
    }
    if (entry?.localTeamId != null && entry!.localTeamId != localTeam.id) {
      throw const ServerRequestException(
          'Diese Veröffentlichung ist an ein anderes lokales Team gebunden.');
    }
    if (entry != null && entry.origin != origin) {
      throw const ServerRequestException(
          'Die Serveradresse stimmt nicht mit der Veröffentlichung überein.');
    }
    if (entry == null) {
      final random = Random.secure();
      final id = List.generate(
              16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
      entry = CloudTeam(
          id: id,
          origin: origin,
          revision: 0,
          payload: payload,
          owner: true,
          localTeamId: localTeam.id);
      final readPIN = List.generate(8, (_) => random.nextInt(10)).join();
      final writeKey =
          'Va1!${base64Url.encode(List.generate(32, (_) => random.nextInt(256))).replaceAll('=', '')}';
      await _keys.write(entry.keyName('read'), readPIN);
      await _keys.write(entry.keyName('write'), writeKey);
      await _save(entry);
    }
    final writeKey = await _key(entry, 'write');
    final response = entry.revision == 0
        ? await _request('POST', '/api/v1/teams',
            payload: payload,
            origin: entry.origin,
            headers: {
                'X-Team-ID': entry.id,
                'X-Team-Key': writeKey,
                'X-Team-Read-PIN': await _key(entry, 'read')
              })
        : await _request('PUT', '/api/v1/teams/${entry.id}',
            payload: payload,
            origin: entry.origin,
            headers: {'X-Team-Key': writeKey, 'If-Match': '${entry.revision}'});
    final result =
        _response(response, previous: entry, localTeamId: localTeam.id);
    await _save(result);
    return result;
  }

  Future<CloudTeam> subscribe(String id, String readPIN) async {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ||
        !RegExp(r'^[0-9]{8}$').hasMatch(readPIN)) {
      throw const FormatException('Team-ID und achtstellige Lese-PIN prüfen.');
    }
    final origin = _origin();
    final response = await _request('GET', '/api/v1/teams/$id',
        headers: {'X-Team-Key': readPIN});
    final entry =
        CloudTeam.fromJson({...response, 'origin': origin, 'owner': false});
    if (entry.id != id || entry.revision < 1) {
      throw const FormatException('Unerwartete Teamantwort.');
    }
    final existing = await _store.record(entry.recordKey).get(database);
    if (existing?['owner'] == true) {
      throw const ServerRequestException(
          'Dieses Team wird auf diesem Gerät bereits veröffentlicht.');
    }
    await _keys.write(entry.keyName('read'), readPIN);
    await _save(entry);
    return entry;
  }

  Future<CloudTeam> refresh(CloudTeam entry) async {
    final response = await _request('GET', '/api/v1/teams/${entry.id}',
        origin: entry.origin,
        headers: {
          'X-Team-Key': await _key(entry, entry.owner ? 'write' : 'read')
        });
    final result = _response(response, previous: entry);
    await _save(result);
    return result;
  }

  Future<void> remove(CloudTeam entry) async {
    if (entry.owner && entry.revision > 0) {
      await _request('DELETE', '/api/v1/teams/${entry.id}',
          origin: entry.origin,
          headers: {
            'X-Team-Key': await _key(entry, 'write'),
            'If-Match': '${entry.revision}'
          });
    }
    await _store.record(entry.recordKey).delete(database);
    await _keys.delete(entry.keyName('read'));
    await _keys.delete(entry.keyName('write'));
  }

  Future<String> accessBackup(CloudTeam entry,
          {bool includeWriteKey = false}) async =>
      jsonEncode({
        'type': 'volleyace-team-access',
        'version': 1,
        'server': entry.origin,
        'id': entry.id,
        'readPin': await _key(entry, 'read'),
        if (includeWriteKey && entry.owner)
          'writeKey': await _key(entry, 'write')
      });

  Future<CloudTeam> restoreAccess(String encoded) async {
    final decoded = jsonDecode(encoded);
    if (decoded is! Map ||
        decoded['type'] != 'volleyace-team-access' ||
        decoded['version'] != 1 ||
        decoded['server'] != _origin() ||
        decoded['id'] is! String ||
        decoded['readPin'] is! String) {
      throw const FormatException(
          'Ungültiger Team-Zugang oder abweichende Serveradresse.');
    }
    final id = decoded['id'] as String;
    final readPIN = decoded['readPin'] as String;
    final writeKey = decoded['writeKey'];
    if (writeKey == null) return subscribe(id, readPIN);
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ||
        !RegExp(r'^[0-9]{8}$').hasMatch(readPIN) ||
        writeKey is! String ||
        writeKey.length < 32 ||
        writeKey.length > 256) {
      throw const FormatException('Ungültiger Schreibzugang.');
    }
    final response = await _request('GET', '/api/v1/teams/$id',
        headers: {'X-Team-Key': writeKey});
    final entry =
        CloudTeam.fromJson({...response, 'origin': _origin(), 'owner': true});
    if (entry.id != id || entry.revision < 1) {
      throw const FormatException('Unerwartete Teamantwort.');
    }
    await _keys.write(entry.keyName('read'), readPIN);
    await _keys.write(entry.keyName('write'), writeKey);
    await _save(entry);
    return entry;
  }
}
