import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/network/api_exception.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/profile/data/profile_service.dart';
import 'package:meta_gym_app/features/profile/presentation/profile_controller.dart';
import 'package:meta_gym_app/features/profile/presentation/profile_page.dart';
import 'package:meta_gym_app/features/profile/presentation/widgets/profile_secondary_pages.dart';
import 'package:provider/provider.dart';

const _coach = AuthUser(
  id: 'new-coach',
  email: 'coach@example.com',
  fullName: 'Coach Test',
  role: UserRole.coach,
  status: 'ACTIVE',
  profile: {
    'biography': null,
    'specialties': [],
    'qualifications': null,
    'experienceYears': 0,
    'availabilityNote': null,
  },
);

Future<ProfileController> _mount(WidgetTester tester, _Service service) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final session = SessionController(_Tokens(), (_) async => _coach);
  await session.authenticate(
    const AuthSession(accessToken: 'test', user: _coach),
  );
  final controller = ProfileController(service, session);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: session),
        ChangeNotifierProvider.value(value: controller),
      ],
      child: MaterialApp(
        theme: MetaGymTheme.dark,
        home: Scaffold(body: ProfilePage(imagePicker: _Picker())),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  testWidgets('new Coach does not invent credentials or verification', (
    tester,
  ) async {
    await _mount(tester, _Service());
    await tester.tap(find.text('Cá nhân & chuyên môn'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chuyên môn, Bằng cấp & Liên hệ'));
    await tester.pumpAndSettle();
    final page = tester.widget<CoachProfileDetailPage>(
      find.byType(CoachProfileDetailPage),
    );
    expect(page.biography, isEmpty);
    expect(page.specialties, isEmpty);
    expect(page.qualifications, isEmpty);
    expect(page.availabilityNote, isEmpty);
    expect(page.experienceYears, 0);
    expect(find.text('● Đã xác thực'), findsNothing);
    expect(find.textContaining('CPT NASM'), findsNothing);
  });

  testWidgets('avatar waits for foreground profile refresh then uploads', (
    tester,
  ) async {
    final service = _Service();
    final controller = await _mount(tester, service);
    service.profileLoad = Completer<AuthUser>();
    final loading = controller.load();
    await tester.tap(find.byKey(const Key('profile-avatar-btn')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Chọn từ thư viện ảnh'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(service.uploads, 0);
    expect(find.text('Đã cập nhật ảnh đại diện'), findsNothing);
    service.profileLoad!.complete(_coach);
    await loading;
    await tester.pump();
    expect(service.uploads, 1);
    expect(
      find.descendant(
        of: find.byKey(const Key('profile-avatar-btn')),
        matching: find.byType(Image),
      ),
      findsNothing,
    );
    service.upload.complete(_coach);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('profile-avatar-btn')),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    expect(find.text('Đã cập nhật ảnh đại diện'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('busy profile cannot report avatar upload success', (
    tester,
  ) async {
    final service = _Service();
    final controller = await _mount(tester, service);
    controller.isBusy = true;
    await tester.tap(find.byKey(const Key('profile-avatar-btn')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Chọn từ thư viện ảnh'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    controller.isBusy = false;
    expect(service.uploads, 0);
    expect(find.text('Đã cập nhật ảnh đại diện'), findsNothing);
    expect(
      find.text('Chưa lưu được ảnh đại diện. Vui lòng thử lại.'),
      findsOneWidget,
    );
  });

  testWidgets('failed avatar removal retains the saved image', (tester) async {
    final service = _Service();
    await _mount(tester, service);
    service.upload.complete(_coach);
    await tester.tap(find.byKey(const Key('profile-avatar-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn từ thư viện ảnh'));
    await tester.pumpAndSettle();
    final avatar = find.descendant(
      of: find.byKey(const Key('profile-avatar-btn')),
      matching: find.byType(Image),
    );
    expect(avatar, findsOneWidget);
    await tester.tap(find.byKey(const Key('profile-avatar-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa ảnh đại diện hiện tại'));
    await tester.pumpAndSettle();
    expect(avatar, findsOneWidget);
    expect(find.text('Không thể gỡ ảnh lúc này'), findsOneWidget);
    expect(find.textContaining('Đã gỡ ảnh đại diện'), findsNothing);
  });

  for (final failure in [false, true]) {
    testWidgets(
      'avatar ${failure ? 'failure keeps previous image and reports error' : 'waits for server before success'}',
      (tester) async {
        final service = _Service();
        await _mount(tester, service);
        await tester.tap(find.byKey(const Key('profile-avatar-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Chọn từ thư viện ảnh'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(service.uploads, 1);
        expect(find.text('Đã cập nhật ảnh đại diện'), findsNothing);
        if (failure) {
          service.upload.completeError(
            const ApiException(
              kind: ApiExceptionKind.server,
              statusCode: 503,
              code: 'UNAVAILABLE',
              message: 'Không tải được ảnh lên máy chủ',
            ),
          );
        } else {
          service.upload.complete(_coach);
        }
        await tester.pumpAndSettle();
        expect(find.text('Đã cập nhật ảnh đại diện'), findsNothing);
        final avatarImg = find.descendant(
          of: find.byKey(const Key('profile-avatar-btn')),
          matching: find.byType(Image),
        );
        if (failure) {
          expect(find.text('Không tải được ảnh lên máy chủ'), findsOneWidget);
          expect(avatarImg, findsNothing);
        } else {
          expect(avatarImg, findsOneWidget);
          expect(find.byType(SnackBar), findsNothing);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('successful avatar removal restores initials without toast', (
    tester,
  ) async {
    final service = _Service(allowDelete: true);
    await _mount(tester, service);
    service.upload.complete(_coach);
    await tester.tap(find.byKey(const Key('profile-avatar-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn từ thư viện ảnh'));
    await tester.pumpAndSettle();
    final avatar = find.descendant(
      of: find.byKey(const Key('profile-avatar-btn')),
      matching: find.byType(Image),
    );
    expect(avatar, findsOneWidget);
    await tester.tap(find.byKey(const Key('profile-avatar-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa ảnh đại diện hiện tại'));
    await tester.pumpAndSettle();
    expect(avatar, findsNothing);
    expect(find.textContaining('Đã gỡ ảnh đại diện'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _Service implements ProfileService {
  _Service({this.allowDelete = false});

  final bool allowDelete;
  int uploads = 0;
  Completer<AuthUser>? profileLoad;
  final upload = Completer<AuthUser>();
  @override
  Future<AuthUser> getProfile() async =>
      profileLoad == null ? _coach : await profileLoad!.future;
  @override
  Future<AuthUser> uploadAvatar(Uint8List bytes) {
    uploads++;
    return upload.future;
  }

  @override
  Future<AuthUser> deleteAvatar() async {
    if (allowDelete) return _coach;
    throw const ApiException(
      kind: ApiExceptionKind.server,
      message: 'Không thể gỡ ảnh lúc này',
    );
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Tokens implements TokenStorage {
  String? token;
  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String value) async {
    token = value;
  }

  @override
  Future<void> delete() async {
    token = null;
  }
}

class _Picker extends ImagePicker {
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => XFile.fromData(
    File('android/app/src/main/res/mipmap-mdpi/ic_launcher.png')
        .readAsBytesSync(),
    mimeType: 'image/png',
    name: 'avatar.png',
  );
}
