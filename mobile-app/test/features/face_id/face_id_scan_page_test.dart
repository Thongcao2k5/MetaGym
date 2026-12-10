import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/config/api_config.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/face_id/data/face_id_api.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_scan_page.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_settings_page.dart';
import 'package:provider/provider.dart';

class _NoCamera extends CameraPlatform {
  @override
  Future<List<CameraDescription>> availableCameras() async => [];
}

class _EnrollmentAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      '{"data":{"enrolled":true}}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FrontCamera extends CameraPlatform {
  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'front',
      lensDirection: CameraLensDirection.front,
      sensorOrientation: 90,
    ),
  ];

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();

  @override
  Future<int> createCameraWithSettings(
    CameraDescription description,
    MediaSettings settings,
  ) async => 1;

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        const CameraInitializedEvent(
          1,
          640,
          480,
          ExposureMode.auto,
          false,
          FocusMode.auto,
          false,
        ),
      );

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      StreamController<CameraErrorEvent>().stream;

  @override
  Widget buildPreview(int cameraId) =>
      const ColoredBox(key: Key('test-camera-preview'), color: Colors.black);

  @override
  Future<XFile> takePicture(int cameraId) async => XFile.fromData(
    Uint8List.fromList([1, 2, 3]),
    path: 'metagym-test-face-frame.jpg',
  );

  @override
  Future<void> dispose(int cameraId) async {}
}

void main() {
  testWidgets(
    'enrollment submits once and automatically closes after success',
    (tester) async {
      final previous = CameraPlatform.instance;
      CameraPlatform.instance = _FrontCamera();
      addTearDown(() => CameraPlatform.instance = previous);
      final existingBinding = FaceIdDeviceStore.createBinding();
      FlutterSecureStorage.setMockInitialValues({
        'face_id_device_v1_member@example.test': jsonEncode(existingBinding),
      });
      const user = AuthUser(
        id: 'member-1',
        email: 'member@example.test',
        fullName: 'Hội viên',
        role: UserRole.member,
        status: 'ACTIVE',
      );
      final session = SessionController(
        const SecureTokenStorage(),
        (_) async => user,
      );
      addTearDown(session.dispose);
      await session.authenticate(
        const AuthSession(accessToken: 'test', user: user),
      );
      final adapter = _EnrollmentAdapter();
      final api = ApiClient.withAdapter(
        config: ApiConfig.fromValues(environment: 'local'),
        adapter: adapter,
        logger: (_) {},
      );
      bool? enrolled;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionController>.value(value: session),
            Provider<ApiClient>.value(value: api),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    enrolled = await openFaceIdEnrollment(
                      context,
                      paymentId: 'payment-1',
                    );
                  },
                  child: const Text('Mở camera đăng ký'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mở camera đăng ký'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('test-camera-preview')), findsOneWidget);
      expect(find.text('Đồng ý và đăng ký khuôn mặt'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.path, '/face-id/enrollment');
      expect(adapter.requests.single.data['paymentId'], 'payment-1');
      expect(
        adapter.requests.single.data['deviceId'],
        existingBinding['deviceId'],
      );
      expect(
        adapter.requests.single.data['deviceSecret'],
        existingBinding['deviceSecret'],
      );
      expect(adapter.requests.single.data.containsKey('password'), false);
      await tester.pump(const Duration(milliseconds: 300));
      expect(enrolled, isNull);
      expect(find.text('Đăng ký khuôn mặt thành công!'), findsOneWidget);
      expect(adapter.requests, hasLength(1));
      final card = tester.getSize(find.byKey(const Key('face-id-success')));
      expect(card.width, card.height);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(enrolled, true);
      expect(adapter.requests, hasLength(1));
    },
  );

  testWidgets(
    'missing camera offers retry and cannot authorize or submit an image',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final previous = CameraPlatform.instance;
      CameraPlatform.instance = _NoCamera();
      addTearDown(() => CameraPlatform.instance = previous);
      var submissions = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: FaceIdScanPage<bool>(
            title: 'Xác nhận thanh toán',
            subtitle: 'Gói tháng · 100.000đ',
            onScan: (_) async {
              submissions++;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mở lại camera'), findsOneWidget);
      expect(
        find.text('Không mở được camera trước. Hãy kiểm tra quyền và thử lại.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byKey(const Key('face-id-scan')));
      await tester.tap(find.byKey(const Key('face-id-scan')));
      await tester.pumpAndSettle();
      expect(submissions, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Face ID login scans early and shows a compact success button', (
    tester,
  ) async {
    final previous = CameraPlatform.instance;
    CameraPlatform.instance = _FrontCamera();
    addTearDown(() => CameraPlatform.instance = previous);
    final scan = Completer<bool>();
    var submissions = 0;
    bool? returned;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () async {
                  returned = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => FaceIdScanPage<bool>(
                        title: 'Đăng nhập bằng khuôn mặt',
                        successMessage: 'Đăng nhập thành công',
                        compactSuccess: true,
                        onScan: (_) {
                          submissions++;
                          return scan.future;
                        },
                      ),
                    ),
                  );
                },
                child: const Text('Mở quét'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Mở quét'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(submissions, 1);
    scan.complete(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.byKey(const Key('face-id-success')), findsOneWidget);
    expect(find.text('Đăng nhập thành công'), findsOneWidget);
    expect(find.text('Thành công'), findsNothing);
    expect(find.byKey(const Key('test-camera-preview')), findsOneWidget);
    await tester.tap(find.byKey(const Key('face-id-success')));
    await tester.pumpAndSettle();
    expect(returned, true);
    expect(submissions, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejected presentation pauses the camera scan and offers retry', (
    tester,
  ) async {
    final previous = CameraPlatform.instance;
    CameraPlatform.instance = _FrontCamera();
    addTearDown(() => CameraPlatform.instance = previous);
    var submissions = 0;
    const message = 'Chưa xác thực được người thật.';
    await tester.pumpWidget(
      MaterialApp(
        home: FaceIdScanPage<bool>(
          title: 'Xác thực khuôn mặt',
          onScan: (_) async {
            submissions++;
            throw const ApiException(
              kind: ApiExceptionKind.validation,
              code: 'FACE_PRESENTATION_REJECTED',
              message: message,
              statusCode: 422,
            );
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text(message), findsOneWidget);
    expect(find.byKey(const Key('face-id-scan')), findsOneWidget);
    expect(find.byKey(const Key('face-id-success')), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    expect(submissions, 1);
  });
}
