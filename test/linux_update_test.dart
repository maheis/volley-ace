import 'dart:io';
import 'dart:async';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:volleyace/src/settings/settings_repository.dart';
import 'package:volleyace/src/updates/linux_update_service.dart';
import 'package:volleyace/src/updates/linux_update_gate.dart';

Map<String, dynamic> release(String version, {bool preview = false}) => {
      'tag_name': 'v$version',
      'prerelease': preview,
      'assets': [
        {
          'name': 'volleyace-linux.tar.gz',
          'browser_download_url':
              'https://github.com/maheis/volley-ace/releases/download/v$version/volleyace-linux.tar.gz',
          'digest': 'sha256:${List.filled(64, 'a').join()}',
          'size': 100,
        },
      ],
    };

class _FakeUpdateService extends LinuxUpdateService {
  LinuxRelease? available = LinuxUpdateService.selectRelease(
    [release('0.7.0')],
    currentVersion: '0.6.1',
    preview: false,
  );
  bool? requestedPreview;
  int checks = 0;
  int installs = 0;
  bool failCheck = false;
  bool failInstall = false;
  Completer<void>? installation;

  @override
  Future<LinuxRelease?> check({required bool preview}) async {
    checks++;
    requestedPreview = preview;
    if (failCheck) throw const SocketException('offline');
    return available;
  }

  @override
  Future<void> install(
    LinuxRelease release, {
    required void Function(String message, double? progress) onProgress,
  }) async {
    installs++;
    onProgress('Testdownload', 0.5);
    if (failInstall) throw const LinuxUpdateException('Testfehler');
    if (installation != null) await installation!.future;
  }
}

void main() {
  group('startup dialog', () {
    Widget app(_FakeUpdateService service,
            {bool enabled = true, bool preview = false}) =>
        MaterialApp(
            home: LinuxUpdateGate(
          enabled: enabled,
          preview: preview,
          service: service,
          child: const Scaffold(body: Text('VolleyAce-Test')),
        ));

    testWidgets('disabled startup does not query GitHub', (tester) async {
      final service = _FakeUpdateService();
      await tester.pumpWidget(app(service, enabled: false));
      await tester.pumpAndSettle();
      expect(service.checks, 0);
    });

    testWidgets('declining does not install and rebuild does not check twice',
        (tester) async {
      final service = _FakeUpdateService();
      await tester.pumpWidget(app(service, preview: true));
      await tester.pumpAndSettle();
      expect(service.requestedPreview, isTrue);
      expect(find.text('Update verfügbar'), findsOneWidget);
      await tester.tap(find.text('Später'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(service, preview: false));
      await tester.pumpAndSettle();
      expect(service.checks, 1);
      expect(service.installs, 0);
    });

    testWidgets('progress is modal and successful install offers restart',
        (tester) async {
      final service = _FakeUpdateService()..installation = Completer<void>();
      await tester.pumpWidget(app(service));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aktualisieren'));
      await tester.pumpAndSettle();
      expect(service.installs, 1);
      expect(find.text('Testdownload'), findsOneWidget);
      expect(
          tester
              .widget<LinearProgressIndicator>(
                  find.byType(LinearProgressIndicator))
              .value,
          0.5);
      service.installation!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Update installiert'), findsOneWidget);
      await tester.tap(find.text('Später'));
      await tester.pumpAndSettle();
      expect(find.text('VolleyAce-Test'), findsOneWidget);
    });

    testWidgets('install failure shows an error', (tester) async {
      final service = _FakeUpdateService()..failInstall = true;
      await tester.pumpWidget(app(service));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aktualisieren'));
      await tester.pumpAndSettle();
      expect(find.text('Update nicht installiert'), findsOneWidget);
      expect(find.text('Testfehler'), findsOneWidget);
      await tester.tap(find.text('Schließen'));
      await tester.pumpAndSettle();
      expect(find.text('VolleyAce-Test'), findsOneWidget);
    });

    testWidgets('offline checks do not block app startup', (tester) async {
      final service = _FakeUpdateService()..failCheck = true;
      await tester.pumpWidget(app(service));
      await tester.pumpAndSettle();
      expect(find.text('VolleyAce-Test'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  test('stable channel excludes previews and compares semantic versions', () {
    final selected = LinuxUpdateService.selectRelease([
      release('0.9.0'),
      release('0.10.0'),
      release('0.11.0-beta.1', preview: true),
    ], currentVersion: '0.6.1+601', preview: false);
    expect(selected?.version.toString(), '0.10.0');
  });

  test('preview channel includes newer prereleases', () {
    final selected = LinuxUpdateService.selectRelease([
      release('0.10.0'),
      release('0.11.0-beta.1', preview: true),
    ], currentVersion: '0.6.1', preview: true);
    expect(selected?.version.toString(), '0.11.0-beta.1');
    expect(selected?.preview, isTrue);
  });

  test('semver prerelease is excluded even without GitHub prerelease flag', () {
    expect(
      LinuxUpdateService.selectRelease([release('0.11.0-beta.1')],
          currentVersion: '0.6.1', preview: false),
      isNull,
    );
  });

  test('same versions, older versions and drafts are ignored', () {
    expect(
      LinuxUpdateService.selectRelease([
        release('0.6.0'),
        release('0.6.1'),
        {...release('0.7.0'), 'draft': true},
        {'tag_name': 'not-a-version'},
      ], currentVersion: '0.6.1', preview: true),
      isNull,
    );
  });

  test('stable release supersedes installed preview without downgrading', () {
    expect(
      LinuxUpdateService.selectRelease([release('0.7.0')],
              currentVersion: '0.7.0-beta.1', preview: false)
          ?.version
          .toString(),
      '0.7.0',
    );
    expect(
      LinuxUpdateService.selectRelease([release('0.6.1')],
          currentVersion: '0.7.0-beta.1', preview: false),
      isNull,
    );
  });

  test('missing checksum or Linux asset is ignored', () {
    final missingDigest = release('0.7.0');
    (missingDigest['assets'] as List).first.remove('digest');
    expect(
      LinuxUpdateService.selectRelease([
        missingDigest,
        {...release('0.8.0'), 'assets': []},
      ], currentVersion: '0.6.1', preview: false),
      isNull,
    );
  });

  test('download URLs outside the repository and oversized assets are ignored',
      () {
    for (final modification in [
      {'browser_download_url': 'https://example.com/volleyace-linux.tar.gz'},
      {
        'browser_download_url':
            'https://github.com/other/project/releases/download/v1/test'
      },
      {'size': LinuxUpdateService.maxDownloadBytes + 1},
    ]) {
      final candidate = release('0.7.0');
      (candidate['assets'] as List).first.addAll(modification);
      expect(
        LinuxUpdateService.selectRelease([candidate],
            currentVersion: '0.6.1', preview: false),
        isNull,
      );
    }
  });

  test('preview defaults to false and persists through save and migration',
      () async {
    final database =
        await databaseFactoryMemory.openDatabase('update-settings');
    addTearDown(database.close);
    final repository = SettingsRepository(database);
    final defaults = await repository.load();
    expect(defaults.preview, isFalse);
    await repository.save(defaults.copyWith(preview: true));
    expect((await repository.load()).preview, isTrue);
    await repository.save(defaults.copyWith(preview: false));
    expect((await repository.load()).preview, isFalse);
  });

  group('user-local installation', () {
    late Directory temporary;
    late Directory home;
    late Directory bundle;
    late LinuxUpdateService service;

    setUp(() async {
      temporary =
          await Directory.systemTemp.createTemp('volleyace-local-update-');
      home = await Directory('${temporary.path}/home with spaces').create();
      bundle = await Directory('${temporary.path}/bundle with spaces').create();
      await Directory('${bundle.path}/lib').create();
      await Directory('${bundle.path}/data').create();
      await File('${bundle.path}/volley_ace')
          .writeAsString('#!/bin/sh\nexit 0\n');
      service = LinuxUpdateService(environment: {'HOME': home.path});
    });
    tearDown(() => temporary.delete(recursive: true));

    Future<ProcessResult> install(
            {Map<String, String> environment = const {}}) =>
        Process.run('/bin/bash', [
          File('assets/updates/install-update.sh').absolute.path,
          bundle.path,
        ], environment: {
          'HOME': home.path,
          ...environment
        });

    test('install works in a user home without privilege tools', () async {
      final result = await install();
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(service.installationPath, '${home.path}/.local/share/volleyace');
      expect(await File('${service.installationPath}/volley_ace').exists(),
          isTrue);
      final executable =
          await Process.run('${service.installationPath}/volley_ace', []);
      expect(executable.exitCode, 0);
    });

    test('existing application is backed up without touching user data',
        () async {
      await Directory(service.installationPath).create(recursive: true);
      await File('${service.installationPath}/old-version')
          .writeAsString('old');
      final userData =
          File('${home.path}/.local/share/volleyace-data/database');
      await userData.parent.create();
      await userData.writeAsString('keep');
      final result = await install();
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final backups = await Directory('${home.path}/.local/share')
          .list()
          .where((entry) => entry.path.contains('volleyace.bak.'))
          .toList();
      expect(backups, hasLength(1));
      expect(await File('${backups.single.path}/old-version').readAsString(),
          'old');
      expect(await userData.readAsString(), 'keep');
    });

    test('incomplete package leaves the current installation unchanged',
        () async {
      await Directory(service.installationPath).create(recursive: true);
      await File('${service.installationPath}/old-version')
          .writeAsString('old');
      await Directory('${bundle.path}/lib').delete();
      final result = await install();
      expect(result.exitCode, isNot(0));
      expect(
          await File('${service.installationPath}/old-version').readAsString(),
          'old');
    });

    test('failed final replacement restores the previous installation',
        () async {
      await Directory(service.installationPath).create(recursive: true);
      await File('${service.installationPath}/old-version')
          .writeAsString('old');
      final commands = await Directory('${temporary.path}/commands').create();
      final fakeMove = File('${commands.path}/mv');
      await fakeMove.writeAsString('#!/bin/bash\n'
          'if [[ "\$2" == */.volleyace-update.* ]]; then exit 1; fi\n'
          'exec /bin/mv "\$@"\n');
      await Process.run('/bin/chmod', ['0755', fakeMove.path]);
      final result = await install(environment: {
        'PATH': '${commands.path}:${Platform.environment['PATH']}',
      });
      expect(result.exitCode, isNot(0));
      expect(
          await File('${service.installationPath}/old-version').readAsString(),
          'old');
    });

    test('symlink installation is refused without modifying its target',
        () async {
      final original = await Directory('${temporary.path}/original').create();
      await File('${original.path}/old-version').writeAsString('old');
      await Directory(service.installationPath).parent.create(recursive: true);
      await Link(service.installationPath).create(original.path);
      final result = await install();
      expect(result.exitCode, isNot(0));
      expect(await File('${original.path}/old-version').readAsString(), 'old');
    });
  }, skip: !Platform.isLinux);

  group('archive extraction', () {
    late Directory temporary;
    late Directory destination;

    setUp(() async {
      temporary =
          await Directory.systemTemp.createTemp('volleyace-update-test-');
      destination = await Directory('${temporary.path}/bundle').create();
    });
    tearDown(() => temporary.delete(recursive: true));

    Future<void> extract(List<ArchiveFile> entries) async {
      final archive = Archive();
      for (final entry in entries) {
        archive.add(entry);
      }
      final path = '${temporary.path}/update.tar.gz';
      await File(path).writeAsBytes(gzip.encode(TarEncoder().encode(archive)));
      await LinuxUpdateService.extractBundle(path, destination.path);
    }

    test('valid x64 bundle is extracted', () async {
      final binary = List<int>.filled(20, 0);
      binary.setRange(0, 6, [0x7f, 0x45, 0x4c, 0x46, 2, 1]);
      binary[18] = 0x3e;
      await extract([
        ArchiveFile.bytes('./volley_ace', binary),
        ArchiveFile.string('./lib/libapp.so', 'test'),
        ArchiveFile.string('./data/test', 'test'),
      ]);
      expect(
          await File('${destination.path}/volley_ace').readAsBytes(), binary);
    });

    test('download size and SHA-256 must both match', () async {
      final file = File('${temporary.path}/download');
      await file.writeAsBytes([1, 2, 3]);
      final valid = LinuxRelease(
        version: LinuxUpdateService.selectRelease([release('0.7.0')],
                currentVersion: '0.6.1', preview: false)!
            .version,
        downloadUrl: Uri.parse('https://github.com'),
        digest: sha256.convert([1, 2, 3]).toString(),
        size: 3,
        preview: false,
      );
      await LinuxUpdateService.verifyDownload(file, valid);
      await file.writeAsBytes([1, 2, 4]);
      await expectLater(LinuxUpdateService.verifyDownload(file, valid),
          throwsA(isA<LinuxUpdateException>()));
      await file.writeAsBytes([1, 2]);
      await expectLater(LinuxUpdateService.verifyDownload(file, valid),
          throwsA(isA<LinuxUpdateException>()));
    });

    test('parent traversal is rejected without creating escaped files',
        () async {
      await expectLater(
        extract([ArchiveFile.string('../escape', 'test')]),
        throwsA(isA<LinuxUpdateException>()),
      );
      expect(await File('${temporary.path}/escape').exists(), isFalse);
    });

    test('absolute paths are rejected', () async {
      await expectLater(
        extract([ArchiveFile.string('/etc/escape', 'test')]),
        throwsA(isA<LinuxUpdateException>()),
      );
    });

    test('symbolic links are rejected', () async {
      await expectLater(
        extract([ArchiveFile.symlink('lib/escape', '/etc')]),
        throwsA(isA<LinuxUpdateException>()),
      );
    });

    test('incomplete bundle is rejected', () async {
      await expectLater(
        extract([ArchiveFile.string('README.md', 'test')]),
        throwsA(isA<LinuxUpdateException>()),
      );
    });

    test('non-ELF executable is rejected', () async {
      await expectLater(
        extract([
          ArchiveFile.string('volley_ace', 'not an executable'),
          ArchiveFile.directory('lib'),
          ArchiveFile.directory('data'),
        ]),
        throwsA(isA<LinuxUpdateException>()),
      );
    });
  });
}
