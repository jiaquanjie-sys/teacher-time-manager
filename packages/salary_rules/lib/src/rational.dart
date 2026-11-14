/// 基于 BigInt 的精确有理数，金额、课时、比例都用它表示，禁止二进制浮点。
class Rational implements Comparable<Rational> {
  Rational._(this.numerator, this.denominator);

  factory Rational(BigInt numerator, [BigInt? denominator]) {
    var n = numerator;
    var d = denominator ?? BigInt.one;
    if (d == BigInt.zero) {
      throw ArgumentError('denominator is zero');
    }
    if (d.isNegative) {
      n = -n;
      d = -d;
    }
    final g = n.gcd(d);
    if (g > BigInt.one) {
      n = n ~/ g;
      d = d ~/ g;
    }
    return Rational._(n, d);
  }

  factory Rational.fromInt(int value, [int denominator = 1]) =>
      Rational(BigInt.from(value), BigInt.from(denominator));

  static final Rational zero = Rational._(BigInt.zero, BigInt.one);
  static final Rational one = Rational._(BigInt.one, BigInt.one);
  static final Rational hundred = Rational._(BigInt.from(100), BigInt.one);

  static final RegExp _decimalPattern =
      RegExp(r'^-?(0|[1-9][0-9]*)(\.[0-9]+)?$');

  /// 严格解析十进制文本：不接受指数、前导 `+`、前导零、`NaN`、无穷大。
  static Rational? tryParseDecimal(String text) {
    if (!_decimalPattern.hasMatch(text)) return null;
    final negative = text.startsWith('-');
    final body = negative ? text.substring(1) : text;
    final dot = body.indexOf('.');
    final intPart = dot < 0 ? body : body.substring(0, dot);
    final fracPart = dot < 0 ? '' : body.substring(dot + 1);
    var n = BigInt.parse('$intPart$fracPart');
    if (negative) n = -n;
    return Rational(n, BigInt.from(10).pow(fracPart.length));
  }

  final BigInt numerator;
  final BigInt denominator;

  bool get isZero => numerator == BigInt.zero;
  bool get isNegative => numerator.isNegative;
  bool get isInteger => denominator == BigInt.one;
  int get sign => numerator.sign;

  Rational operator +(Rational other) => Rational(
        numerator * other.denominator + other.numerator * denominator,
        denominator * other.denominator,
      );

  Rational operator -(Rational other) => Rational(
        numerator * other.denominator - other.numerator * denominator,
        denominator * other.denominator,
      );

  Rational operator *(Rational other) =>
      Rational(numerator * other.numerator, denominator * other.denominator);

  /// 调用方负责先检查除数为零并给出定位到表达式的错误。
  Rational operator /(Rational other) =>
      Rational(numerator * other.denominator, denominator * other.numerator);

  Rational operator -() => Rational._(-numerator, denominator);

  Rational abs() => isNegative ? -this : this;

  bool operator <(Rational other) => compareTo(other) < 0;
  bool operator <=(Rational other) => compareTo(other) <= 0;
  bool operator >(Rational other) => compareTo(other) > 0;
  bool operator >=(Rational other) => compareTo(other) >= 0;

  static Rational min(Rational a, Rational b) => a <= b ? a : b;
  static Rational max(Rational a, Rational b) => a >= b ? a : b;

  @override
  int compareTo(Rational other) =>
      (numerator * other.denominator).compareTo(other.numerator * denominator);

  @override
  bool operator ==(Object other) =>
      other is Rational &&
      numerator == other.numerator &&
      denominator == other.denominator;

  @override
  int get hashCode => Object.hash(numerator, denominator);

  /// 按「四舍五入、远离零」保留 [scale] 位小数。
  Rational roundHalfAwayFromZero(int scale) {
    final factor = BigInt.from(10).pow(scale);
    final scaled = numerator * factor;
    var q = scaled ~/ denominator;
    final r = scaled.remainder(denominator).abs();
    if (r * BigInt.two >= denominator) {
      q += scaled.isNegative ? -BigInt.one : BigInt.one;
    }
    return Rational(q, factor);
  }

  /// 取整到分后的整数分值。
  BigInt toCents() {
    final rounded = roundHalfAwayFromZero(2);
    return rounded.numerator * (BigInt.from(100) ~/ rounded.denominator);
  }

  /// 有限小数所需的最少小数位数；无限循环小数返回 null。
  int? get decimalScale {
    var d = denominator;
    var twos = 0;
    var fives = 0;
    final two = BigInt.two;
    final five = BigInt.from(5);
    while (d % two == BigInt.zero) {
      d = d ~/ two;
      twos++;
    }
    while (d % five == BigInt.zero) {
      d = d ~/ five;
      fives++;
    }
    if (d != BigInt.one) return null;
    return twos > fives ? twos : fives;
  }

  /// 固定 [scale] 位小数的文本；值必须恰好能用这么多位表示。
  String toFixed(int scale) {
    final factor = BigInt.from(10).pow(scale);
    final scaled = numerator * factor;
    if (scaled.remainder(denominator) != BigInt.zero) {
      throw StateError('$this cannot be written with $scale decimals');
    }
    final units = (scaled ~/ denominator).abs();
    final digits = units.toString().padLeft(scale + 1, '0');
    final intPart = digits.substring(0, digits.length - scale);
    final fracPart = digits.substring(digits.length - scale);
    final sign = isNegative ? '-' : '';
    return scale == 0 ? '$sign$intPart' : '$sign$intPart.$fracPart';
  }

  /// 规范文本：有限小数写成最短十进制，否则写成 `分子/分母`。
  String toCanonicalString() {
    final scale = decimalScale;
    if (scale == null) return '$numerator/$denominator';
    return toFixed(scale);
  }

  /// 不超过 JS 安全整数范围时返回整数值，否则返回 null。
  int? toSafeInt() {
    if (!isInteger) return null;
    if (numerator.abs() > BigInt.from(9007199254740991)) return null;
    return numerator.toInt();
  }

  @override
  String toString() => toCanonicalString();
}
