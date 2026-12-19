import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/dev/workbench/flow_workbench_config.dart';

void main() {
  test('API, workbench and offline demo agree on the build environment', () {
    const env = String.fromEnvironment(
      'APP_ENV',
      defaultValue: kIsWeb ? 'local' : 'emulator',
    );
    final enabled = env == 'local' || env == 'emulator';
    expect(FlowWorkbenchConfig.enabled, enabled);
    final config = ApiConfig.fromEnvironment();
    expect(config.environment.name, env);
    if (!enabled) expect(config.baseUrl.scheme, 'https');
    final client = ApiClient(
      config: config,
      enableLocalDemoMode: true,
      enableOfflineCache: false,
    );
    expect(client.isLocalDemoMode, enabled);
    if (!enabled) {
      expect(ApiClient.localDemoFromEnvironment, isFalse);
    }
  });
}
