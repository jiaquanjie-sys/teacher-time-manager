const csvUtf8Bom = '\uFEFF';
const csvCrlf = '\r\n';

String escapeCsvCell(Object? value) {
  if (value == null) return '';
  final text = '$value';
  if (RegExp(r'["\,\r\n]').hasMatch(text)) {
    return '"${text.replaceAll('"', '""')}"';
  }
  return text;
}

/// R-050：UTF-8 BOM + Windows CRLF。
String rowsToCsv(List<List<Object?>> rows) {
  final body =
      rows.map((row) => row.map(escapeCsvCell).join(',')).join(csvCrlf);
  return '$csvUtf8Bom$body$csvCrlf';
}

String formatExportDate(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}$month$day';
}

/// R-052：`{type}_{periodKind}_{yyyyMMdd}.csv`
String buildExportFileName(String type, String periodKind,
    [DateTime? exportDate]) {
  return '${type}_${periodKind}_${formatExportDate(exportDate ?? DateTime.now())}.csv';
}
