import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/dev/workbench/flow_workbench_config.dart';

void main() {
  test('production disables the workbench and explicit offline demo', () {
    const env = String.fromEnvironment('APP_ENV', defaultValue: 'emulator');
    final enabled = env == 'local' || env == 'emulator';
    expect(FlowWorkbenchConfig.enabled, enabled);
    final client = ApiClient(
      config: ApiConfig.fromEnvironment(),
      enableLocalDemoMode: true,
      enableOfflineCache: false,
    );
    expect(client.isLocalDemoMode, enabled);
    if (!enabled) {
      expect(ApiClient.localDemoFromEnvironment, isFalse);
    }
  });
}
