import 'package:flutter/foundation.dart';

/// Verbose console logs. Left off even in debug — they jank wireless `flutter run`.
const bool kVerboseAppLogs = false;

void appLog(String message) {
  if (kVerboseAppLogs) {
    debugPrint(message);
  }
}
