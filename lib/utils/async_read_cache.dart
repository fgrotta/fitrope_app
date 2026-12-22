import 'dart:async';

/// TTL cache that shares pending reads. Invalidated/forced generations can
/// still finish for their callers, but can never publish into the current one.
class AsyncReadCache<T> {
  AsyncReadCache(this.duration, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final Duration duration;
  final DateTime Function() _clock;
  Future<T>? _pending;
  T? _value;
  DateTime? _completedAt;
  int _generation = 0;

  /// Reuse a pending or fresh read without starting a new one.
  Future<T>? get available {
    if (_pending != null) return _pending!;
    if (_completedAt != null && _clock().difference(_completedAt!) < duration) {
      return Future.value(_value as T);
    }
    return null;
  }

  /// An invalidated read can still complete for its original callers.
  /// Only the latest successful result may be published to shared state.
  bool isCurrent(T value) =>
      _pending == null && _completedAt != null && identical(_value, value);

  Future<T> read(Future<T> Function() load, {bool force = false}) {
    if (force) invalidate();
    final cached = available;
    if (cached != null) return cached;
    final generation = _generation;
    return _pending = Future.sync(load).then((value) {
      if (generation == _generation) {
        _value = value;
        _completedAt = _clock();
      }
      return value;
    }).whenComplete(() {
      if (generation == _generation) _pending = null;
    });
  }

  void invalidate() {
    _generation++;
    _value = null;
    _completedAt = null;
    _pending = null;
  }
}
