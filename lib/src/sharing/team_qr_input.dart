import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:image/image.dart' as image;
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:zxing2/qrcode.dart' as zxing;

import '../settings/server_connection_client.dart';

typedef TeamQrReader = Future<String?> Function(
    BuildContext context, bool fromImage);

class TeamReadAccess {
  const TeamReadAccess({required this.id, required this.pin});
  final String id;
  final String pin;

  static TeamReadAccess parse(String encoded, {required String serverUrl}) {
    if (encoded.length > 4096) {
      throw const FormatException(
          'Der QR-Code enthält keinen gültigen Team-Lesezugang.');
    }
    final decoded = jsonDecode(encoded);
    if (decoded is! Map ||
        decoded['type'] != 'volleyace-team-access' ||
        decoded['version'] != 1 ||
        decoded['id'] is! String ||
        decoded['readPin'] is! String ||
        decoded.containsKey('writeKey') ||
        decoded['server'] is! String ||
        !RegExp(r'^(?:[a-f0-9]{16}|[a-f0-9]{32})$')
            .hasMatch(decoded['id'] as String) ||
        !RegExp(r'^[0-9]{8}$').hasMatch(decoded['readPin'] as String)) {
      throw const FormatException(
          'Der QR-Code enthält keinen gültigen Team-Lesezugang.');
    }
    if (ServerConnectionClient.originFor(decoded['server'] as String) !=
        ServerConnectionClient.originFor(serverUrl)) {
      throw const FormatException(
          'Der QR-Code gehört zu einem anderen Server. Bitte zuerst die passende Serververbindung einstellen.');
    }
    return TeamReadAccess(
        id: decoded['id'] as String, pin: decoded['readPin'] as String);
  }
}

class TeamQrInput {
  static bool get supportsCamera =>
      !kIsWeb &&
      [TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS]
          .contains(defaultTargetPlatform);

  static Future<String?> read(BuildContext context, bool fromImage) async {
    if (!fromImage && supportsCamera) {
      return Navigator.of(context).push<String>(MaterialPageRoute(
        builder: (_) => const _TeamQrCameraPage(),
      ));
    }
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty) return null;
    if (await files.single.length() > 10 * 1024 * 1024) {
      throw const FormatException(
          'Das QR-Bild darf höchstens 10 MiB groß sein.');
    }
    final bytes = await files.single.readAsBytes();
    return Isolate.run(() => decodeImage(bytes));
  }

  static String decodeImage(Uint8List bytes) {
    if (bytes.length > 10 * 1024 * 1024) {
      throw const FormatException(
          'Das QR-Bild darf höchstens 10 MiB groß sein.');
    }
    try {
      final decoder = image.findDecoderForData(bytes);
      final info = decoder?.startDecode(bytes);
      if (info == null ||
          info.width <= 0 ||
          info.height <= 0 ||
          info.width * info.height > 16000000) {
        throw const FormatException(
            'Das Bildformat oder die Bildgröße wird nicht unterstützt.');
      }
      var frame = decoder!.decodeFrame(0);
      if (frame == null) {
        throw const FormatException('Das Bild konnte nicht gelesen werden.');
      }
      if (frame.width > 2000 || frame.height > 2000) {
        frame = image.copyResize(frame,
            width: frame.width >= frame.height ? 2000 : null,
            height: frame.height > frame.width ? 2000 : null);
      }
      final rgba = frame.getBytes(order: image.ChannelOrder.rgba);
      final pixels = Int32List(frame.width * frame.height);
      for (var index = 0; index < pixels.length; index++) {
        final offset = index * 4;
        pixels[index] =
            (rgba[offset] << 16) | (rgba[offset + 1] << 8) | rgba[offset + 2];
      }
      final source =
          zxing.RGBLuminanceSource(frame.width, frame.height, pixels);
      final hints = zxing.DecodeHints()..put(zxing.DecodeHintType.tryHarder);
      return zxing.QRCodeReader()
          .decode(zxing.BinaryBitmap(zxing.HybridBinarizer(source)),
              hints: hints)
          .text;
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException(
          'Im Bild wurde kein lesbarer QR-Code gefunden.');
    }
  }
}

class _TeamQrCameraPage extends StatefulWidget {
  const _TeamQrCameraPage();

  @override
  State<_TeamQrCameraPage> createState() => _TeamQrCameraPageState();
}

class _TeamQrCameraPageState extends State<_TeamQrCameraPage> {
  final _controller =
      MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _completed = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Team-QR-Code scannen'), actions: [
          IconButton(
              tooltip: 'Kameralicht umschalten',
              onPressed: () => _controller.toggleTorch(),
              icon: const Icon(Icons.flash_on)),
        ]),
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
                'Kamerazugriff nicht möglich. Berechtigung prüfen oder den QR-Code als Bild einlesen.'),
          )),
        ),
      );
}
