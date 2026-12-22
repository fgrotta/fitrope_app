import 'dart:async';

import 'package:fitrope_app/utils/async_read_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime now;
  late AsyncReadCache<int> cache;
  setUp(() {
    now = DateTime(2026, 12, 21);
    cache = AsyncReadCache(const Duration(minutes: 1), clock: () => now);
  });

  test('concurrent callers share one load and completed values expire',
      () async {
    var calls = 0;
    final pending = Completer<int>();
    Future<int> load() {
      calls++;
      return pending.future;
    }

    final first = cache.read(load);
    final second = cache.read(load);
    expect(calls, 1);
    pending.complete(7);
    expect(await Future.wait([first, second]), [7, 7]);
    now = now.add(const Duration(seconds: 59));
    expect(await cache.read(load), 7);
    expect(calls, 1);
    now = now.add(const Duration(seconds: 1));
    expect(
        await cache.read(() async {
          calls++;
          return 8;
        }),
        8);
    expect(calls, 2);
  });

  test('TTL begins at completion, not at request start', () async {
    final pending = Completer<int>();
    final first = cache.read(() => pending.future);
    now = now.add(const Duration(minutes: 2));
    pending.complete(1);
    await first;
    expect(await cache.read(() async => 2), 1);
  });

  test('an error is shared but does not prevent retry', () async {
    final pending = Completer<int>();
    final first =
        expectLater(cache.read(() => pending.future), throwsStateError);
    final second = expectLater(cache.read(() async => 99), throwsStateError);
    pending.completeError(StateError('offline'));
    await Future.wait([first, second]);
    expect(await cache.read(() async => 2), 2);
  });

  test('synchronous loader errors also allow retry', () async {
    await expectLater(
        cache.read(() => throw StateError('offline')), throwsStateError);
    expect(await cache.read(() async => 2), 2);
  });

  test('invalidation during loading cannot restore stale data', () async {
    final stale = Completer<int>();
    final fresh = Completer<int>();
    final oldRequest = cache.read(() => stale.future);
    cache.invalidate();
    final newRequest = cache.read(() => fresh.future);
    stale.complete(1);
    expect(await oldRequest, 1);
    final joined = cache.read(() async => 99);
    fresh.complete(2);
    expect(await newRequest, 2);
    expect(await joined, 2);
    expect(await cache.read(() async => 99), 2);
  });

  test('force starts a new generation and ordinary readers join it', () async {
    final stale = Completer<int>();
    final fresh = Completer<int>();
    final oldRequest = cache.read(() => stale.future);
    final forced = cache.read(() => fresh.future, force: true);
    final joined = cache.read(() async => 99);
    fresh.complete(2);
    expect(await forced, 2);
    expect(await joined, 2);
    stale.complete(1);
    await oldRequest;
    expect(await cache.read(() async => 99), 2);
    expect(await cache.read(() async => 3, force: true), 3);
  });
}
