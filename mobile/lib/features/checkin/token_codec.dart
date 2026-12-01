import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// QR token format of the attendance protocol (docs/legacy-yoklama/02-PROTOCOL.md §1 and §3). Pure functions;
/// the vectors of the protocol document are checked in test/checkin/token_codec_test.dart.

const String _b32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

/// `Y1.<CODE>.<base36 seq>.<base36 ts>.<13 base32 chars>`
final RegExp tokenRe = RegExp(r'^Y1\.([A-HJ-NP-Z2-9]{6})\.([0-9A-Z]{1,4})\.([0-9A-Z]{1,9})\.([A-Z2-7]{13})$');

/// Session code alphabet (02 §1.3): no 0/O/1/I.
const String codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const int codeLength = 6;

/// What the code field keeps of typed text: upper-cased, alphabet only, at most [codeLength] characters.
String cleanCode(String input) {
  final out = StringBuffer();
  for (final ch in input.toUpperCase().split('')) {
    if (codeAlphabet.contains(ch)) out.write(ch);
    if (out.length == codeLength) break;
  }
  return out.toString();
}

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

/// Upper-case base36 without leading zeros; `0` → "0".
String base36(int n) => n.toRadixString(36).toUpperCase();

String tokenPrefix(String code, int seq, int ts) => 'Y1.$code.${base36(seq)}.${base36(ts)}';

/// `prefix + "." + base32(HMAC-SHA256(key, prefix)[0..8))`.
String signToken(List<int> sessionKey, String code, int seq, int ts) {
  final p = tokenPrefix(code, seq, ts);
  final mac = Hmac(sha256, sessionKey).convert(ascii.encode(p)).bytes;
  return '$p.${base32(Uint8List.fromList(mac.sublist(0, 8)))}';
}

class ParsedToken {
  const ParsedToken({required this.code, required this.seq, required this.ts, required this.raw});
  final String code;
  final int seq;

  /// Planned display time of the slot, epoch ms.
  final int ts;

  /// The bare token (without the `/q/` URL the QR may wrap it in).
  final String raw;
}

/// The QR value is either a bare token or a URL that ends in `/q/<token>`.
String _extractToken(String raw) {
  final i = raw.indexOf('/q/');
  return i >= 0 ? raw.substring(i + 3) : raw;
}

/// Format check only: the client has no key, the server verifies the signature.
ParsedToken? parseToken(String raw) {
  final token = _extractToken(raw);
  final m = tokenRe.firstMatch(token);
  if (m == null) return null;
  return ParsedToken(code: m.group(1)!, seq: int.parse(m.group(2)!, radix: 36), ts: int.parse(m.group(3)!, radix: 36), raw: token);
}
