import 'package:flutter/foundation.dart';

abstract final class FlowWorkbenchConfig {
  static const _environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: kDebugMode ? 'emulator' : 'production',
  );
  static const enabled = _environment == 'emulator' || _environment == 'local';
}
