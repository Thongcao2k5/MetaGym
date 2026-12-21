import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;

enum AppEnvironment { local, emulator, production }

class ApiConfig {
  const ApiConfig._({required this.environment, required this.baseUrl});

  final AppEnvironment environment;
  final Uri baseUrl;

  static const buildEnvironment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: kDebugMode ? (kIsWeb ? 'local' : 'emulator') : 'production',
  );

  factory ApiConfig.fromEnvironment() {
    const env = buildEnvironment;
    const override = String.fromEnvironment('API_BASE_URL');
    return ApiConfig.fromValues(
      environment: env,
      baseUrlOverride:
          override.isEmpty && env.trim().toLowerCase() == 'production'
          ? 'https://metagym-api.onrender.com/api/v1'
          : override,
    );
  }

  factory ApiConfig.fromValues({
    required String environment,
    String baseUrlOverride = '',
  }) {
    final appEnvironment = switch (environment.trim().toLowerCase()) {
      'local' => AppEnvironment.local,
      'emulator' => AppEnvironment.emulator,
      'production' => AppEnvironment.production,
      _ => throw ArgumentError.value(
        environment,
        'environment',
        'Chỉ hỗ trợ local, emulator hoặc production.',
      ),
    };

    final override = baseUrlOverride.trim();
    final defaultUrl = switch (appEnvironment) {
      AppEnvironment.local => 'http://127.0.0.1:3000/api/v1',
      AppEnvironment.emulator => 'http://10.0.2.2:3000/api/v1',
      AppEnvironment.production => '',
    };
    final value = override.isEmpty ? defaultUrl : override;
    final uri = Uri.tryParse(value.replaceAll(RegExp(r'/+$'), ''));

    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      throw ArgumentError.value(
        baseUrlOverride,
        'baseUrlOverride',
        'API_BASE_URL phải là URL tuyệt đối.',
      );
    }
    if (appEnvironment == AppEnvironment.production && uri.scheme != 'https') {
      throw ArgumentError.value(
        baseUrlOverride,
        'baseUrlOverride',
        'Production bắt buộc dùng HTTPS.',
      );
    }

    return ApiConfig._(environment: appEnvironment, baseUrl: uri);
  }
}
