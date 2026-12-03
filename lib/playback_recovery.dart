import 'bechi_api.dart';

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
          e.status == 429 ||
          [502, 503, 504].contains(e.status));
}
