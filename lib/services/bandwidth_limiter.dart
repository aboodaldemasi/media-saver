/// Simple cooperative token bucket shared by all downloads.
///
/// A value of `0` bytes/s means unlimited.
class BandwidthLimiter {
  BandwidthLimiter();

  int _bytesPerSecond = 0;
  double _allowance = 0;
  DateTime _last = DateTime.now();

  int get bytesPerSecond => _bytesPerSecond;

  void setLimitKBps(int kbPerSecond) {
    _bytesPerSecond = kbPerSecond <= 0 ? 0 : kbPerSecond * 1024;
    _allowance = 0;
    _last = DateTime.now();
  }

  /// Waits until [bytes] is allowed to be transferred.
  Future<void> throttle(int bytes) async {
    final bps = _bytesPerSecond;
    if (bps <= 0 || bytes <= 0) return;

    final now = DateTime.now();
    _allowance +=
        now.difference(_last).inMicroseconds / 1000000.0 * bps;
    _last = now;

    // Allow at most one second worth of burst.
    if (_allowance > bps) _allowance = bps.toDouble();

    if (_allowance >= bytes) {
      _allowance -= bytes;
      return;
    }

    final deficit = bytes - _allowance;
    _allowance = 0;
    final wait = Duration(microseconds: (deficit / bps * 1000000).round());
    // Never block for an absurd amount of time in one go.
    final capped = wait > const Duration(seconds: 1)
        ? const Duration(seconds: 1)
        : wait;
    await Future.delayed(capped);
    _last = DateTime.now();
  }
}
