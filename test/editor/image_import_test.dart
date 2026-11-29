import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:apuntes/media/image_import.dart';

void main() {
  test('image import normalizes supported media and retains aspect ratio', () {
    final source = img.Image(width: 2400, height: 1200);
    final result = preparePageImage(img.encodePng(source));
    expect(result.width, 2048);
    expect(result.height, 1024);
    expect(img.decodePng(result.bytes)!.width, 2048);
  });
  test('image import rejects corrupt data', () {
    expect(
      () => preparePageImage(Uint8List.fromList([1, 2, 3])),
      throwsFormatException,
    );
  });
  test('image import normalizes WebP from the clipboard', () {
    final source = img.Image(width: 80, height: 40);
    final result = preparePageImage(img.encodeWebP(source));
    expect((result.width, result.height), (80, 40));
    expect(img.decodePng(result.bytes)?.height, 40);
  });
  test('image import rejects animated WebP before decoding frames', () {
    final source = img.Image(width: 20, height: 20)
      ..addFrame(img.Image(width: 20, height: 20));
    expect(
      () => preparePageImage(img.encodeWebP(source)),
      throwsFormatException,
    );
  });
}
