import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import 'image_import.dart';

class SystemImageClipboard {
  static const _channel = MethodChannel('nala/image-clipboard');
  static int _latestWrite = 0;

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<Uint8List?> read() =>
      _channel.invokeMethod<Uint8List>('readImage');

  static Future<void> write(Future<Uint8List> source) async {
    final request = ++_latestWrite;
    final bytes = await source;
    // Images imported by the editor are already PNG. Older or imported
    // notebooks may reference an asset in another format.
    final png = bytes.length >= 8 && img.PngDecoder().isValidFile(bytes)
        ? bytes
        : (await compute(preparePageImage, bytes)).bytes;
    if (request == _latestWrite) {
      await _channel.invokeMethod<void>('writeImage', png);
    }
  }
}
