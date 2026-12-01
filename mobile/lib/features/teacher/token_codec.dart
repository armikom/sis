import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// QR token of the check-in protocol (docs/legacy-yoklama/02-PROTOCOL.md §1 and §3, normative):
///
///     prefix = "Y1." + CODE + "." + base36(seq) + "." + base36(ts)
///     token  = prefix + "." + base32( HMAC-SHA256(sessionKey, ASCII(prefix))[0..8) )
///
/// The test vectors of the protocol are checked in test/teacher/token_codec_test.dart.
const _b32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
const _b36 = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';

final RegExp tokenPattern = RegExp(r'^Y1\.([A-HJ-NP-Z2-9]{6})\.([0-9A-Z]{1,4})\.([0-9A-Z]{1,9})\.([A-Z2-7]{13})$');

/// RFC 4648 base32 without padding.
String base32(List<int> bytes) {
  final out = StringBuffer();
  var buffer = 0, bits = 0;
  for (final b in bytes) {
    buffer = (buffer << 8) | (b & 0xff);
    bits += 8;
    while (bits >= 5) {
      out.write(_b32[(buffer >> (bits - 5)) & 31]);
      bits -= 5;
    }
    buffer &= (1 << bits) - 1;
  }
  if (bits > 0) out.write(_b32[(buffer << (5 - bits)) & 31]);
  return out.toString();
}

/// Shortest upper-case base36 form of a non-negative integer ("0" for 0). Done by division so that it is exact
/// for millisecond timestamps on the web too (no 32-bit operations).
String base36(int n) {
  if (n < 0) throw ArgumentError.value(n, 'n', 'must not be negative');
  if (n == 0) return '0';
  final digits = <String>[];
  var v = n;
  while (v > 0) {
    digits.add(_b36[v % 36]);
    v = v ~/ 36;
  }
  return digits.reversed.join();
}

String tokenPrefix(String code, int seq, int ts) => 'Y1.$code.${base36(seq)}.${base36(ts)}';

/// Signs the token of slot [seq] (planned display time [ts], epoch ms) with the raw session key.
String signToken(List<int> sessionKey, String code, int seq, int ts) {
  final prefix = tokenPrefix(code, seq, ts);
  final mac = Hmac(sha256, sessionKey).convert(ascii.encode(prefix)).bytes;
  return '$prefix.${base32(mac.sublist(0, 8))}';
}

/// The session key as sent by `GET /api/sessions/{id}/display-config` (`sessionKeyB64`).
Uint8List decodeSessionKey(String b64) => base64.decode(b64);

class ParsedToken {
  const ParsedToken(this.code, this.seq, this.ts, this.raw);
  final String code;
  final int seq;
  final int ts;
  final String raw;
}

/// Parses a QR value: a bare token or a URL that carries one after "/q/". Null when it is not a token.
ParsedToken? parseToken(String raw) {
  final q = raw.indexOf('/q/');
  final token = q >= 0 ? raw.substring(q + 3) : raw;
  final m = tokenPattern.firstMatch(token);
  if (m == null) return null;
  return ParsedToken(m.group(1)!, int.parse(m.group(2)!, radix: 36), int.parse(m.group(3)!, radix: 36), token);
}
