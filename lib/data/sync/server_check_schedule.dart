/// Spaces out automatic server checks of records that stay unresolved, and ends
/// them after a while. Kept in memory only: restarting the app, or a person
/// asking for a check, starts over. It never decides what may be sent.
class ServerCheckSchedule {
  ServerCheckSchedule({
    DateTime Function()? clock,
    this.maxDelay = const Duration(minutes: 15),
    this.maxAnswers = 8,
    this.maxTries = 40,
  }) : _clock = clock ?? DateTime.now;

  static const firstDelay = Duration(seconds: 10);

  final DateTime Function() _clock;
  final Duration maxDelay;

  /// Server answers that leave a record unresolved. Each one costs reads.
  final int? maxAnswers;

  /// All attempts, including those that never reached the server.
  final int? maxTries;

  final _next = <String, DateTime>{};
  final _tries = <String, int>{};
  final _answers = <String, int>{};

  bool isExhausted(String key) =>
      (maxAnswers != null && (_answers[key] ?? 0) >= maxAnswers!) ||
      (maxTries != null && (_tries[key] ?? 0) >= maxTries!);

  bool isDue(String key) =>
      !isExhausted(key) && !(_next[key]?.isAfter(_clock()) ?? false);

  /// The server answered and the record is still unresolved.
  void answered(String key) {
    _answers[key] = (_answers[key] ?? 0) + 1;
    unreachable(key);
  }

  /// No usable answer.
  void unreachable(String key) {
    final tries = (_tries[key] ?? 0) + 1;
    _tries[key] = tries;
    final delay = firstDelay * (1 << (tries - 1).clamp(0, 10));
    _next[key] = _clock().add(delay > maxDelay ? maxDelay : delay);
  }

  void forget(String key) {
    _next.remove(key);
    _tries.remove(key);
    _answers.remove(key);
  }

  /// The connection came back: check again now. Server answers still count.
  void connectionRestored() {
    _next.clear();
    _tries.clear();
  }

  void reset() {
    _next.clear();
    _tries.clear();
    _answers.clear();
  }
}
