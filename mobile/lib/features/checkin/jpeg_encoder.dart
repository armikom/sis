import 'dart:math' as math;
import 'dart:typed_data';

/// Minimal baseline JPEG encoder (JFIF, YCbCr 4:4:4, standard Huffman tables). Used on Android/iOS to shrink the
/// evidence frame to what the web client uploads (≤ 640 px wide, quality 0.6); the browser build uses the
/// canvas instead. Pure Dart so it can run in a background isolate.

const List<int> _zigzag = [
  0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28, //
  35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
];

const List<int> _lumaQ = [
  16, 11, 10, 16, 24, 40, 51, 61, 12, 12, 14, 19, 26, 58, 60, 55, 14, 13, 16, 24, 40, 57, 69, 56, 14, 17, 22, 29, 51, 87, 80, 62, //
  18, 22, 37, 56, 68, 109, 103, 77, 24, 35, 55, 64, 81, 104, 113, 92, 49, 64, 78, 87, 103, 121, 120, 101, 72, 92, 95, 98, 112, 100, 103, 99,
];

const List<int> _chromaQ = [
  17, 18, 24, 47, 99, 99, 99, 99, 18, 21, 26, 66, 99, 99, 99, 99, 24, 26, 56, 99, 99, 99, 99, 99, 47, 66, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99,
];

// Standard Huffman tables of the JPEG specification (Annex K): code counts per length, then the symbols.
const List<int> _dcLumaBits = [0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0];
const List<int> _dcChromaBits = [0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0];
const List<int> _dcVals = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
const List<int> _acLumaBits = [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 0x7d];
const List<int> _acLumaVals = [
  0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07, 0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xa1, 0x08, //
  0x23, 0x42, 0xb1, 0xc1, 0x15, 0x52, 0xd1, 0xf0, 0x24, 0x33, 0x62, 0x72, 0x82, 0x09, 0x0a, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x25, 0x26, 0x27, 0x28,
  0x29, 0x2a, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59,
  0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89,
  0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6,
  0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, 0xe1, 0xe2,
  0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, 0xf9, 0xfa,
];
const List<int> _acChromaBits = [0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 0x77];
const List<int> _acChromaVals = [
  0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21, 0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71, 0x13, 0x22, 0x32, 0x81, 0x08, 0x14, 0x42, 0x91, //
  0xa1, 0xb1, 0xc1, 0x09, 0x23, 0x33, 0x52, 0xf0, 0x15, 0x62, 0x72, 0xd1, 0x0a, 0x16, 0x24, 0x34, 0xe1, 0x25, 0xf1, 0x17, 0x18, 0x19, 0x1a, 0x26,
  0x27, 0x28, 0x29, 0x2a, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58,
  0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87,
  0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4,
  0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda,
  0xe2, 0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, 0xf9, 0xfa,
];

class _Huffman {
  _Huffman(List<int> bits, List<int> vals) {
    var code = 0, k = 0;
    for (var len = 1; len <= 16; len++) {
      for (var i = 0; i < bits[len - 1]; i++) {
        codes[vals[k]] = code;
        sizes[vals[k]] = len;
        code++;
        k++;
      }
      code <<= 1;
    }
  }
  final Uint16List codes = Uint16List(256);
  final Uint8List sizes = Uint8List(256);
}

class _BitWriter {
  final BytesBuilder out = BytesBuilder(copy: false);
  int _acc = 0, _n = 0;

  void bits(int value, int count) {
    for (var i = count - 1; i >= 0; i--) {
      _acc = (_acc << 1) | ((value >> i) & 1);
      if (++_n == 8) {
        out.addByte(_acc);
        if (_acc == 0xff) out.addByte(0); // byte stuffing
        _acc = 0;
        _n = 0;
      }
    }
  }

  void flush() {
    if (_n > 0) bits(0x7f, 8 - _n);
  }
}

/// Input of [encodeJpeg]; a single sendable value for `compute`.
class JpegInput {
  const JpegInput(this.rgba, this.width, this.height, [this.quality = 60]);

  /// Straight RGBA, 4 bytes per pixel, row by row.
  final Uint8List rgba;
  final int width, height;

  /// 1..100 as in libjpeg.
  final int quality;
}

Uint8List encodeJpeg(JpegInput input) {
  final w = input.width, h = input.height, rgba = input.rgba;
  final q = input.quality.clamp(1, 100);
  final scale = q < 50 ? 5000 ~/ q : 200 - q * 2;
  Uint8List table(List<int> base) => Uint8List.fromList([for (final v in base) ((v * scale + 50) ~/ 100).clamp(1, 255)]);
  final qY = table(_lumaQ), qC = table(_chromaQ);

  final out = _BitWriter();
  final head = out.out;
  void marker(int m, List<int> payload) {
    head.add([0xff, m, (payload.length + 2) >> 8, (payload.length + 2) & 0xff]);
    head.add(payload);
  }

  head.add(const [0xff, 0xd8]);
  marker(0xe0, const [0x4a, 0x46, 0x49, 0x46, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]);
  marker(0xdb, [0, for (final i in _zigzag) qY[i]]);
  marker(0xdb, [1, for (final i in _zigzag) qC[i]]);
  marker(0xc0, [8, h >> 8, h & 0xff, w >> 8, w & 0xff, 3, 1, 0x11, 0, 2, 0x11, 1, 3, 0x11, 1]);
  marker(0xc4, [0x00, ..._dcLumaBits, ..._dcVals]);
  marker(0xc4, [0x10, ..._acLumaBits, ..._acLumaVals]);
  marker(0xc4, [0x01, ..._dcChromaBits, ..._dcVals]);
  marker(0xc4, [0x11, ..._acChromaBits, ..._acChromaVals]);
  marker(0xda, const [3, 1, 0x00, 2, 0x11, 3, 0x11, 0, 63, 0]);

  final dcY = _Huffman(_dcLumaBits, _dcVals), acY = _Huffman(_acLumaBits, _acLumaVals);
  final dcC = _Huffman(_dcChromaBits, _dcVals), acC = _Huffman(_acChromaBits, _acChromaVals);

  // cos((2x+1)uπ/16) · c(u)/2
  final cosT = Float64List(64);
  for (var u = 0; u < 8; u++) {
    for (var x = 0; x < 8; x++) {
      cosT[u * 8 + x] = math.cos((2 * x + 1) * u * math.pi / 16) * (u == 0 ? math.sqrt1_2 : 1) / 2;
    }
  }

  final blocks = [Float64List(64), Float64List(64), Float64List(64)];
  final tmp = Float64List(64);
  final quant = Int32List(64);
  final prevDc = [0, 0, 0];

  void encodeBlock(Float64List b, Uint8List qt, _Huffman dc, _Huffman ac, int comp) {
    // Separable forward DCT: rows, then columns.
    for (var y = 0; y < 8; y++) {
      for (var u = 0; u < 8; u++) {
        var s = 0.0;
        for (var x = 0; x < 8; x++) {
          s += b[y * 8 + x] * cosT[u * 8 + x];
        }
        tmp[y * 8 + u] = s;
      }
    }
    for (var u = 0; u < 8; u++) {
      for (var v = 0; v < 8; v++) {
        var s = 0.0;
        for (var y = 0; y < 8; y++) {
          s += tmp[y * 8 + u] * cosT[v * 8 + y];
        }
        quant[v * 8 + u] = (s / qt[v * 8 + u]).round();
      }
    }

    void value(int v) {
      // Magnitude category + the bits of the value (negative values in one's complement).
      var a = v < 0 ? -v : v, size = 0;
      while (a > 0) {
        size++;
        a >>= 1;
      }
      out.bits(v < 0 ? v + (1 << size) - 1 : v, size);
    }

    int category(int v) {
      var a = v < 0 ? -v : v, size = 0;
      while (a > 0) {
        size++;
        a >>= 1;
      }
      return size;
    }

    final diff = quant[0] - prevDc[comp];
    prevDc[comp] = quant[0];
    final dcCat = category(diff);
    out.bits(dc.codes[dcCat], dc.sizes[dcCat]);
    value(diff);

    var run = 0;
    for (var i = 1; i < 64; i++) {
      final v = quant[_zigzag[i]];
      if (v == 0) {
        run++;
        continue;
      }
      while (run > 15) {
        out.bits(ac.codes[0xf0], ac.sizes[0xf0]);
        run -= 16;
      }
      final sym = (run << 4) | category(v);
      out.bits(ac.codes[sym], ac.sizes[sym]);
      value(v);
      run = 0;
    }
    if (run > 0) out.bits(ac.codes[0], ac.sizes[0]); // end of block
  }

  for (var by = 0; by < h; by += 8) {
    for (var bx = 0; bx < w; bx += 8) {
      for (var y = 0; y < 8; y++) {
        final int sy = math.min(by + y, h - 1);
        for (var x = 0; x < 8; x++) {
          final int p = (sy * w + math.min<int>(bx + x, w - 1)) * 4;
          final r = rgba[p], g = rgba[p + 1], b = rgba[p + 2];
          final i = y * 8 + x;
          blocks[0][i] = 0.299 * r + 0.587 * g + 0.114 * b - 128;
          blocks[1][i] = -0.168736 * r - 0.331264 * g + 0.5 * b;
          blocks[2][i] = 0.5 * r - 0.418688 * g - 0.081312 * b;
        }
      }
      encodeBlock(blocks[0], qY, dcY, acY, 0);
      encodeBlock(blocks[1], qC, dcC, acC, 1);
      encodeBlock(blocks[2], qC, dcC, acC, 2);
    }
  }
  out.flush();
  head.add(const [0xff, 0xd9]);
  return head.toBytes();
}
