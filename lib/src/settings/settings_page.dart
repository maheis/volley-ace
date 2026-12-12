import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:sembast/sembast.dart';

import 'app_settings.dart';
import '../theme/app_palette.dart';
import 'server_connection_client.dart';
import '../sharing/team_sharing_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.initial,
    this.serverConnectionClient,
    this.database,
  });

  final AppSettings initial;
  final ServerConnectionClient? serverConnectionClient;
  final Database? database;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late String _fontFamily;
  late double _textScaleFactor;
  late bool _useLightTheme;
  late int _accentColorValue;
  late int _highlightColorValue;
  late bool _allowUntrustedServerCertificate;
  late bool _preview;
  late final TextEditingController _serverUrlController;
  late final TextEditingController _serverPinController;
  late final ServerConnectionClient _serverConnectionClient;
  String _initialServerPin = '';
  String? _serverCredentialError;
  String? _serverConnectionMessage;
  bool _serverPinLoaded = false;
  bool _removeServerPin = false;
  bool _testingServerConnection = false;

  bool get _hasChanges {
    return _fontFamily != widget.initial.fontFamily ||
        _preview != widget.initial.preview ||
        _textScaleFactor != widget.initial.textScaleFactor ||
        _useLightTheme != widget.initial.useLightTheme ||
        _accentColorValue != widget.initial.accentColorValue ||
        _highlightColorValue != widget.initial.highlightColorValue ||
        _serverUrlController.text.trim() != widget.initial.serverUrl ||
        _allowUntrustedServerCertificate !=
            widget.initial.allowUntrustedServerCertificate ||
        (_serverPinLoaded &&
            (_removeServerPin
                ? _initialServerPin.isNotEmpty
                : _serverPinController.text.trim() != _initialServerPin));
  }

  @override
  void initState() {
    super.initState();
    _fontFamily = widget.initial.fontFamily;
    _textScaleFactor = widget.initial.textScaleFactor;
    _useLightTheme = widget.initial.useLightTheme;
    _preview = widget.initial.preview;
    _accentColorValue = widget.initial.accentColorValue;
    _highlightColorValue = widget.initial.highlightColorValue;
    _allowUntrustedServerCertificate =
        widget.initial.allowUntrustedServerCertificate;
    _serverUrlController =
        TextEditingController(text: widget.initial.serverUrl);
    _serverPinController = TextEditingController();
    _serverConnectionClient =
        widget.serverConnectionClient ?? ServerConnectionClient();
    _loadServerPin();
  }

  @override
  void dispose() {
    _serverUrlController.dispose();
    _serverPinController.dispose();
    super.dispose();
  }

  Future<void> _loadServerPin() async {
    try {
      final pin = await _serverConnectionClient.readServerPin();
      if (!mounted) return;
      _initialServerPin = pin ?? '';
      _serverPinController.text = _initialServerPin;
      setState(() => _serverPinLoaded = true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _serverPinLoaded = true;
        _serverCredentialError =
            'PIN konnte nicht aus dem Gerätespeicher gelesen werden.';
      });
    }
  }

  Future<void> _saveSettings() async {
    try {
      if (_removeServerPin) {
        await _serverConnectionClient.deleteServerPin();
      } else if (_serverPinController.text.trim().isNotEmpty) {
        await _serverConnectionClient.saveServerPin(
          _serverPinController.text.trim(),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(
        AppSettings(
          fontFamily: _fontFamily,
          textScaleFactor: _textScaleFactor,
          useLightTheme: _useLightTheme,
          accentColorValue: _accentColorValue,
          highlightColorValue: _highlightColorValue,
          serverUrl: _serverUrlController.text.trim(),
          allowUntrustedServerCertificate: _allowUntrustedServerCertificate,
          preview: _preview,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _serverCredentialError =
            'Server-PIN konnte nicht sicher gespeichert werden.';
      });
    }
  }

  Future<bool> _confirmCertificateFingerprint(
    ServerConnectionResult result,
  ) async {
    final fingerprint = result.fingerprint;
    if (fingerprint == null) return false;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Serverzertifikat bestätigen?'),
            content: SelectableText(
              'Server: ${_serverUrlController.text.trim()}\n\n${result.message}\n\nFingerprint:\n$fingerprint\n\nNur bestätigen, wenn dieser Fingerprint über einen vertrauenswürdigen Weg geprüft wurde.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Abbrechen'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Fingerprint vertrauen'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _testServerConnection() async {
    if (_testingServerConnection) return;
    setState(() {
      _testingServerConnection = true;
      _serverConnectionMessage = null;
      _serverCredentialError = null;
    });

    try {
      var pin = _serverPinController.text.trim();
      if (pin.isEmpty) {
        pin = (await _serverConnectionClient.readServerPin()) ?? '';
      }
      if (pin.isEmpty) {
        setState(() => _serverConnectionMessage =
            'Bitte zuerst eine Server-PIN eingeben.');
        return;
      }

      final serverUrl = _serverUrlController.text.trim();
      var result = await _serverConnectionClient.testConnection(
        serverUrl: serverUrl,
        pin: pin,
        allowUntrustedCertificate: _allowUntrustedServerCertificate,
      );
      if (result.needsCertificateApproval) {
        final approved = await _confirmCertificateFingerprint(result);
        if (!approved || !mounted) return;
        await _serverConnectionClient.trustFingerprint(
          serverUrl,
          result.fingerprint!,
        );
        result = await _serverConnectionClient.testConnection(
          serverUrl: serverUrl,
          pin: pin,
          allowUntrustedCertificate: _allowUntrustedServerCertificate,
        );
      }
      if (!mounted) return;
      setState(() {
        _serverConnectionMessage = result.isConnected && result.version != null
            ? '${result.message} Serverversion ${result.version}.'
            : result.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _serverConnectionMessage = 'Verbindungstest fehlgeschlagen.';
      });
    } finally {
      if (mounted) setState(() => _testingServerConnection = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);

    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(_textScaleFactor)),
      child: Theme(
        data: baseTheme.copyWith(
          textTheme: baseTheme.textTheme.apply(fontFamily: _fontFamily),
          primaryTextTheme: baseTheme.primaryTextTheme.apply(
            fontFamily: _fontFamily,
          ),
        ),
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Einstellungen'),
            actions: [
              TextButton(
                onPressed: _saveSettings,
                child: Text(
                  'Speichern',
                  style: TextStyle(
                    color: _hasChanges ? const Color(0xFFFFB74D) : null,
                    fontWeight:
                        _hasChanges ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              const Text(
                'Design',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text(
                'Schriftart',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('Schriftart:'),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _fontFamily,
                      items: AppSettings.availableFonts
                          .map(
                            (font) => DropdownMenuItem<String>(
                              value: font,
                              child: Text(font),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() => _fontFamily = value);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Schriftgröße: ${(_textScaleFactor * 100).round()} %',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Slider(
                value: _textScaleFactor,
                min: 0.5,
                max: 1.6,
                divisions: 22,
                label: '${(_textScaleFactor * 100).round()}%',
                onChanged: (value) {
                  setState(() => _textScaleFactor = value);
                },
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _useLightTheme ? 'Dunkles Design' : 'Helles Design',
                ),
                subtitle: const Text(
                  'Zwischen hellem und dunklem Design wechseln.',
                ),
                value: _useLightTheme,
                onChanged: (value) => setState(() => _useLightTheme = value),
              ),
              const SizedBox(height: 12),
              const Text(
                'Akzentfarbe',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              DropdownButton<int>(
                isExpanded: true,
                value: _accentColorValue,
                items: [
                  for (var i = 0; i < AppPalette.accentColors.length; i++)
                    DropdownMenuItem<int>(
                      value: AppPalette.accentColors[i].toARGB32(),
                      child: Row(
                        children: [
                          Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: AppPalette.accentColors[i],
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(AppPalette.accentNames[i]),
                        ],
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _accentColorValue = value);
                  }
                },
              ),
              const SizedBox(height: 12),
              const Text(
                'Highlight-Farbe',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              DropdownButton<int>(
                isExpanded: true,
                value: _highlightColorValue,
                items: [
                  for (var i = 0; i < AppPalette.accentColors.length; i++)
                    DropdownMenuItem<int>(
                      value: AppPalette.accentColors[i].toARGB32(),
                      child: Row(
                        children: [
                          Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: AppPalette.accentColors[i],
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(AppPalette.accentNames[i]),
                        ],
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _highlightColorValue = value);
                  }
                },
              ),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text(
                        'Vorschau',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'So sehen Texte in der App mit den aktuellen '
                        'Einstellungen aus.',
                      ),
                    ],
                  ),
                ),
              ),
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) ...[
                const Divider(height: 32),
                const Text(
                  'Update',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  key: const ValueKey('preview-updates-checkbox'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Preview'),
                  value: _preview,
                  onChanged: (value) =>
                      setState(() => _preview = value ?? false),
                ),
              ],
              const Divider(height: 32),
              const Text(
                'Cloud',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              if (widget.database != null) ...[
                OutlinedButton.icon(
                  icon: const Icon(Icons.cloud_outlined),
                  label: const Text('Teams teilen und abonnieren'),
                  onPressed: () async {
                    if (_hasChanges) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text(
                            'Bitte die geänderten Einstellungen zuerst speichern.'),
                      ));
                      return;
                    }
                    await Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) =>
                          TeamSharingPage(database: widget.database!),
                    ));
                  },
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const ValueKey('server-url-input'),
                controller: _serverUrlController,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'HTTPS-Adresse',
                  hintText: 'https://server.example',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) =>
                    setState(() => _serverConnectionMessage = null),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('server-pin-input'),
                controller: _serverPinController,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Server-PIN',
                  border: const OutlineInputBorder(),
                  suffixIcon: _serverPinController.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Server-PIN entfernen',
                          onPressed: () => setState(() {
                            _serverPinController.clear();
                            _removeServerPin = true;
                          }),
                          icon: const Icon(Icons.delete_outline),
                        ),
                ),
                onChanged: (_) => setState(() {
                  _removeServerPin = false;
                  _serverConnectionMessage = null;
                }),
              ),
              if (_serverCredentialError != null) ...[
                const SizedBox(height: 6),
                Text(
                  _serverCredentialError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Unsicheren Zertifikaten vertrauen'),
                subtitle: const Text(
                  'Nur aktivieren, wenn der Fingerprint des Serverzertifikats separat geprüft wurde.',
                ),
                value: _allowUntrustedServerCertificate,
                onChanged: (value) => setState(() {
                  _allowUntrustedServerCertificate = value;
                  _serverConnectionMessage = null;
                }),
              ),
              OutlinedButton.icon(
                key: const ValueKey('test-server-connection'),
                onPressed:
                    _testingServerConnection ? null : _testServerConnection,
                icon: _testingServerConnection
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_tethering),
                label: const Text('Verbindung testen'),
              ),
              if (_serverConnectionMessage != null) ...[
                const SizedBox(height: 6),
                Text(_serverConnectionMessage!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
