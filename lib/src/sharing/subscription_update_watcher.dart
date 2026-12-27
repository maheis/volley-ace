import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sembast/sembast.dart';

import '../settings/app_settings.dart';
import '../settings/server_connection_client.dart';
import 'cloud_projection.dart';
import 'team_sharing_repository.dart';

String _message(Object error) => switch (error) {
  ServerRequestException() => error.message,
  FormatException() => error.message,
  CloudProjectionException() => error.message,
  _ => 'Verbindung oder sicheren Gerätespeicher prüfen.',
};

class SubscriptionCheckResult {
  const SubscriptionCheckResult({
    required this.checked,
    required this.imported,
    required this.removed,
    required this.failures,
  });

  final int checked;
  final int imported;
  final List<String> removed;
  final List<String> failures;
}

class SubscriptionUpdateCoordinator {
  static final _instances = Expando<SubscriptionUpdateCoordinator>();

  static SubscriptionUpdateCoordinator forDatabase(Database database) =>
      _instances[database] ??= SubscriptionUpdateCoordinator._();

  SubscriptionUpdateCoordinator._();

  final Map<String, int> _postponed = {};
  Future<void> _previous = Future<void>.value();

  Future<SubscriptionCheckResult> check({
    required TeamSharingRepository repository,
    required bool Function() isActive,
    required Future<bool?> Function(CloudTeam current, CloudTeam remote)
    confirm,
    bool includePostponed = false,
  }) async {
    final previous = _previous;
    final done = Completer<void>();
    _previous = done.future;
    await previous;
    var checked = 0;
    var imported = 0;
    final removed = <String>[];
    final failures = <String>[];
    try {
      if (isActive()) {
        final entries = (await repository.load()).where(
          (entry) => !entry.owner,
        );
        for (final entry in entries) {
          if (!isActive()) break;
          checked++;
          try {
            final remote = await repository.fetch(entry);
            if (!isActive()) break;
            if (remote.revision <= entry.revision ||
                (!includePostponed &&
                    (_postponed[entry.recordKey] ?? 0) >= remote.revision)) {
              continue;
            }
            final current = (await repository.load())
                .where((item) => item.recordKey == entry.recordKey)
                .firstOrNull;
            if (!isActive()) break;
            if (current == null ||
                current.owner ||
                current.revision != entry.revision) {
              continue;
            }
            final accept = await confirm(current, remote);
            if (!isActive()) break;
            if (accept == true) {
              await repository.refresh(current);
              imported++;
              _postponed.remove(entry.recordKey);
            } else {
              _postponed[entry.recordKey] = remote.revision;
            }
          } on TeamPublicationRevokedException {
            try {
              await repository.removeRevoked(entry);
              _postponed.remove(entry.recordKey);
              removed.add(entry.name);
            } catch (error) {
              failures.add('${entry.name}: ${_message(error)}');
            }
          } catch (error) {
            failures.add('${entry.name}: ${_message(error)}');
          }
        }
      }
    } catch (error) {
      failures.add(_message(error));
    } finally {
      done.complete();
    }
    return SubscriptionCheckResult(
      checked: checked,
      imported: imported,
      removed: removed,
      failures: failures,
    );
  }
}

Future<bool?> confirmSubscriptionUpdate(
  BuildContext context,
  CloudTeam current,
  CloudTeam remote,
) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Neuer Teamstand verfügbar'),
    content: Text(
      '${remote.name}: Revision ${remote.revision} ist verfügbar '
      '(bisher ${current.revision}). Jetzt importieren?',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Später'),
      ),
      FilledButton(
        key: const ValueKey('import-subscription-update'),
        onPressed: () => Navigator.pop(context, true),
        child: const Text('Importieren'),
      ),
    ],
  ),
);

class SubscriptionUpdateWatcher extends StatefulWidget {
  const SubscriptionUpdateWatcher({
    super.key,
    required this.database,
    required this.settings,
    required this.child,
    this.repository,
    this.interval = const Duration(minutes: 15),
  });

  final Database database;
  final AppSettings settings;
  final Widget child;
  final TeamSharingRepository? repository;
  final Duration interval;

  @override
  State<SubscriptionUpdateWatcher> createState() =>
      _SubscriptionUpdateWatcherState();
}

class _SubscriptionUpdateWatcherState extends State<SubscriptionUpdateWatcher>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _checking = false;
  bool _reportedError = false;

  TeamSharingRepository get _repository =>
      widget.repository ??
      TeamSharingRepository(widget.database, settings: widget.settings);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(widget.interval, (_) => unawaited(_check()));
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_check()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (!mounted || _checking) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    _checking = true;
    SubscriptionCheckResult result;
    try {
      result = await SubscriptionUpdateCoordinator.forDatabase(widget.database)
          .check(
            repository: _repository,
            isActive: () =>
                mounted &&
                (WidgetsBinding.instance.lifecycleState == null ||
                    WidgetsBinding.instance.lifecycleState ==
                        AppLifecycleState.resumed),
            confirm: (current, remote) =>
                confirmSubscriptionUpdate(context, current, remote),
          );
    } finally {
      _checking = false;
    }
    if (!mounted) return;
    if (result.removed.isNotEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            'Freigabe aufgehoben, Abo entfernt: ${result.removed.join(', ')}',
          ),
        ),
      );
    }
    if (result.failures.isEmpty) {
      _reportedError = false;
    } else if (!_reportedError) {
      _reportedError = true;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            'Cloud-Prüfung fehlgeschlagen: ${result.failures.join(' · ')}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
