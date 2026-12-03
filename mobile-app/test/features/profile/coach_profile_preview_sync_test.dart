import 'dart:typed_data' show Uint8List;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/storage/token_storage.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/theme/meta_gym_icons.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_glass_surface.dart';
import 'package:meta_gym_app/core/widgets/meta_gym_icon.dart';
import 'package:meta_gym_app/features/auth/domain/auth_models.dart';
import 'package:meta_gym_app/features/auth/presentation/session_controller.dart';
import 'package:meta_gym_app/features/coaching/data/coach_members_service.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_member_models.dart';
import 'package:meta_gym_app/features/coaching/domain/coach_outcome_models.dart';
import 'package:meta_gym_app/features/coaching/presentation/coaching_ui.dart';
import 'package:meta_gym_app/features/profile/data/profile_service.dart';
import 'package:meta_gym_app/features/profile/presentation/profile_controller.dart';
import 'package:meta_gym_app/features/profile/presentation/profile_page.dart';
import 'package:meta_gym_app/features/profile/presentation/widgets/coach_account_info_page.dart';
import 'package:meta_gym_app/features/profile/presentation/widgets/profile_secondary_pages.dart';
import 'package:meta_gym_app/features/profile/presentation/widgets/profile_shared_widgets.dart';
import 'package:provider/provider.dart';

void main() {
  const coachUser = AuthUser(
    id: 'coach-1',
    email: 'coach.nam@metagym.vn',
    fullName: 'Lê Hoàng Nam',
    phone: '0912 345 678',
    role: UserRole.coach,
    status: 'ACTIVE',
    profile: {
      'biography':
          'Chuyên gia Hypertrophy và tái cấu trúc hình thể với hơn 6 năm kinh nghiệm.',
      'specialties': ['Hypertrophy', 'Sức mạnh', 'Giảm mỡ bền vững'],
      'qualifications': 'NASM-CPT · Precision Nutrition Level 1',
      'experienceYears': 6,
      'availabilityNote': 'Thứ 2 – Thứ 7 · 06:00 – 20:00',
    },
  );

  group('6.1 ProfilePage (Coach) & 6.2 CoachProfileDetailPage sync', () {
    testWidgets(
      '6.1 ProfilePage Coach matches preview 6.1, Spatial Glass background, Member cards, and opens 6.2 Hero',
      (tester) async {
        tester.view.physicalSize = const Size(393, 852);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final session = await _createSession(coachUser);
        final service = _FakeCoachProfileService(coachUser);
        final controller = ProfileController(service, session);
        final membersService = _FakeCoachMembersService(activeCount: 6);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SessionController>.value(value: session),
              ChangeNotifierProvider<ProfileController>.value(
                value: controller,
              ),
              Provider<CoachMembersService>.value(value: membersService),
            ],
            child: MaterialApp(
              theme: MetaGymTheme.dark,
              home: const ProfilePage(coachMode: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Preview Background & Brand Header
        expect(find.byType(MetaGymBackground), findsOneWidget);
        expect(find.text('META GYM · COACH'), findsOneWidget);
        expect(find.text('Hồ sơ cá nhân'), findsOneWidget);
        expect(
          find.text('Tài khoản & thiết lập huấn luyện viên'),
          findsOneWidget,
        );

        // Hero Card (Warm Smoked Glass + Avatar LN vàng #F5B041 + Đang nhận lịch)
        expect(find.byType(MetaGymHeroGlassCard), findsOneWidget);
        expect(find.text('LN'), findsOneWidget);
        expect(find.text('Lê Hoàng Nam'), findsOneWidget);
        expect(find.text('Huấn luyện viên'), findsOneWidget);
        expect(find.text('● Đang nhận lịch'), findsOneWidget);
        expect(find.text('coach.nam@metagym.vn'), findsOneWidget);
        expect(find.text('0912 345 678'), findsOneWidget);

        // Verify Member-style Warm Smoked Card fill on accordion cards
        final accordionFinder = find.byType(ProfileAccordionCard).first;
        final accordionContainer = tester.widget<Container>(
          find
              .descendant(
                of: accordionFinder,
                matching: find.byType(Container),
              )
              .first,
        );
        final decoration = accordionContainer.decoration as BoxDecoration;
        expect(decoration.color, MetaGymWarmGlassTokens.cardFill);

        // Verify Coach SVG icons
        final iconAssets = tester
            .widgetList<MetaGymIcon>(find.byType(MetaGymIcon))
            .map((e) => e.asset)
            .toList();
        expect(iconAssets, contains(MetaGymIcons.settingPersonalInfo));
        expect(iconAssets, contains(MetaGymIcons.coachAchievement));
        expect(iconAssets, contains(MetaGymIcons.settingSecurityShield));
        expect(iconAssets, contains(MetaGymIcons.settingLogout));

        // Group 1: Cá nhân & chuyên môn (1 mục theo preview 6.1)
        await tester.tap(find.text('Cá nhân & chuyên môn'));
        await tester.pumpAndSettle();
        expect(find.text('Thông tin cá nhân'), findsNothing);
        expect(find.text('Chuyên môn, Bằng cấp & Liên hệ'), findsOneWidget);
        expect(find.text('6 năm'), findsOneWidget);

        // Group 2: Công việc & giảng dạy (7 streamlined Coach destinations + 6/8 live badge)
        expect(find.text('7'), findsOneWidget);
        await tester.tap(find.text('Công việc & giảng dạy'));
        await tester.pumpAndSettle();
        expect(find.text('Hội viên đang phụ trách'), findsOneWidget);
        expect(find.text('6/8'), findsOneWidget);
        expect(find.text('Lịch dạy & buổi hẹn'), findsOneWidget);
        expect(find.text('Lịch làm việc cố định (Tuần)'), findsOneWidget);
        expect(find.text('Chặn khung giờ bận'), findsOneWidget);
        expect(find.text('Giáo án'), findsOneWidget);
        expect(find.text('Lịch sử buổi dạy'), findsOneWidget);
        expect(find.text('Gói PT & Bảng giá'), findsOneWidget);
        expect(find.text('Giáo án tập luyện'), findsNothing);
        expect(find.text('Thực đơn 7 ngày'), findsNothing);
        expect(find.text('Tin nhắn học viên'), findsNothing);
        expect(find.text('Cuộc gọi 1:1 học viên'), findsNothing);
        expect(find.text('Trợ lý AI Coach'), findsNothing);
        expect(find.text('Phòng gym & Thiết bị'), findsNothing);

        // Group 3: Tài khoản & bảo mật (no Member-only Quyền riêng tư)
        await tester.scrollUntilVisible(
          find.text('Tài khoản & bảo mật'),
          200,
        );
        await tester.ensureVisible(find.text('Tài khoản & bảo mật'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tài khoản & bảo mật'));
        await tester.pumpAndSettle();
        expect(find.text('Thông báo Coach'), findsOneWidget);
        expect(find.text('Bảo mật & Đổi mật khẩu'), findsOneWidget);
        expect(find.text('Cài đặt ứng dụng'), findsOneWidget);
        expect(find.text('Phòng tập & Hỗ trợ'), findsOneWidget);
        expect(find.text('Quyền riêng tư & Chia sẻ'), findsNothing);

        // Coach Sign-out confirmation modal matches preview 6.1
        await tester.scrollUntilVisible(
          find.byKey(const Key('profile-sign-out-btn')),
          250,
        );
        await tester.tap(find.byKey(const Key('profile-sign-out-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Đăng xuất tài khoản Coach?'), findsOneWidget);
        expect(
          find.text(
            'Bạn sẽ cần đăng nhập lại để điểm danh ca dạy, cập nhật giáo án và nhận thông báo từ học viên.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Hủy'));
        await tester.pumpAndSettle();

        // Tapping Hero Card opens CoachAccountInfoPage (separated from 6.2 public profile)
        await tester.scrollUntilVisible(
          find.byKey(const Key('profile-hero-card')),
          -300,
        );
        await tester.tap(find.byKey(const Key('profile-hero-card')));
        await tester.pumpAndSettle();
        expect(find.byType(CoachAccountInfoPage), findsOneWidget);
        expect(find.byType(CoachProfileDetailPage), findsNothing);
        expect(find.text('Thông tin tài khoản'), findsOneWidget);
        expect(find.text('coach.nam@metagym.vn'), findsOneWidget);
        expect(find.text('Huấn luyện viên'), findsOneWidget);
        expect(find.text('● Đang nhận lịch'), findsOneWidget);
        expect(
          find.byKey(const Key('coach-account-avatar-btn')),
          findsOneWidget,
        );
        expect(find.text('Học viên phụ trách'), findsNothing);
        expect(find.text('Đổi ảnh đại diện'), findsNothing);
        final cards = tester.widgetList<MetaGymGlassCard>(
          find.descendant(
            of: find.byType(CoachAccountInfoPage),
            matching: find.byType(MetaGymGlassCard),
          ),
        );
        expect(cards, isNotEmpty);
        for (final card in cards) {
          expect(card.solid, isFalse);
        }
        expect(
          find.byKey(const Key('profile-subpage-bottom-dock')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.tap(find.byTooltip('Quay lại').first);
        await tester.pumpAndSettle();

        // Tapping Cá nhân & chuyên môn -> Chuyên môn, Bằng cấp & Liên hệ opens CoachProfileDetailPage (6.2)
        await tester.scrollUntilVisible(
          find.text('Cá nhân & chuyên môn'),
          200,
        );
        await tester.ensureVisible(find.text('Cá nhân & chuyên môn'));
        await tester.tap(find.text('Cá nhân & chuyên môn'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.text('Chuyên môn, Bằng cấp & Liên hệ'),
        );
        await tester.tap(find.text('Chuyên môn, Bằng cấp & Liên hệ'));
        await tester.pumpAndSettle();
        expect(find.byType(CoachProfileDetailPage), findsOneWidget);
        expect(find.text('Hồ sơ công khai với Hội viên'), findsOneWidget);
        expect(find.text('● Đã xác thực'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CoachAccountInfoPage validates name and patches fullName and phone via PATCH /users/me without Member fields',
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final session = await _createSession(coachUser);
        final service = _FakeCoachProfileService(coachUser);
        final controller = ProfileController(service, session);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SessionController>.value(value: session),
              ChangeNotifierProvider<ProfileController>.value(
                value: controller,
              ),
              Provider<CoachMembersService>.value(
                value: _FakeCoachMembersService(activeCount: 6),
              ),
            ],
            child: MaterialApp(
              theme: MetaGymTheme.dark,
              home: const ProfilePage(coachMode: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('profile-hero-card')));
        await tester.pumpAndSettle();
        expect(find.byType(CoachAccountInfoPage), findsOneWidget);

        final nameField = find.descendant(
          of: find.byKey(const Key('coach-account-name-field')),
          matching: find.byType(TextField),
        );
        await tester.enterText(nameField, 'A');
        await tester.tap(find.byKey(const Key('coach-account-save-btn')));
        await tester.pumpAndSettle();
        expect(find.byType(CoachAccountInfoPage), findsOneWidget);
        expect(service.lastUpdate, isNull);
        expect(find.text('Họ và tên cần ít nhất 2 ký tự'), findsWidgets);
        ScaffoldMessenger.of(
          tester.element(find.byType(CoachAccountInfoPage)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        await tester.enterText(nameField, 'Lê Hoàng Nam Coach');
        final phoneField = find.descendant(
          of: find.byKey(const Key('coach-account-phone-field')),
          matching: find.byType(TextField),
        );
        await tester.enterText(phoneField, '0988777666');
        final bioField = find.descendant(
          of: find.byKey(const Key('coach-account-bio-field')),
          matching: find.byType(TextField),
        );
        await tester.ensureVisible(bioField);
        await tester.enterText(bioField, 'Chuyên gia Hypertrophy & Sức mạnh');
        expect(find.text('Ảnh đã cấp quyền trên thiết bị:'), findsNothing);
        await tester.tap(find.byKey(const Key('coach-account-save-btn')));
        await tester.pumpAndSettle();

        expect(find.byType(CoachAccountInfoPage), findsNothing);
        expect(service.lastUpdate, {
          'fullName': 'Lê Hoàng Nam Coach',
          'phone': '0988777666',
          'biography': 'Chuyên gia Hypertrophy & Sức mạnh',
        });
        expect(service.lastUpdate!.containsKey('gender'), isFalse);
        expect(service.lastUpdate!.containsKey('dateOfBirth'), isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '6.2 CoachProfileDetailPage toggles specialty chips, validates name, and patches /users/me',
      (tester) async {
        tester.view.physicalSize = const Size(393, 852);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final session = await _createSession(coachUser);
        final service = _FakeCoachProfileService(coachUser);
        final controller = ProfileController(service, session);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SessionController>.value(value: session),
              ChangeNotifierProvider<ProfileController>.value(
                value: controller,
              ),
            ],
            child: MaterialApp(
              theme: MetaGymTheme.dark,
              home: const ProfilePage(coachMode: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Cá nhân & chuyên môn'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Chuyên môn, Bằng cấp & Liên hệ'));
        await tester.pumpAndSettle();

        expect(find.byType(CoachProfileDetailPage), findsOneWidget);
        expect(find.byType(CoachSpecialtyGrid), findsOneWidget);
        expect(find.text('Chuyên môn'), findsWidgets);
        expect(find.text('Chuyên môn & Lịch dạy'), findsNothing);
        expect(find.byKey(const Key('coach-pro-name-field')), findsNothing);
        expect(find.byKey(const Key('coach-pro-phone-field')), findsNothing);
        expect(find.byKey(const Key('coach-pro-bio-field')), findsNothing);
        expect(
          find.byKey(const Key('coach-pro-specialties-field')),
          findsNothing,
        );
        expect(find.byKey(const Key('coach-pro-avail-field')), findsNothing);
        expect(
          find.byKey(const Key('coach-pro-fixed-schedule-card')),
          findsOneWidget,
        );
        expect(find.text('Liên kết nhanh lịch dạy'), findsNothing);
        expect(find.byKey(const Key('coach-pro-open-sessions')), findsNothing);
        expect(find.byKey(const Key('coach-pro-open-workweek')), findsNothing);
        expect(find.byKey(const Key('coach-pro-open-blocks')), findsNothing);
        expect(find.byType(MetaGymHeroGlassCard), findsOneWidget);
        expect(find.byType(MetaGymMetricPanel), findsNWidgets(3));
        expect(find.text('6 năm'), findsNWidgets(2));
        expect(
          find.descendant(
            of: find.byKey(const Key('coach-pro-years-pill')),
            matching: find.text('6 năm'),
          ),
          findsOneWidget,
        );
        expect(find.text('3 mục'), findsOneWidget);
        expect(find.text('90 phút'), findsOneWidget);

        // Toggle Powerbuilding pill ON -> updates count pill to 4 mục
        await tester.ensureVisible(find.text('Powerbuilding'));
        await tester.tap(find.text('Powerbuilding'));
        await tester.pumpAndSettle();
        expect(find.text('4 mục'), findsOneWidget);

        // Compact inline custom specialty input adds Kettlebell -> 5 mục
        final specInput = find.byKey(const Key('coach-pro-specialty-input'));
        final specAddBtn = find.byKey(
          const Key('coach-pro-specialty-add-btn'),
        );
        await tester.ensureVisible(specAddBtn);
        await tester.enterText(specInput, 'Kettlebell');
        await tester.pumpAndSettle();
        await tester.tap(specAddBtn);
        await tester.pumpAndSettle();
        expect(find.text('5 mục'), findsOneWidget);
        expect(find.text('Kettlebell'), findsOneWidget);
        expect(tester.widget<TextField>(specInput).controller?.text, isEmpty);

        final saveButton = tester.widget<FilledButton>(
          find.byKey(const Key('coach-pro-save-btn')),
        );
        expect(
          saveButton.style!.backgroundColor!.resolve({}),
          MetaGymTheme.brandOrangeAccessible,
        );

        // Structured Certificates card: shows 2 parsed certificates, supports add & remove
        expect(find.text('NASM-CPT'), findsOneWidget);
        expect(find.text('Precision Nutrition Level 1'), findsOneWidget);

        final certInput = find.byKey(const Key('coach-pro-cert-input'));
        final certAddBtn = find.byKey(const Key('coach-pro-cert-add-btn'));
        await tester.scrollUntilVisible(
          certAddBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(certInput, 'ACE Personal Trainer 2024');
        await tester.pumpAndSettle();
        await tester.ensureVisible(certAddBtn);
        await tester.pumpAndSettle();
        await tester.tap(certAddBtn);
        await tester.pumpAndSettle();
        expect(find.text('ACE Personal Trainer 2024'), findsOneWidget);
        expect(
          tester.widget<TextField>(certInput).controller?.text,
          isEmpty,
        );

        final removeSecondCert = find.byKey(
          const Key('coach-pro-remove-cert-1'),
        );
        await tester.ensureVisible(removeSecondCert);
        await tester.tap(removeSecondCert);
        await tester.pumpAndSettle();
        expect(find.text('Precision Nutrition Level 1'), findsNothing);

        await tester.scrollUntilVisible(
          find.byKey(const Key('coach-pro-fixed-schedule-card')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Thứ 2 – Thứ 7 · 06:00 – 20:00'), findsOneWidget);

        await tester.tap(find.byKey(const Key('coach-pro-save-btn')));
        await tester.pumpAndSettle();

        expect(find.byType(CoachProfileDetailPage), findsNothing);
        expect(service.lastUpdate?['fullName'], isNull);
        expect(service.lastUpdate?['phone'], isNull);
        expect(service.lastUpdate?['biography'], isNull);
        expect(
          service.lastUpdate?['qualifications'],
          'NASM-CPT · ACE Personal Trainer 2024',
        );
        expect(
          service.lastUpdate?['availabilityNote'],
          'Thứ 2 – Thứ 7 · 06:00 – 20:00',
        );
        expect(
          service.lastUpdate?['specialties'],
          allOf(contains('Powerbuilding'), contains('Kettlebell')),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '6.2 CoachProfileDetailPage syncs fixed teaching hours from loadWorkSchedule (weekly work schedule)',
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        String? savedAvailability;
        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            home: CoachProfileDetailPage(
              coachId: 'coach-1',
              biography: 'Bio',
              specialties: const ['Hypertrophy'],
              qualifications: 'NASM-CPT',
              experienceYears: 5,
              availabilityNote: 'Ghi chú cũ',
              initialPublicOutcomes: const <CoachOutcomeCase>[],
              loadWorkSchedule: () async => [
                for (var wd = 1; wd <= 6; wd++)
                  {
                    'weekday': wd,
                    'starts': const ['06:00', '07:30', '09:00', '10:30'],
                  },
              ],
              onSave: (_, _, _, _, avail) async {
                savedAvailability = avail;
                return true;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('coach-pro-fixed-schedule-card')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('Khung giờ dạy cố định'), findsOneWidget);
        expect(find.text('Theo lịch tuần'), findsOneWidget);
        expect(find.text('Thứ 2 – Thứ 7'), findsOneWidget);
        expect(find.text('06:00 – 12:00'), findsOneWidget);
        expect(find.text('6 ngày/tuần · 24 ca 90 phút'), findsOneWidget);

        await tester.tap(find.byKey(const Key('coach-pro-save-btn')));
        await tester.pumpAndSettle();
        expect(savedAvailability, 'Thứ 2 – Thứ 7 · 06:00 – 12:00');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '6.2 CoachProfileDetailPage loads, renders photos, retries errors and refreshes public CoachOutcomeCase items',
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var loadCalls = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            home: CoachProfileDetailPage(
              coachId: 'coach-1',
              biography: 'Bio',
              specialties: const ['Hypertrophy'],
              qualifications: 'NASM-CPT',
              experienceYears: 5,
              availabilityNote: 'Thứ 2 – Thứ 6',
              loadPublicOutcomes: () async {
                loadCalls++;
                if (loadCalls == 1) {
                  throw Exception('network');
                }
                if (loadCalls == 2) {
                  return const [
                    CoachOutcomeCase(
                      id: 'out-1',
                      coachId: 'coach-1',
                      goal: 'Giảm mỡ bụng & tăng cơ',
                      durationWeeks: 12,
                      beforeWeightKg: 78,
                      afterWeightKg: 70,
                      beforeBodyFatPercent: 24,
                      afterBodyFatPercent: 16.5,
                      beforePhotoUrl: '/api/v1/coach-outcomes/out-1/photos/before',
                      afterPhotoUrl: '/api/v1/coach-outcomes/out-1/photos/after',
                      allowRealName: true,
                      studentName: 'Nguyễn Văn An',
                      studentInitials: 'NA',
                      status: 'APPROVED',
                    ),
                  ];
                }
                return const [
                  CoachOutcomeCase(
                    id: 'out-1',
                    coachId: 'coach-1',
                    goal: 'Giảm mỡ bụng & tăng cơ',
                    durationWeeks: 12,
                    beforeWeightKg: 78,
                    afterWeightKg: 70,
                    beforeBodyFatPercent: 24,
                    afterBodyFatPercent: 16.5,
                    beforePhotoUrl: '/api/v1/coach-outcomes/out-1/photos/before',
                    afterPhotoUrl: '/api/v1/coach-outcomes/out-1/photos/after',
                    allowRealName: true,
                    studentName: 'Nguyễn Văn An',
                    studentInitials: 'NA',
                    status: 'APPROVED',
                  ),
                  CoachOutcomeCase(
                    id: 'out-2',
                    coachId: 'coach-1',
                    goal: 'Tăng cơ lưng vai',
                    durationWeeks: 8,
                    beforeWeightKg: 60,
                    afterWeightKg: 65,
                    allowRealName: false,
                    studentName: 'Học viên ẩn danh',
                    studentInitials: 'HV',
                    status: 'APPROVED',
                  ),
                ];
              },
              onSave: (_, _, _, _, _) async => true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Thành tích công khai'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // First call failed -> shows inline error + Thử lại
        expect(find.text('Không tải được thành tích công khai.'), findsOneWidget);
        await tester.ensureVisible(find.text('Thử lại'));
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();

        expect(find.text('Thành tích công khai'), findsOneWidget);
        expect(find.text('1 ca'), findsOneWidget);
        expect(find.text('Nguyễn Văn An'), findsOneWidget);
        expect(find.text('Mục tiêu: Giảm mỡ bụng & tăng cơ'), findsOneWidget);
        expect(find.text('12 tuần'), findsOneWidget);
        expect(find.text('Cân nặng: 78 → 70 kg'), findsOneWidget);
        expect(find.text('Mỡ: 24% → 16,5%'), findsOneWidget);
        expect(find.byType(CoachingProtectedImage), findsNWidgets(2));
        expect(find.text('Ảnh trước'), findsOneWidget);
        expect(find.text('Ảnh sau'), findsOneWidget);
        expect(find.text('● Đã được học viên đồng ý công khai'), findsOneWidget);

        // Reload button fetches newly approved second outcome
        await tester.ensureVisible(
          find.byKey(const Key('coach-pro-refresh-outcomes-btn')),
        );
        await tester.tap(find.byKey(const Key('coach-pro-refresh-outcomes-btn')));
        await tester.pumpAndSettle();
        expect(find.text('2 ca'), findsOneWidget);
        expect(find.text('Học viên ẩn danh'), findsOneWidget);
        expect(find.text('Mục tiêu: Tăng cơ lưng vai'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    for (final brightness in [Brightness.dark, Brightness.light]) {
      for (final width in [375.0, 768.0]) {
        testWidgets(
          'Coach 6.1 & 6.2 render cleanly at width=$width brightness=$brightness scale=1.3',
          (tester) async {
            tester.view.physicalSize = Size(width, 900);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final theme = brightness == Brightness.dark
                ? MetaGymTheme.dark
                : MetaGymTheme.light;

            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(1.3),
                    disableAnimations: true,
                  ),
                  child: child!,
                ),
                home: const ProfilePage(coachMode: true),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.byType(BackdropFilter), findsNothing);
            expect(tester.takeException(), isNull);

            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(1.3),
                    disableAnimations: true,
                  ),
                  child: child!,
                ),
                home: CoachAccountInfoPage(
                  fullName: 'Lê Hoàng Nam',
                  email: 'coach.nam@metagym.vn',
                  phone: '0912 345 678',
                  status: 'ACTIVE',
                  initials: 'LN',
                  avatarBytes: null,
                  allowedPhotos: const [],
                  accessMode: PhotoAccessMode.denied,
                  onSave: (_, _, _, _) async => true,
                  onRequestPermission: () async => PhotoAccessMode.denied,
                  onLoadNativePhotos: () async => const [],
                  onShowToast: (_, {isError = false}) {},
                  onOpenProfessionalProfile: () {},
                  onOpenSecurity: () {},
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.byType(BackdropFilter), findsNothing);
            expect(tester.takeException(), isNull);

            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(1.3),
                    disableAnimations: true,
                  ),
                  child: child!,
                ),
                home: CoachProfileDetailPage(
                  initialFullName: 'Lê Hoàng Nam',
                  initialPhone: '0912 345 678',
                  biography: 'Huấn luyện viên Hypertrophy & Phục hồi',
                  specialties: const ['Hypertrophy', 'Sức mạnh'],
                  qualifications: 'NASM-CPT · Precision Nutrition Level 1',
                  experienceYears: 6,
                  availabilityNote: 'Thứ 2 – Thứ 7 · 06:00 – 20:00',
                  initialPublicOutcomes: const [
                    CoachOutcomeCase(
                      id: 'out-matrix',
                      coachId: 'coach-1',
                      goal: 'Tăng cơ gọn dáng',
                      durationWeeks: 10,
                      beforeWeightKg: 64,
                      afterWeightKg: 68.5,
                      allowRealName: false,
                      studentName: 'Học viên ẩn danh',
                      studentInitials: 'HV',
                      status: 'APPROVED',
                    ),
                  ],
                  onSave: (_, _, _, _, _) async => true,
                  onSaveProfilePatch: (_) async => true,
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.byType(BackdropFilter), findsNothing);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}

Future<SessionController> _createSession(AuthUser user) async {
  final session = SessionController(_MemoryTokenStorage(), (_) async => user);
  await session.authenticate(AuthSession(accessToken: 'token', user: user));
  return session;
}

class _FakeCoachProfileService implements ProfileService {
  _FakeCoachProfileService(this.user);

  final AuthUser user;
  Map<String, Object?>? lastUpdate;

  @override
  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async => true;

  @override
  Future<AuthUser> getProfile() async => user;

  @override
  Future<AuthUser> uploadAvatar(Uint8List bytes) async => user;

  @override
  Future<AuthUser> deleteAvatar() async => user;

  @override
  Future<Uint8List?> fetchAvatarBytes(String avatarUrl) async => null;

  @override
  Future<String> requestPasswordReset(String email) async => 'req-coach';

  @override
  Future<bool> resetPassword({
    required String requestId,
    required String code,
    required String newPassword,
  }) async => true;

  @override
  Future<AuthUser> updateProfile(Map<String, Object?> fields) async {
    lastUpdate = fields;
    return user;
  }

  @override
  Future<bool> verifyPasswordReset({
    required String requestId,
    required String code,
  }) async => true;
}

class _FakeCoachMembersService implements CoachMembersService {
  _FakeCoachMembersService({required this.activeCount});

  final int activeCount;

  @override
  Future<List<CoachMemberSummary>> getMembers() async => List.generate(
    activeCount,
    (index) => CoachMemberSummary(
      relationshipId: 'rel-$index',
      memberId: 'member-$index',
      memberFullName: 'Học viên $index',
      status: 'ACTIVE',
    ),
  );

  @override
  Future<CoachMemberDetail> getMember(String memberId) {
    throw UnimplementedError();
  }

  @override
  Future<List<CoachTerminationRequest>> getTerminationRequests() async =>
      const [];

  @override
  Future<void> requestTermination(String relationshipId, String reason) async {}

  @override
  Future<CoachTerminationRequest> respondTermination(
    String requestId, {
    required String decision,
    String? reason,
  }) {
    throw UnimplementedError();
  }
}

class _MemoryTokenStorage implements TokenStorage {
  String? _value;

  @override
  Future<void> delete() async => _value = null;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String token) async => _value = token;
}
