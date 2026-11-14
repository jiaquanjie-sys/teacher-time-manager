import 'package:lpinyin/lpinyin.dart';

bool studentMatchesKeyword({
  required String name,
  required String subject,
  required String query,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  final compact = q.replaceAll(RegExp(r'\s+'), '');
  if (_containsIgnoreCase(name, q) || _containsIgnoreCase(name, compact)) {
    return true;
  }
  if (subject.isNotEmpty &&
      (_containsIgnoreCase(subject, q) ||
          _containsIgnoreCase(subject, compact))) {
    return true;
  }
  return _pinyinHits(name, q, compact) ||
      (subject.isNotEmpty && _pinyinHits(subject, q, compact));
}

bool _containsIgnoreCase(String value, String query) {
  return value.toLowerCase().contains(query);
}

bool _pinyinHits(String value, String query, String compact) {
  final full = PinyinHelper.getPinyin(
    value,
    separator: '',
    format: PinyinFormat.WITHOUT_TONE,
  ).toLowerCase();
  final spaced = PinyinHelper.getPinyin(
    value,
    separator: ' ',
    format: PinyinFormat.WITHOUT_TONE,
  ).toLowerCase();
  final short = PinyinHelper.getShortPinyin(value).toLowerCase();
  return full.contains(compact) ||
      spaced.contains(query) ||
      short.contains(compact);
}

String compactPinyin(String value) {
  return PinyinHelper.getPinyin(
    value,
    separator: '',
    format: PinyinFormat.WITHOUT_TONE,
  ).toLowerCase();
}

bool chineseNamesSharePinyin(String a, String b) {
  final left = compactPinyin(a.trim());
  final right = compactPinyin(b.trim());
  return left.isNotEmpty && left == right;
}

int runeLevenshtein(String a, String b) {
  final left = a.runes.toList();
  final right = b.runes.toList();
  if (left.isEmpty) return right.length;
  if (right.isEmpty) return left.length;
  if ((left.length - right.length).abs() > 1) {
    return (left.length - right.length).abs();
  }
  final rows = List.generate(
    left.length + 1,
    (i) => List<int>.filled(right.length + 1, 0),
  );
  for (var i = 0; i <= left.length; i++) {
    rows[i][0] = i;
  }
  for (var j = 0; j <= right.length; j++) {
    rows[0][j] = j;
  }
  for (var i = 1; i <= left.length; i++) {
    for (var j = 1; j <= right.length; j++) {
      final cost = left[i - 1] == right[j - 1] ? 0 : 1;
      rows[i][j] = [
        rows[i - 1][j] + 1,
        rows[i][j - 1] + 1,
        rows[i - 1][j - 1] + cost,
      ].reduce((min, value) => value < min ? value : min);
    }
  }
  return rows[left.length][right.length];
}

bool isNearTypoName(String rosterName, String typed) {
  final name = rosterName.trim();
  final query = typed.trim();
  if (name.isEmpty || query.isEmpty || name == query) return false;
  return runeLevenshtein(name, query) == 1;
}
