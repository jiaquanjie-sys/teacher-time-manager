import 'dart:io';

/// Account-level request budget shared by pull, push, and forced retries.
/// The server allows 300 requests / 15 minutes; the client stays under 240.
class SyncRequestBudget {
  SyncRequestBudget({
    this.limit = 240,
    this.window = const Duration(minutes: 15),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final int limit;
  final Duration window;
  final DateTime Function() _clock;
  final List<DateTime> _stamps = [];
  DateTime? cooldownUntil;

  DateTime get now => _clock();

  bool get blocked {
    final until = cooldownUntil;
    return until != null && now.isBefore(until);
  }

  void _prune() {
    final cutoff = now.subtract(window);
    _stamps.removeWhere((stamp) => stamp.isBefore(cutoff));
  }

  bool allow() {
    if (blocked) return false;
    _prune();
    return _stamps.length < limit;
  }

  void noteRequest() {
    _prune();
    _stamps.add(now);
    if (_stamps.length >= limit) {
      final until = _stamps.first.add(window);
      if (cooldownUntil == null || until.isAfter(cooldownUntil!)) {
        cooldownUntil = until;
      }
    }
  }

  void noteRetryAfter(Duration wait) {
    final until = now.add(wait.isNegative ? Duration.zero : wait);
    if (cooldownUntil == null || until.isAfter(cooldownUntil!)) {
      cooldownUntil = until;
    }
  }
}

Duration? parseRetryAfterHeader(String? raw, {DateTime Function()? clock}) {
  if (raw == null) return null;
  final text = raw.trim();
  if (text.isEmpty) return null;
  final seconds = int.tryParse(text);
  if (seconds != null) {
    return Duration(seconds: seconds.clamp(0, 24 * 3600));
  }
  try {
    final when = HttpDate.parse(text);
    final delta = when.difference((clock ?? DateTime.now)());
    return delta.isNegative ? Duration.zero : delta;
  } catch (_) {
    return null;
  }
}
