import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/checkin/jpeg_encoder.dart';

void main() {
  /// A smooth colour gradient with a dark square: something a JPEG keeps well.
  Uint8List picture(int w, int h) {
    final rgba = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = (y * w + x) * 4;
        final dark = x > w ~/ 4 && x < w ~/ 2 && y > h ~/ 4 && y < h ~/ 2;
        rgba[p] = dark ? 20 : (x * 255 ~/ w);
        rgba[p + 1] = dark ? 20 : (y * 255 ~/ h);
        rgba[p + 2] = dark ? 20 : 128;
        rgba[p + 3] = 255;
      }
    }
    return rgba;
  }

  test('starts with the JPEG magic the server checks and ends with EOI', () {
    final jpeg = encodeJpeg(JpegInput(picture(40, 24), 40, 24));
    expect(jpeg.sublist(0, 3), [0xff, 0xd8, 0xff]);
    expect(jpeg.sublist(jpeg.length - 2), [0xff, 0xd9]);
  });

  testWidgets('decodes back to the same picture (sizes that are not multiples of 8 too)', (tester) async {
    await tester.runAsync(() async {
      for (final (w, h) in [(64, 48), (37, 21), (640, 360)]) {
        final source = picture(w, h);
        final jpeg = encodeJpeg(JpegInput(source, w, h));
        final codec = await ui.instantiateImageCodec(jpeg);
        final image = (await codec.getNextFrame()).image;
        expect([image.width, image.height], [w, h]);
        final decoded = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
        var error = 0;
        for (var i = 0; i < source.length; i++) {
          error += (source[i] - decoded[i]).abs();
        }
        // Quality 60 on a smooth picture: a few levels per channel on average.
        expect(error / source.length, lessThan(6), reason: '${w}x$h');
        if (w == 640) expect(jpeg.length, lessThan(300000));
      }
    });
  });
}
