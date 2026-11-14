/// Application clock. Tests inject a fake; production uses [SystemAppClock].
abstract class AppClock {
  DateTime now();

  /// Local calendar date YYYY-MM-DD.
  String todayDateOnly();
}

String formatClockDateOnly(DateTime value) {
  final m = value.month.toString().padLeft(2, '0');
  final d = value.day.toString().padLeft(2, '0');
  return '${value.year}-$m-$d';
}

class SystemAppClock implements AppClock {
  const SystemAppClock();

  @override
  DateTime now() => DateTime.now();

  @override
  String todayDateOnly() => formatClockDateOnly(now());
}

class FixedAppClock implements AppClock {
  const FixedAppClock(this._now);

  final DateTime _now;

  @override
  DateTime now() => _now;

  @override
  String todayDateOnly() => formatClockDateOnly(_now);
}
