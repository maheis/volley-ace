import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show compute, defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:image/image.dart' as image;
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:zxing2/qrcode.dart' as zxing;

import '../settings/server_connection_client.dart';

typedef TeamQrReader =
    Future<String?> Function(BuildContext context, bool fromImage);

class TeamReadAccess {
  const TeamReadAccess({required this.id, required this.pin});
  final String id;
  final String pin;

  static TeamReadAccess parse(String encoded, {required String serverUrl}) {
    if (encoded.length > 4096) {
      throw const FormatException(
        'Der QR-Code enthält keinen gültigen Team-Lesezugang.',
      );
    }
    final decoded = jsonDecode(encoded);
    if (decoded is! Map ||
        decoded['type'] != 'volleyace-team-access' ||
        decoded['version'] != 1 ||
        decoded['id'] is! String ||
        decoded['readPin'] is! String ||
        decoded.containsKey('writeKey') ||
        decoded['server'] is! String ||
        !RegExp(
          r'^(?:[a-f0-9]{16}|[a-f0-9]{32})$',
        ).hasMatch(decoded['id'] as String) ||
        !RegExp(r'^[0-9]{8}$').hasMatch(decoded['readPin'] as String)) {
      throw const FormatException(
        'Der QR-Code enthält keinen gültigen Team-Lesezugang.',
      );
    }
    if (ServerConnectionClient.originFor(decoded['server'] as String) !=
        ServerConnectionClient.originFor(serverUrl)) {
      throw const FormatException(
        'Der QR-Code gehört zu einem anderen Server. Bitte zuerst die passende Serververbindung einstellen.',
      );
    }
    return TeamReadAccess(
      id: decoded['id'] as String,
      pin: decoded['readPin'] as String,
    );
  }
}

class TeamQrInput {
  static bool get supportsCamera =>
      !kIsWeb &&
      [
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.linux,
        TargetPlatform.macOS,
      ].contains(defaultTargetPlatform);

  static Future<String?> read(BuildContext context, bool fromImage) async {
    if (!fromImage && supportsCamera) {
      if (defaultTargetPlatform == TargetPlatform.linux) {
        return Navigator.of(context).push<String>(
          MaterialPageRoute(builder: (_) => const _LinuxTeamQrCameraPage()),
        );
      }
      return Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const _TeamQrCameraPage()),
      );
    }
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty) return null;
    if (await files.single.length() > 10 * 1024 * 1024) {
      throw const FormatException(
        'Das QR-Bild darf höchstens 10 MiB groß sein.',
      );
    }
    final bytes = await files.single.readAsBytes();
    return Isolate.run(() => decodeImage(bytes));
  }

  static String decodeImage(Uint8List bytes) {
    if (bytes.length > 10 * 1024 * 1024) {
      throw const FormatException(
        'Das QR-Bild darf höchstens 10 MiB groß sein.',
      );
    }
    try {
      final decoder = image.findDecoderForData(bytes);
      final info = decoder?.startDecode(bytes);
      if (info == null ||
          info.width <= 0 ||
          info.height <= 0 ||
          info.width * info.height > 16000000) {
        throw const FormatException(
          'Das Bildformat oder die Bildgröße wird nicht unterstützt.',
        );
      }
      var frame = decoder!.decodeFrame(0);
      if (frame == null) {
        throw const FormatException('Das Bild konnte nicht gelesen werden.');
      }
      if (frame.width > 2000 || frame.height > 2000) {
        frame = image.copyResize(
          frame,
          width: frame.width >= frame.height ? 2000 : null,
          height: frame.height > frame.width ? 2000 : null,
        );
      }
      final rgba = frame.getBytes(order: image.ChannelOrder.rgba);
      final pixels = Int32List(frame.width * frame.height);
      for (var index = 0; index < pixels.length; index++) {
        final offset = index * 4;
        pixels[index] =
            (rgba[offset] << 16) | (rgba[offset + 1] << 8) | rgba[offset + 2];
      }
      final source = zxing.RGBLuminanceSource(
        frame.width,
        frame.height,
        pixels,
      );
      final hints = zxing.DecodeHints()..put(zxing.DecodeHintType.tryHarder);
      return zxing.QRCodeReader()
          .decode(
            zxing.BinaryBitmap(zxing.HybridBinarizer(source)),
            hints: hints,
          )
          .text;
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException(
        'Im Bild wurde kein lesbarer QR-Code gefunden.',
      );
    }
  }

  static String decodeLuminance(
    Uint8List bytes,
    int width,
    int height,
    int bytesPerRow,
  ) {
    if (width <= 0 ||
        height <= 0 ||
        width * height > 16000000 ||
        bytesPerRow < width ||
        bytes.length < bytesPerRow * height) {
      throw const FormatException(
        'Das Kamerabildformat oder die Bildgröße wird nicht unterstützt.',
      );
    }
    final pixels = Int32List(width * height);
    final histogram = List<int>.filled(256, 0);
    for (var y = 0; y < height; y++) {
      final rowOffset = y * bytesPerRow;
      final pixelRowOffset = y * width;
      for (var x = 0; x < width; x++) {
        final value = bytes[rowOffset + x];
        pixels[pixelRowOffset + x] = (value << 16) | (value << 8) | value;
        histogram[value]++;
      }
    }
    String decode() {
      final source = zxing.RGBLuminanceSource(width, height, pixels);
      final hints = zxing.DecodeHints()..put(zxing.DecodeHintType.tryHarder);
      return zxing.QRCodeReader()
          .decode(
            zxing.BinaryBitmap(zxing.HybridBinarizer(source)),
            hints: hints,
          )
          .text;
    }

    try {
      return decode();
    } on zxing.ReaderException {
      final cutoff = pixels.length ~/ 100;
      var cumulative = 0;
      var low = 0;
      var high = 255;
      for (var value = 0; value < 256; value++) {
        cumulative += histogram[value];
        if (cumulative > cutoff) {
          low = value;
          break;
        }
      }
      cumulative = 0;
      for (var value = 255; value >= 0; value--) {
        cumulative += histogram[value];
        if (cumulative > cutoff) {
          high = value;
          break;
        }
      }
      if (high > low && high - low < 255) {
        for (var index = 0; index < pixels.length; index++) {
          final value = ((pixels[index] & 0xff) - low) * 255 ~/ (high - low);
          final adjusted = value.clamp(0, 255);
          pixels[index] = (adjusted << 16) | (adjusted << 8) | adjusted;
        }
        try {
          return decode();
        } on zxing.ReaderException {
          throw const FormatException('Kein lesbarer QR-Code im Kamerabild.');
        }
      }
      throw const FormatException('Kein lesbarer QR-Code im Kamerabild.');
    }
  }
}

String _decodeCameraLuminance((Uint8List, int, int) frame) =>
    TeamQrInput.decodeLuminance(frame.$1, frame.$2, frame.$3, frame.$2);

class _LinuxTeamQrCameraPage extends StatefulWidget {
  const _LinuxTeamQrCameraPage();

  @override
  State<_LinuxTeamQrCameraPage> createState() => _LinuxTeamQrCameraPageState();
}

class _LinuxTeamQrCameraPageState extends State<_LinuxTeamQrCameraPage> {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _selectedCamera = 0;
  int _cameraGeneration = 0;
  String? _error;
  bool _starting = true;
  bool _completed = false;
  bool _decoding = false;
  DateTime _lastScan = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    unawaited(_loadCameras());
  }

  Future<void> _loadCameras() async {
    try {
      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        throw StateError('Keine Kamera gefunden.');
      }
      _cameras = cameras;
      await _openCamera(0);
    } catch (error) {
      if (mounted) {
        setState(() {
          _starting = false;
          _error = error is StateError
              ? error.message
              : 'Kameras konnten nicht ermittelt werden. Bitte den Kamerazugriff prüfen.';
        });
      }
    }
  }

  Future<void> _closeCamera(CameraController controller) async {
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } finally {
      await controller.dispose();
    }
  }

  Future<void> _openCamera(int index) async {
    final oldController = _controller;
    final generation = ++_cameraGeneration;
    setState(() {
      _selectedCamera = index;
      _controller = null;
      _starting = true;
      _error = null;
    });
    CameraController? controller;
    Object? failure;
    StackTrace? failureStack;
    try {
      if (oldController != null) await _closeCamera(oldController);
      if (!mounted) return;
      final nextController = CameraController(
        _cameras[index],
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      controller = nextController;
      await nextController.initialize();
      if (!mounted) return;
      await nextController.startImageStream(
        (frame) => _scanFrame(frame, generation),
      );
      if (!mounted) return;
      _controller = nextController;
      controller = null;
    } catch (error, stack) {
      failure = error;
      failureStack = stack;
    } finally {
      if (controller != null) {
        try {
          await _closeCamera(controller);
        } catch (error, stack) {
          if (failure == null) {
            failure = error;
            failureStack = stack;
          } else {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stack,
                context: ErrorDescription('beim Schließen der Kamera'),
              ),
            );
          }
        }
      }
      if (mounted) {
        setState(() {
          _starting = false;
          if (failure != null) {
            _error =
                'Kamerazugriff nicht möglich. GStreamer und die Kameraberechtigung prüfen oder den QR-Code als Bild einlesen.';
          }
        });
      } else if (failure != null) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: failure,
            stack: failureStack,
            context: ErrorDescription('beim Wechseln der Kamera'),
          ),
        );
      }
    }
  }

  Future<void> _scanFrame(CameraImage frame, int generation) async {
    final now = DateTime.now();
    if (_completed ||
        _starting ||
        generation != _cameraGeneration ||
        _decoding ||
        now.difference(_lastScan) < const Duration(milliseconds: 350) ||
        frame.format.group != ImageFormatGroup.yuv420 ||
        frame.planes.isEmpty) {
      return;
    }
    _lastScan = now;
    _decoding = true;
    try {
      final width = frame.width;
      final height = frame.height;
      final plane = frame.planes.first;
      final luminance = Uint8List(width * height);
      for (var y = 0; y < height; y++) {
        final rowOffset = y * plane.bytesPerRow;
        final pixelRowOffset = y * width;
        luminance.setRange(
          pixelRowOffset,
          pixelRowOffset + width,
          plane.bytes,
          rowOffset,
        );
      }
      final encoded = await compute(_decodeCameraLuminance, (
        luminance,
        width,
        height,
      ));
      if (mounted && !_completed && generation == _cameraGeneration) {
        _completed = true;
        Navigator.of(context).pop(encoded);
      }
    } on FormatException {
      // Most camera frames do not contain a QR code.
    } catch (error) {
      if (mounted && !_completed && generation == _cameraGeneration) {
        setState(() {
          _error =
              'QR-Code konnte nicht aus dem Kamerabild gelesen werden: $error';
        });
      }
    } finally {
      _decoding = false;
    }
  }

  @override
  void dispose() {
    _cameraGeneration++;
    final controller = _controller;
    if (controller != null) {
      unawaited(
        _closeCamera(controller).catchError((Object error, StackTrace stack) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              context: ErrorDescription('beim Schließen der Kamera'),
            ),
          );
        }),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Team-QR-Code scannen'),
        actions: [
          if (_cameras.length > 1)
            PopupMenuButton<int>(
              tooltip: 'Kamera wechseln',
              enabled: !_starting,
              icon: const Icon(Icons.cameraswitch),
              onSelected: (index) {
                if (index != _selectedCamera || _error != null) {
                  unawaited(_openCamera(index));
                }
              },
              itemBuilder: (_) => [
                for (var index = 0; index < _cameras.length; index++)
                  CheckedPopupMenuItem<int>(
                    value: index,
                    checked: index == _selectedCamera && _controller != null,
                    child: Text('${index + 1}. ${_cameras[index].name}'),
                  ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
                  )
                : _starting || controller == null
                ? const Center(child: CircularProgressIndicator())
                : CameraPreview(controller),
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'QR-Code vor die Kamera halten und Spiegelungen vermeiden',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _TeamQrCameraPage extends StatefulWidget {
  const _TeamQrCameraPage();

  @override
  State<_TeamQrCameraPage> createState() => _TeamQrCameraPageState();
}

class _TeamQrCameraPageState extends State<_TeamQrCameraPage> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _completed = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Team-QR-Code scannen'),
      actions: [
        IconButton(
          tooltip: 'Kameralicht umschalten',
          onPressed: () => _controller.toggleTorch(),
          icon: const Icon(Icons.flash_on),
        ),
      ],
    ),
    body: MobileScanner(
      controller: _controller,
      onDetect: (capture) {
        if (_completed || !mounted) return;
        final values = capture.barcodes
            .map((barcode) => barcode.rawValue)
            .whereType<String>();
        if (values.isEmpty) return;
        _completed = true;
        Navigator.of(context).pop(values.first);
      },
      errorBuilder: (context, error) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Kamerazugriff nicht möglich. Berechtigung prüfen oder den QR-Code als Bild einlesen.',
          ),
        ),
      ),
    ),
  );
}
