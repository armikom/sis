import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/teacher/token_codec.dart';

/// Vectors of docs/legacy-yoklama/02-PROTOCOL.md (§1.2, §2.2, §3.2); the same as frontend core/token-codec.spec.ts.
void main() {
  final sessionKey = [for (var i = 0; i < 32; i++) i];

  group('base32', () {
    test('vector 02 §1.2', () => expect(base32([0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77]), 'AAISEM2EKVTHO'));
    test('empty', () => expect(base32([]), ''));
  });

  group('base36', () {
    test('0 -> "0"', () => expect(base36(0), '0'));
    test('7 -> "7"', () => expect(base36(7), '7'));
    test('1295 -> "ZZ"', () => expect(base36(1295), 'ZZ'));
    test('1760000000000 -> "MGJ6K3CW"', () => expect(base36(1760000000000), 'MGJ6K3CW'));
    test('negative rejected', () => expect(() => base36(-1), throwsArgumentError));
  });

  group('tokenPrefix', () {
    test('T-1 prefix', () => expect(tokenPrefix('ABC234', 7, 1760000000000), 'Y1.ABC234.7.MGJ6K3CW'));
    test('T-2 prefix', () => expect(tokenPrefix('K7Q2ZP', 1295, 1760000001500), 'Y1.K7Q2ZP.ZZ.MGJ6K4IK'));
  });

  group('signToken', () {
    test('T-1', () => expect(signToken(sessionKey, 'ABC234', 7, 1760000000000), 'Y1.ABC234.7.MGJ6K3CW.77B7SI2E54AA2'));
    test('T-2', () => expect(signToken(sessionKey, 'K7Q2ZP', 1295, 1760000001500), 'Y1.K7Q2ZP.ZZ.MGJ6K4IK.NNSGYSRVIIHIU'));
    test('T-3', () => expect(signToken(sessionKey, 'ABC234', 0, 1760000000000), 'Y1.ABC234.0.MGJ6K3CW.SGERQ6UXA4VUK'));

    test('end to end with the derived key KD-1 (as sent in display-config)', () {
      final key = decodeSessionKey('8DMio/e0CsSuaBXJKmQE2u6pBcCM0iXS/C0VHz/0F64=');
      expect(key.length, 32);
      expect(key.map((b) => b.toRadixString(16).padLeft(2, '0')).join(), 'f03322a3f7b40ac4ae6815c92a6404daeea905c08cd225d2fc2d151f3ff417ae');
      expect(signToken(key, 'ABC234', 7, 1760000000000), 'Y1.ABC234.7.MGJ6K3CW.5II22G743573Q');
    });

    test('every signed token matches the token format', () {
      for (final seq in [0, 1, 35, 36, 1679615]) {
        final token = signToken(sessionKey, 'ABC234', seq, 1760000000000 + seq * 1000);
        expect(tokenPattern.hasMatch(token), isTrue, reason: token);
        expect(token.length, lessThanOrEqualTo(37));
      }
    });
  });

  group('parseToken', () {
    test('T-1', () {
      final t = parseToken('Y1.ABC234.7.MGJ6K3CW.77B7SI2E54AA2')!;
      expect(t.code, 'ABC234');
      expect(t.seq, 7);
      expect(t.ts, 1760000000000);
    });
    test('T-2', () {
      final t = parseToken('Y1.K7Q2ZP.ZZ.MGJ6K4IK.NNSGYSRVIIHIU')!;
      expect(t.code, 'K7Q2ZP');
      expect(t.seq, 1295);
      expect(t.ts, 1760000001500);
    });
    test('T-3', () => expect(parseToken('Y1.ABC234.0.MGJ6K3CW.SGERQ6UXA4VUK')!.seq, 0));
    test('lowercase rejected', () => expect(parseToken('y1.abc234.7.mgj6k3cw.77b7si2e54aa2'), isNull));
    test('invalid code alphabet', () => expect(parseToken('Y1.ABC1O3.7.MGJ6K3CW.77B7SI2E54AA2'), isNull));
    test('garbage', () => expect(parseToken('NOT_A_TOKEN'), isNull));
    test('extracts the token from a URL with /q/', () {
      final t = parseToken('https://sis.example.edu/q/Y1.ABC234.7.MGJ6K3CW.77B7SI2E54AA2')!;
      expect(t.code, 'ABC234');
      expect(t.seq, 7);
      expect(t.raw, 'Y1.ABC234.7.MGJ6K3CW.77B7SI2E54AA2');
    });
    test('extracts the token from an http URL with /q/', () {
      final t = parseToken('http://localhost:8080/q/Y1.K7Q2ZP.ZZ.MGJ6K4IK.NNSGYSRVIIHIU')!;
      expect(t.code, 'K7Q2ZP');
      expect(t.seq, 1295);
    });
  });
}
