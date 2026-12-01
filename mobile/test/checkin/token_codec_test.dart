import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/checkin/token_codec.dart';

// Vectors of docs/legacy-yoklama/02-PROTOCOL.md (the same ones the server and the web client verify).
void main() {
  group('base32', () {
    test('vector 02 §1.2', () {
      expect(base32([0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77]), 'AAISEM2EKVTHO');
    });
    test('empty', () => expect(base32(const []), ''));
  });

  group('base36', () {
    test('0 -> "0"', () => expect(base36(0), '0'));
    test('7 -> "7"', () => expect(base36(7), '7'));
    test('1295 -> "ZZ"', () => expect(base36(1295), 'ZZ'));
    test('1760000000000 -> "MGJ6K3CW"', () => expect(base36(1760000000000), 'MGJ6K3CW'));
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
    test('extracts the token from a URL with a /q/ path', () {
      final t = parseToken('https://yoklama.example.org/q/Y1.ABC234.7.MGJ6K3CW.77B7SI2E54AA2')!;
      expect(t.code, 'ABC234');
      expect(t.seq, 7);
      expect(t.raw, 'Y1.ABC234.7.MGJ6K3CW.77B7SI2E54AA2');
    });
    test('extracts the token from an http URL with a /q/ path', () {
      final t = parseToken('http://localhost:8080/q/Y1.K7Q2ZP.ZZ.MGJ6K4IK.NNSGYSRVIIHIU')!;
      expect(t.code, 'K7Q2ZP');
      expect(t.seq, 1295);
    });
    test('extracts the token from the app URL (/app/q/…)', () {
      expect(parseToken('https://sis.example.org/app/q/Y1.ABC234.0.MGJ6K3CW.SGERQ6UXA4VUK')!.code, 'ABC234');
    });
  });

  group('signToken', () {
    final key = List<int>.generate(32, (i) => i);
    test('T-1', () => expect(signToken(key, 'ABC234', 7, 1760000000000), 'Y1.ABC234.7.MGJ6K3CW.77B7SI2E54AA2'));
    test('T-2', () => expect(signToken(key, 'K7Q2ZP', 1295, 1760000001500), 'Y1.K7Q2ZP.ZZ.MGJ6K4IK.NNSGYSRVIIHIU'));
    test('T-3', () => expect(signToken(key, 'ABC234', 0, 1760000000000), 'Y1.ABC234.0.MGJ6K3CW.SGERQ6UXA4VUK'));
    test('tampered last character does not match', () {
      expect(signToken(key, 'ABC234', 7, 1760000000000), isNot('Y1.ABC234.7.MGJ6K3CW.77B7SI2E54AA3'));
    });
  });

  group('tokenPrefix', () {
    test('T-1 prefix', () => expect(tokenPrefix('ABC234', 7, 1760000000000), 'Y1.ABC234.7.MGJ6K3CW'));
    test('T-2 prefix', () => expect(tokenPrefix('K7Q2ZP', 1295, 1760000001500), 'Y1.K7Q2ZP.ZZ.MGJ6K4IK'));
  });

  group('cleanCode (home screen code field)', () {
    test('upper-cases and drops characters outside the code alphabet', () {
      expect(cleanCode('ab-c 2o34x'), 'ABC234');
    });
    test('never longer than six characters', () => expect(cleanCode('ABCDEFGH'), 'ABCDEF'));
    test('0, O, 1 and I are not in the alphabet', () => expect(cleanCode('0O1Iab'), 'AB'));
  });
}
