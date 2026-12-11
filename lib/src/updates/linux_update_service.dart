import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pub_semver/pub_semver.dart';

class LinuxRelease {
  const LinuxRelease({
    required this.version,
    required this.downloadUrl,
    required this.digest,
    required this.size,
    required this.preview,
  });

  final Version version;
  final Uri downloadUrl;
  final String digest;
  final int size;
  final bool preview;
}

class LinuxUpdateException implements Exception {
  const LinuxUpdateException(this.message);
  final String message;

  @override
  String toString() => message;
}

class LinuxUpdateService {
  static const repository = 'maheis/volley-ace';
  static const maxDownloadBytes = 512 * 1024 * 1024;
  static const maxExtractedBytes = 2 * 1024 * 1024 * 1024;

  static LinuxRelease? selectRelease(
    List<dynamic> releases, {
    required String currentVersion,
    required bool preview,
  }) {
    final current = Version.parse(currentVersion.split('+').first);
    LinuxRelease? selected;
    for (final value in releases) {
      if (value is! Map || value['draft'] == true) continue;
      final tag = value['tag_name'];
      if (tag is! String) continue;
      late final Version version;
      try {
        version = Version.parse(
            tag.replaceFirst(RegExp(r'^[vV]'), '').split('+').first);
      } on FormatException {
        continue;
      }
      final isPreview = value['prerelease'] == true || version.isPreRelease;
      if ((!preview && isPreview) || version <= current) continue;
      if (selected != null && version <= selected.version) continue;
      final assets = value['assets'];
      if (assets is! List) continue;
      for (final asset in assets) {
        if (asset is! Map || asset['name'] != 'volleyace-linux.tar.gz') {
          continue;
        }
        final url = Uri.tryParse('${asset['browser_download_url']}');
        final digest = asset['digest'];
        final size = asset['size'];
        if (url == null ||
            url.scheme != 'https' ||
            url.host != 'github.com' ||
            !url.path.startsWith('/$repository/releases/download/') ||
            url.userInfo.isNotEmpty ||
            url.hasPort ||
            digest is! String ||
            !RegExp(r'^sha256:[a-fA-F0-9]{64}$').hasMatch(digest) ||
            size is! int ||
            size <= 0 ||
            size > maxDownloadBytes) {
          continue;
        }
        selected = LinuxRelease(
          version: version,
          downloadUrl: url,
          digest: digest.substring(7).toLowerCase(),
          size: size,
          preview: isPreview,
        );
      }
    }
    return selected;
  }

  Future<LinuxRelease?> check({required bool preview}) async {
    if (!Platform.isLinux) return null;
    final architecture = await Process.run('/usr/bin/uname', ['-m']);
    if (architecture.exitCode != 0 ||
        '${architecture.stdout}'.trim() != 'x86_64') {
      return null;
    }
    final info = await PackageInfo.fromPlatform();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final releases = <dynamic>[];
      for (var page = 1; page <= 10; page++) {
        final request = await client.getUrl(Uri.https(
            'api.github.com',
            '/repos/$repository/releases',
            {'per_page': '100', 'page': '$page'}));
        request.headers
            .set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
        request.headers
            .set(HttpHeaders.userAgentHeader, 'VolleyAce/${info.version}');
        request.headers.set('X-GitHub-Api-Version', '2022-11-28');
        final response =
            await request.close().timeout(const Duration(seconds: 15));
        if (response.statusCode != HttpStatus.ok) {
          throw const LinuxUpdateException(
              'GitHub-Updateprüfung nicht verfügbar.');
        }
        final bytes = <int>[];
        await for (final chunk
            in response.timeout(const Duration(seconds: 15))) {
          bytes.addAll(chunk);
          if (bytes.length > 5 * 1024 * 1024) {
            throw const LinuxUpdateException('GitHub-Antwort ist zu groß.');
          }
        }
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! List) throw const FormatException('Expected releases');
        releases.addAll(decoded);
        if (decoded.length < 100) break;
      }
      return selectRelease(releases,
          currentVersion: info.version, preview: preview);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> install(
    LinuxRelease release, {
    required void Function(String message, double? progress) onProgress,
  }) async {
    if (!Platform.isLinux) {
      throw const LinuxUpdateException('Nur unter Linux verfügbar.');
    }
    final zenity = await File('/usr/bin/zenity').exists();
    final kdialog = await File('/usr/bin/kdialog').exists();
    if (!await File('/usr/bin/sudo').exists() || (!zenity && !kdialog)) {
      throw const LinuxUpdateException(
        'Für die Installation werden sudo und zenity oder kdialog benötigt.',
      );
    }
    final temporaryRoot = await getTemporaryDirectory();
    final working =
        await Directory(temporaryRoot.path).createTemp('volleyace-update-');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final archiveFile = File('${working.path}/release.tar.gz');
      onProgress('Update wird heruntergeladen', 0);
      final request = await client.getUrl(release.downloadUrl);
      request.headers.set(HttpHeaders.userAgentHeader, 'VolleyAce-Updater');
      final response =
          await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode != HttpStatus.ok) {
        throw const LinuxUpdateException(
            'Update konnte nicht heruntergeladen werden.');
      }
      final output = archiveFile.openWrite();
      var received = 0;
      try {
        await for (final bytes
            in response.timeout(const Duration(seconds: 30))) {
          received += bytes.length;
          if (received > release.size || received > maxDownloadBytes) {
            throw const LinuxUpdateException(
                'Unerwartete Größe des Downloads.');
          }
          output.add(bytes);
          onProgress('Update wird heruntergeladen', received / release.size);
        }
        await output.flush();
      } finally {
        await output.close();
      }
      await verifyDownload(archiveFile, release);
      onProgress('Update wird geprüft und entpackt', null);
      final bundle = Directory('${working.path}/bundle');
      await bundle.create();
      await Isolate.run(() => extractBundle(archiveFile.path, bundle.path));
      final installer = File('${working.path}/install-update.sh');
      await installer.writeAsString(
        await rootBundle.loadString('assets/updates/install-update.sh'),
      );
      final askpass = File('${working.path}/askpass.sh');
      await askpass.writeAsString(
        '#!/bin/sh\nexec /usr/bin/${zenity ? 'zenity --password --title="VolleyAce-Update: sudo"' : 'kdialog --password "VolleyAce-Update: sudo-Passwort"'}\n',
      );
      await _run('/bin/chmod', ['0700', askpass.path]);
      onProgress('Administratorbestätigung und Installation', null);
      await _run('/usr/bin/sudo',
          ['-k', '-A', '--', '/bin/bash', installer.path, bundle.path],
          environment: {'SUDO_ASKPASS': askpass.path});
      onProgress('Starter wird aktualisiert', null);
      try {
        await _updateLaunchers();
      } catch (_) {
        throw const LinuxUpdateException(
          'Das Update wurde in /opt/volleyace installiert, aber der Starter konnte nicht '
          'aktualisiert werden. Starte /opt/volleyace/volley_ace direkt.',
        );
      }
    } finally {
      client.close(force: true);
      await working.delete(recursive: true);
    }
  }

  static Future<void> verifyDownload(File file, LinuxRelease release) async {
    if (await file.length() != release.size ||
        (await sha256.bind(file.openRead()).first).toString() !=
            release.digest) {
      throw const LinuxUpdateException(
          'Die Prüfsumme des Downloads stimmt nicht.');
    }
  }

  static Future<void> _run(String executable, List<String> arguments,
      {Map<String, String>? environment}) async {
    final result =
        await Process.run(executable, arguments, environment: environment);
    if (result.exitCode != 0) {
      throw const LinuxUpdateException(
          'Installation abgebrochen oder fehlgeschlagen. Die bisherige Version bleibt verfügbar.');
    }
  }

  static Future<void> extractBundle(
      String archivePath, String destination) async {
    final tarFile = File('$archivePath.tar');
    var expanded = 0;
    final tarOutput = tarFile.openWrite();
    try {
      await tarOutput.addStream(
          File(archivePath).openRead().transform(gzip.decoder).map((chunk) {
        expanded += chunk.length;
        if (expanded > maxExtractedBytes) {
          throw const LinuxUpdateException('Das Update-Archiv ist zu groß.');
        }
        return chunk;
      }));
    } finally {
      await tarOutput.close();
    }
    final input = InputFileStream(tarFile.path);
    try {
      final archive = TarDecoder().decodeStream(input);
      final seen = <String>{};
      for (final entry in archive) {
        final parts =
            entry.name.split('/').where((part) => part != '.').toList();
        if (entry.name.startsWith('/') ||
            parts.contains('..') ||
            entry.name.contains('\\') ||
            entry.isSymbolicLink ||
            entry.isHardLink) {
          throw const LinuxUpdateException(
              'Unsicherer Pfad oder Link im Update-Archiv.');
        }
        final name = parts.where((part) => part.isNotEmpty).join('/');
        if (name.isEmpty) continue;
        if (!seen.add(name)) {
          throw const LinuxUpdateException('Doppelter Pfad im Update-Archiv.');
        }
        final target = '$destination/$name';
        if (entry.isFile) {
          await File(target).parent.create(recursive: true);
          final output = OutputFileStream(target);
          try {
            entry.writeContent(output);
          } finally {
            await output.close();
          }
        } else {
          await Directory(target).create(recursive: true);
        }
      }
    } finally {
      await input.close();
    }
    final binary = File('$destination/volley_ace');
    if (!await binary.exists() ||
        !await Directory('$destination/lib').exists() ||
        !await Directory('$destination/data').exists()) {
      throw const LinuxUpdateException('Das Linux-Paket ist unvollständig.');
    }
    final header = await binary.open();
    try {
      final magic = await header.read(20);
      if (magic.length < 20 ||
          magic[0] != 0x7f ||
          magic[1] != 0x45 ||
          magic[2] != 0x4c ||
          magic[3] != 0x46 ||
          magic[4] != 2 ||
          magic[5] != 1 ||
          magic[18] != 0x3e ||
          magic[19] != 0) {
        throw const LinuxUpdateException(
            'Das Paket enthält kein Linux-x64-Programm.');
      }
    } finally {
      await header.close();
    }
  }

  Future<void> _updateLaunchers() async {
    final home = Platform.environment['HOME'];
    if (home == null) {
      throw const LinuxUpdateException('HOME ist nicht gesetzt.');
    }
    const launcher =
        '#!/bin/sh\ncd /opt/volleyace\nexec /opt/volleyace/volley_ace "\$@"\n';
    for (final location in ['.local/share/volleyace', '.local/opt/volleyace']) {
      final directory = Directory('$home/$location');
      if (await directory.exists()) {
        final file = File('${directory.path}/launch-volleyace.sh');
        await file.writeAsString(launcher);
        await _run('/bin/chmod', ['0755', file.path]);
      }
    }
    final dataHome = Platform.environment['XDG_DATA_HOME'];
    final apps = Directory(
        '${dataHome != null && dataHome.startsWith('/') ? dataHome : '$home/.local/share'}/applications');
    await apps.create(recursive: true);
    final desktop = File('${apps.path}/com.example.volley_ace.desktop');
    const content = '[Desktop Entry]\nType=Application\nName=Volley Ace\n'
        'Exec=/opt/volleyace/volley_ace %U\nPath=/opt/volleyace\n'
        'Icon=/opt/volleyace/data/flutter_assets/assets/icons/color_transparent_icon.png\n'
        'Terminal=false\nCategories=Game;SportsGame;\nStartupWMClass=com.example.volley_ace\n'
        'MimeType=application/vnd.volleyace;\n';
    await desktop.writeAsString(content);
    for (final name in [
      'volleyace-vace',
      'volleyace',
      'be.heister.volleyace'
    ]) {
      final previous = File('${apps.path}/$name.desktop');
      if (await previous.exists()) await previous.writeAsString(content);
    }
    var desktopDirectory = '$home/Desktop';
    try {
      final result = await Process.run('xdg-user-dir', ['DESKTOP']);
      final path = '${result.stdout}'.trim();
      if (result.exitCode == 0 && path.startsWith('/')) desktopDirectory = path;
    } on ProcessException {}
    for (final name in [
      'com.example.volley_ace',
      'volleyace',
      'be.heister.volleyace'
    ]) {
      final shortcut = File('$desktopDirectory/$name.desktop');
      if (await shortcut.exists()) await shortcut.writeAsString(content);
    }
  }
}
