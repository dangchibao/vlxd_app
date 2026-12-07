import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StoreReadFailure implements Exception {
  const StoreReadFailure(this.step, this.code);

  final String step;
  final String code;

  static String codeOf(Object error) => switch (error) {
    FirebaseException(:final code) => code,
    TimeoutException() => 'deadline-exceeded',
    StoreReadFailure(:final code) => code,
    _ => 'unknown',
  };

  static bool temporary(String code) => const {
    'unavailable',
    'deadline-exceeded',
    'aborted',
    'resource-exhausted',
    'internal',
    'network-request-failed',
  }.contains(code);

  static bool accessDenied(String code) =>
      code == 'unauthenticated' || code == 'permission-denied';

  @override
  String toString() => '$step • $code';
}

Future<T> readStoreWithRetry<T>({
  required Future<void> Function(bool force) token,
  required Future<T> Function(Duration timeout) read,
  required String step,
  required bool Function() isCurrent,
  required void Function(StoreReadFailure failure) onFailure,
  Future<void> Function(Duration) wait = Future<void>.delayed,
  Duration firstTimeout = const Duration(seconds: 25),
  Duration retryTimeout = const Duration(seconds: 12),
  // Reopens a connection the browser may have dropped (iPhone PWA in the
  // background), before the next attempt. Otherwise every retry waits on it.
  Future<void> Function()? reconnect,
}) async {
  const delays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
  ];
  var retries = 0;
  var force = false;
  while (isCurrent()) {
    final timeout = retries == 0 && !force ? firstTimeout : retryTimeout;
    var phase = force ? 'Làm mới phiên đăng nhập' : 'Xác nhận phiên đăng nhập';
    var expired = false;
    try {
      return await (() async {
        // A long read does not give the sign-in check that long.
        await token(force).timeout(const Duration(seconds: 12));
        if (expired || !isCurrent()) {
          throw const StoreReadFailure('Phiên đăng nhập', 'cancelled');
        }
        phase = step;
        return read(timeout);
      })().timeout(
        timeout,
        onTimeout: () {
          expired = true;
          throw TimeoutException(phase);
        },
      );
    } catch (error) {
      final failure = StoreReadFailure(phase, StoreReadFailure.codeOf(error));
      if (!isCurrent()) break;
      onFailure(failure);
      if (force) throw failure;
      if (StoreReadFailure.accessDenied(failure.code)) {
        force = true;
      } else if (StoreReadFailure.temporary(failure.code) &&
          retries < delays.length) {
        if (reconnect != null) {
          try {
            await reconnect();
          } catch (_) {
            // The next attempt reports the connection state.
          }
        }
        await wait(delays[retries++]);
      } else {
        throw failure;
      }
    }
  }
  throw const StoreReadFailure('Phiên đăng nhập', 'cancelled');
}

class StoreConnectionLog {
  static const _key = 'vlxd.store-connection.log';
  static final _prefs = SharedPreferencesAsync();
  static Future<void> _pending = Future.value();
  static final _recent = <String>[];

  static void add(StoreReadFailure failure) {
    final line = '${DateTime.now().toUtc().toIso8601String()} $failure';
    _recent.add(line);
    if (_recent.length > 50) _recent.removeAt(0);
    _pending = _pending
        .then((_) async {
          final entries = [...?await _prefs.getStringList(_key), line];
          await _prefs.setStringList(
            _key,
            entries.reversed.take(50).toList().reversed.toList(),
          );
        })
        .catchError((Object _) {});
  }

  static Future<String> details(StoreReadFailure? failure) async {
    await _pending;
    List<String>? saved;
    try {
      saved = await _prefs.getStringList(_key);
    } catch (_) {}
    return [
      if (failure != null) failure.toString(),
      ...(saved ?? _recent),
    ].join('\n');
  }
}
