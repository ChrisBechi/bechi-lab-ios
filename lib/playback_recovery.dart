import 'bechi_api.dart';

/// The initial timestamp can be the saved seek point of a frozen decoder.
class PlaybackStart {
  Duration? _first;
  bool advanced = false;
  bool retried = false;

  void reset() {
    _first = null;
    advanced = retried = false;
  }

  bool observe(Duration position) {
    final previous = _first;
    if (previous == null || position < previous) {
      _first = position;
    } else if (position - previous >= const Duration(milliseconds: 200)) {
      advanced = true;
    }
    return advanced;
  }

  bool needsRestart(Duration sinceAdvance) {
    if (advanced || retried || sinceAdvance < const Duration(seconds: 5)) {
      return false;
    }
    retried = true;
    return true;
  }
}

/// A permission or verification screen belongs to the user, not the retry loop.
bool canSwitchSource(Object failure) {
  if (failure is ApiFailure &&
      const {401, 403, 429, 451}.contains(failure.status)) {
    return false;
  }
  final reason = failure is ApiFailure
      ? '${failure.code} ${failure.message}'
      : failure.toString();
  return !RegExp(
    r'CANCEL|ABORT|AUTH|AUTORIZ|PERMISS|CREDENTIAL|ACCESS_DENIED|FORBIDDEN|CAPTCHA|VERIFICA|DRM|LICEN[CSÇ]|RATE_LIMIT|SOURCE_WAIT|MEDIA_PREPARING|INTERACTION|LOGIN|PIN_REQUIRED|\b(?:401|403|429|451)\b',
    caseSensitive: false,
  ).hasMatch(reason);
}

/// No retries for verification, permission, DRM or absent-media failures.
class PlaybackRecovery {
  int attempts = 0;
  bool running = false;
  bool eligible(Object failure) =>
      failure is ApiFailure && PersonalRecoveryCodes.transient(failure);
  Duration? next(Object failure) {
    if (running || !eligible(failure) || attempts >= 3) return null;
    return Duration(seconds: [1, 3, 7][attempts++]);
  }

  void reset() {
    attempts = 0;
  }
}

class PersonalRecoveryCodes {
  static bool transient(ApiFailure e) =>
      e.status != 429 &&
      e.code != 'SOURCE_WAIT' &&
      !RegExp(
        r'VERIFICATION|CAPTCHA|DRM|CREDENTIAL|CANCELLED|UNAVAILABLE|ACCESS|FORMAT',
      ).hasMatch(e.code) &&
      ([
            'NETWORK',
            'TIMEOUT',
            'SOURCE_TIMEOUT',
            'SOURCE_READ',
            'MEDIA_PREPARING',
            'LIVE_CONNECTION',
          ].contains(e.code) ||
          [502, 503, 504].contains(e.status));
}
