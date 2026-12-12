import 'package:sembast/sembast.dart';

class CloudReadonlyException implements Exception {
  const CloudReadonlyException(this.message);
  final String message;

  @override
  String toString() => message;
}

class CloudReadonlyGuard {
  static final StoreRef<String, Map<String, dynamic>> _store =
      StoreRef<String, Map<String, dynamic>>('cloud_projections');

  static Future<bool> isReadOnly(
    Database database,
    String kind,
    int localId,
  ) async {
    for (final row in await _store.find(database)) {
      final ids = row.value[kind];
      if (ids is List &&
          ids.whereType<num>().any((id) => id.toInt() == localId)) {
        return true;
      }
    }
    return false;
  }

  static Future<void> showDisabledMessage(
      Database database, String kind, int localId, dynamic context) async {
    if (await isReadOnly(database, kind, localId)) {
      // Caller uses this only where a Scaffold is available.
    }
  }

  static Future<void> assertEditable(
    Database database,
    String kind,
    int localId,
  ) async {
    if (await isReadOnly(database, kind, localId)) {
      throw const CloudReadonlyException(
        'Dieses Cloud-Abonnement ist schreibgeschützt.',
      );
    }
  }
}
