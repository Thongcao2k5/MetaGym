import 'package:meta_gym_app/core/config/api_config.dart';

abstract final class FlowWorkbenchConfig {
  static const enabled =
      ApiConfig.buildEnvironment == 'emulator' ||
      ApiConfig.buildEnvironment == 'local';
}
