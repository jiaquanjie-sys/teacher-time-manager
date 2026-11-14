import 'package:salary_rules/salary_rules.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('Rational', () {
    test('decimal arithmetic is exact', () {
      expect(r('0.1') + r('0.2'), r('0.3'));
      expect(Rational.fromInt(1) / Rational.fromInt(3) * Rational.fromInt(3),
          Rational.one);
      expect(Rational.fromInt(4210) / Rational.fromInt(60),
          Rational.fromInt(421, 6));
    });

    test('rounds half away from zero to cents', () {
      const cases = {
        '1.005': '1.01',
        '-1.005': '-1.01',
        '2.675': '2.68',
        '1.004999': '1.00',
        '0.125': '0.13',
        '-0.125': '-0.13',
        '50.335': '50.34',
        '0.004': '0.00',
      };
      cases.forEach((input, expected) {
        expect(r(input).roundHalfAwayFromZero(2).toFixed(2), expected,
            reason: input);
      });
      expect(
          (Rational.fromInt(1) / Rational.fromInt(3))
              .roundHalfAwayFromZero(2)
              .toFixed(2),
          '0.33');
      expect(
          (Rational.fromInt(2) / Rational.fromInt(3))
              .roundHalfAwayFromZero(2)
              .toFixed(2),
          '0.67');
      expect(r('-0.005').roundHalfAwayFromZero(2).toFixed(2), '-0.01');
    });

    test('cents and canonical text', () {
      expect(r('720').toCents(), BigInt.from(72000));
      expect(r('-50.505').toCents(), BigInt.from(-5051));
      expect(r('1.50').toCanonicalString(), '1.5');
      expect((Rational.fromInt(1) / Rational.fromInt(3)).toCanonicalString(),
          '1/3');
      expect(r('-0.5').toFixed(2), '-0.50');
    });

    test('strict decimal parsing', () {
      for (final bad in [
        '1e3',
        '+1',
        '01',
        '1.',
        '.5',
        'NaN',
        'Infinity',
        ''
      ]) {
        expect(Rational.tryParseDecimal(bad), isNull, reason: bad);
      }
    });
  });

  group('JSON parser', () {
    test('numbers keep their exact decimal value', () {
      final value =
          parseJson('{"a": 0.1, "b": -26.67, "c": 0}') as Map<String, Object?>;
      expect(value['a'], r('0.1'));
      expect(value['b'], r('-26.67'));
      expect(value['c'], Rational.zero);
    });

    test('rejects exponent, NaN, Infinity, plus sign and leading zeros', () {
      expect(() => parseJson('[1e5]'), throwsRule('E_NUMBER_FORMAT'));
      expect(() => parseJson('[1.5E2]'), throwsRule('E_NUMBER_FORMAT'));
      expect(() => parseJson('[NaN]'), throwsRule('E_NUMBER_FORMAT'));
      expect(() => parseJson('[Infinity]'), throwsRule('E_NUMBER_FORMAT'));
      expect(() => parseJson('[+1]'), throwsRule('E_NUMBER_FORMAT'));
      expect(() => parseJson('[01]'), throwsRule('E_NUMBER_FORMAT'));
      expect(() => parseJson('[1.]'), throwsRule('E_NUMBER_FORMAT'));
    });

    test('rejects out-of-range and over-precise numbers', () {
      expect(
          () => parseJson('[1000000000000000]'), throwsRule('E_NUMBER_RANGE'));
      expect(() => parseJson('[0.1234567890123456789]'),
          throwsRule('E_NUMBER_RANGE'));
      expect(parseJson('[999999999999999.5]'), isNotNull);
    });

    test('rejects duplicate keys, dangerous keys and invalid Unicode', () {
      expect(
          () => parseJson('{"a":1,"a":2}'), throwsRule('E_JSON_DUPLICATE_KEY'));
      expect(() => parseJson('{"__proto__":{}}'),
          throwsRule('E_JSON_DANGEROUS_KEY'));
      expect(() => parseJson('{"constructor":1}'),
          throwsRule('E_JSON_DANGEROUS_KEY'));
      expect(() => parseJson(r'["\ud800"]'), throwsRule('E_JSON_UNICODE'));
      expect(() => parseJson(r'["\udc00"]'), throwsRule('E_JSON_UNICODE'));
      expect(parseJson(r'["\ud83d\ude00"]'), ['😀']);
    });

    test('rejects malformed documents with line and column', () {
      final error = errorOf(() => parseJson('{\n  "a": tru\n}'));
      expect(error.code, 'E_JSON');
      expect(error.message, contains('第 2 行'));
      expect(() => parseJson('{} x'), throwsRule('E_JSON'));
      expect(() => parseJson('["a\nb"]'), throwsRule('E_JSON'));
    });

    test('canonical form sorts keys and normalizes numbers', () {
      final value = parseJson(
          '{"b": 1.50, "a": [true, null, "x\\"y"], "c": {"z": 0.10, "y": -0}}');
      expect(canonicalJson(value),
          '{"a":[true,null,"x\\"y"],"b":1.5,"c":{"y":0,"z":0.1}}');
      expect(canonicalJson('\u0001'), '"\\u0001"');
    });
  });

  group('SHA-256', () {
    test('matches FIPS 180-4 test vectors', () {
      expect(sha256Hex(''),
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
      expect(sha256Hex('abc'),
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
      expect(
          sha256Hex('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
          '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1');
      expect(sha256Hex('a' * 1000),
          '41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3');
      expect(sha256Hex('\u8ba1\u85aa'),
          '7296dae05fabebdfb654cbdf159ae673b604878f822ae445a91bc036704769d8');
      expect(sha256Hex('x' * 55),
          'd5e285683cd4efc02d021a5c62014694958901005d6f71e89e0989fac77e4072');
      expect(sha256Hex('y' * 64),
          'ffbf30ab94107b2c14d75cfb455ec94f200400ddc5ce304e0c21894090db055f');
    });
  });
}
