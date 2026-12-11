import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'linux_update_service.dart';

class LinuxUpdateGate extends StatefulWidget {
  const LinuxUpdateGate({
    super.key,
    required this.enabled,
    required this.preview,
    required this.child,
    this.service,
  });

  final bool enabled;
  final bool preview;
  final Widget child;
  final LinuxUpdateService? service;

  @override
  State<LinuxUpdateGate> createState() => _LinuxUpdateGateState();
}

class _LinuxUpdateGateState extends State<LinuxUpdateGate> {
  late final LinuxUpdateService _service;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? LinuxUpdateService();
    if (widget.enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  Future<void> _check() async {
    LinuxRelease? release;
    try {
      release = await _service.check(preview: widget.preview);
    } catch (error) {
      debugPrint('VolleyAce update check: $error');
      return;
    }
    if (release == null || !mounted) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update verfügbar'),
        content: Text(
          'VolleyAce ${release!.version}${release.preview ? ' (Preview)' : ''} ist verfügbar. '
          'Jetzt herunterladen und installieren?\n\n'
          'Für die Installation wird dein sudo-Passwort im Systemdialog abgefragt.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Später'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.system_update_alt),
            label: const Text('Aktualisieren'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    final selectedRelease = release;
    final progress =
        ValueNotifier<(String, double?)>(('Update wird vorbereitet', null));
    final dialog = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: ValueListenableBuilder<(String, double?)>(
          valueListenable: progress,
          builder: (context, value, _) => AlertDialog(
            title: const Text('VolleyAce aktualisieren'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value.$1),
                  const SizedBox(height: 16),
                  LinearProgressIndicator(value: value.$2),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    String? errorMessage;
    try {
      await _service.install(selectedRelease, onProgress: (message, fraction) {
        progress.value = (message, fraction);
      });
    } catch (error) {
      errorMessage = error is LinuxUpdateException
          ? error.message
          : 'Das Update konnte nicht installiert werden. Bitte erneut versuchen.';
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      await dialog;
      progress.dispose();
    }
    if (!mounted) return;
    if (errorMessage != null) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Update nicht installiert'),
          content: Text(errorMessage!),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Schließen'),
            ),
          ],
        ),
      );
      return;
    }
    final restart = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update installiert'),
        content: Text(
            'VolleyAce ${selectedRelease.version} ist installiert. Jetzt neu starten?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Später'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.restart_alt),
            label: const Text('Neu starten'),
          ),
        ],
      ),
    );
    if (restart == true && mounted) {
      try {
        await Process.start('/opt/volleyace/volley_ace', [],
            workingDirectory: '/opt/volleyace',
            mode: ProcessStartMode.detached);
        await windowManager.close();
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Bitte VolleyAce über das Startmenü neu öffnen.'),
          ));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
