import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart' show CameraPreview;
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:volleyace/src/sharing/team_qr_input.dart';

class FakeCamera extends CameraPlatform {
  FakeCamera({this.cameraCount = 1});

  final int cameraCount;
  final events = <String>[];
  String? failCamera;
  Completer<void>? initializeGate;
  int nextId = 0;
  final resolutions = <ResolutionPreset?>[];
  final frames = StreamController<CameraImageData>.broadcast();

  @override
  Future<List<CameraDescription>> availableCameras() async => [
    for (var index = 1; index <= cameraCount; index++)
      CameraDescription(
        name: 'Test camera $index',
        lensDirection: CameraLensDirection.external,
        sensorOrientation: 0,
      ),
  ];

  @override
  Future<int> createCamera(
    CameraDescription cameraDescription,
    ResolutionPreset? resolutionPreset, {
    bool enableAudio = false,
  }) async {
    events.add('open ${cameraDescription.name}');
    resolutions.add(resolutionPreset);
    if (cameraDescription.name == failCamera) {
      throw CameraException('camera_failed', 'Kamera nicht verfügbar');
    }
    return ++nextId;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    await initializeGate?.future;
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        CameraInitializedEvent(
          cameraId,
          640,
          640,
          ExposureMode.auto,
          false,
          FocusMode.auto,
          false,
        ),
      );

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) => Stream.multi((_) {});

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();

  @override
  bool supportsImageStreaming() => true;

  @override
  Stream<CameraImageData> onStreamedFrameAvailable(
    int cameraId, {
    CameraImageStreamOptions? options,
  }) => frames.stream;

  @override
  Widget buildPreview(int cameraId) => const SizedBox.expand();

  @override
  Future<void> dispose(int cameraId) async {
    events.add('close $cameraId');
  }
}

void main() {
  testWidgets('Linux camera processes frames in an isolate', (tester) async {
    final oldPlatform = CameraPlatform.instance;
    final camera = FakeCamera(cameraCount: 2);
    CameraPlatform.instance = camera;
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() async {
      CameraPlatform.instance = oldPlatform;
      debugDefaultTargetPlatformOverride = null;
      await camera.frames.close();
    });

    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await TeamQrInput.read(context, false);
              },
              child: const Text('Open scanner'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open scanner'));
    await tester.pumpAndSettle();
    expect(find.textContaining('QR-Code vor die Kamera halten'), findsOneWidget);
    expect(camera.resolutions, [ResolutionPreset.high]);
    await tester.tap(find.byTooltip('Kamera wechseln'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckedPopupMenuItem<int>).last);
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(camera.events, [
      'open Test camera 1',
      'close 1',
      'open Test camera 2',
    ]);
    expect(camera.resolutions.last, ResolutionPreset.high);

    final rendered = (await tester.runAsync(
      () => QrPainter(
        data: 'camera-test',
        version: QrVersions.auto,
      ).toImageData(512),
    ))!;
    final qrImage = image.decodePng(rendered.buffer.asUint8List())!;
    final canvas = image.Image(width: 640, height: 640);
    image.fill(canvas, color: image.ColorRgb8(255, 255, 255));
    image.compositeImage(canvas, qrImage, dstX: 64, dstY: 64);
    final luminance = Uint8List(640 * 640);
    for (var y = 0; y < 640; y++) {
      for (var x = 0; x < 640; x++) {
        luminance[y * 640 + x] = canvas.getPixel(x, y).r.toInt();
      }
    }

    camera.frames.add(
      CameraImageData(
        format: const CameraImageFormat(ImageFormatGroup.yuv420, raw: 0),
        planes: [CameraImagePlane(bytes: luminance, bytesPerRow: 640)],
        width: 640,
        height: 640,
      ),
    );
    await tester.pump();
    for (var i = 0; i < 50 && result == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(result, 'camera-test');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  });

  testWidgets('Linux camera can be changed and recovers after failure', (
    tester,
  ) async {
    final oldPlatform = CameraPlatform.instance;
    final camera = FakeCamera(cameraCount: 2);
    CameraPlatform.instance = camera;
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() async {
      CameraPlatform.instance = oldPlatform;
      debugDefaultTargetPlatformOverride = null;
      await camera.frames.close();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => TeamQrInput.read(context, false),
              child: const Text('Open scanner'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open scanner'));
    await tester.pumpAndSettle();
    expect(camera.events, ['open Test camera 1']);

    await tester.tap(find.byTooltip('Kamera wechseln'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckedPopupMenuItem<int>).last);
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(camera.events, [
      'open Test camera 1',
      'close 1',
      'open Test camera 2',
    ]);

    camera.failCamera = 'Test camera 1';
    await tester.tap(find.byTooltip('Kamera wechseln'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckedPopupMenuItem<int>).first);
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Kamerazugriff nicht möglich'), findsOneWidget);
    expect(camera.events, [
      'open Test camera 1',
      'close 1',
      'open Test camera 2',
      'close 2',
      'open Test camera 1',
      'close -1',
    ]);

    camera.failCamera = null;
    await tester.tap(find.byTooltip('Kamera wechseln'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckedPopupMenuItem<int>).first);
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Kamerazugriff nicht möglich'), findsNothing);
    expect(camera.events.last, 'open Test camera 1');
    expect(find.byType(CameraPreview), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 10 && camera.events.last != 'close 3'; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(camera.events.last, 'close 3');
  });

  testWidgets('closing the scanner during initialization releases the camera', (
    tester,
  ) async {
    final oldPlatform = CameraPlatform.instance;
    final camera = FakeCamera()..initializeGate = Completer<void>();
    CameraPlatform.instance = camera;
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() async {
      CameraPlatform.instance = oldPlatform;
      debugDefaultTargetPlatformOverride = null;
      await camera.frames.close();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => TeamQrInput.read(context, false),
              child: const Text('Open scanner'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open scanner'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(camera.events, ['open Test camera 1']);
    expect(find.byTooltip('Kamera wechseln'), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    camera.initializeGate!.complete();
    await tester.pump();
    await tester.pump();
    expect(camera.events, ['open Test camera 1', 'close 1']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
