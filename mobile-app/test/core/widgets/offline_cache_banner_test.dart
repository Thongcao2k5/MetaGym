import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/core/network/api_cache_interceptor.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/core/widgets/offline_cache_banner.dart';

void main() {
  testWidgets('cached status reserves space so page header remains tappable', (
    tester,
  ) async {
    final controller = ApiCacheStatusController();
    addTearDown(controller.dispose);
    controller.recordCacheFallback(DateTime.now());
    var backPressed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: OfflineCacheBannerOverlay(
          controller: controller,
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                key: const Key('page-back'),
                icon: const Icon(Icons.arrow_back),
                onPressed: () => backPressed = true,
              ),
              title: const Text('Học viên'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byKey(const Key('page-back'))).dy,
      greaterThanOrEqualTo(
        tester.getBottomLeft(find.byKey(const Key('offline-cache-banner'))).dy,
      ),
    );
    await tester.tap(find.byKey(const Key('page-back')));
    expect(backPressed, isTrue);
    await tester.tap(find.byKey(const Key('offline-cache-banner-dismiss')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byKey(const Key('page-back'))).dy,
      lessThan(10),
    );
  });

  group('OfflineCacheBannerOverlay', () {
    testWidgets(
      'is hidden online, appears on cached fallback with timestamp, dismisses on tap, and hides when back online',
      (tester) async {
        final controller = ApiCacheStatusController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            home: OfflineCacheBannerOverlay(
              controller: controller,
              child: const Scaffold(body: Center(child: Text('Nội dung'))),
            ),
          ),
        );

        expect(find.byKey(const Key('offline-cache-banner')), findsNothing);

        final syncedAt = DateTime.now().subtract(const Duration(minutes: 5));
        controller.recordCacheFallback(syncedAt);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('offline-cache-banner')), findsOneWidget);
        expect(find.textContaining('Đang xem dữ liệu đã lưu'), findsOneWidget);
        expect(find.textContaining('Cập nhật'), findsOneWidget);

        // Đạt kích thước tối thiểu vùng chạm 48x48
        final dismissSize = tester.getSize(
          find.byKey(const Key('offline-cache-banner-dismiss')),
        );
        expect(dismissSize.width, greaterThanOrEqualTo(48));
        expect(dismissSize.height, greaterThanOrEqualTo(48));

        // Bấm đóng banner
        await tester.tap(find.byKey(const Key('offline-cache-banner-dismiss')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('offline-cache-banner')), findsNothing);

        // Chuyển về online rồi fallback lại -> banner hiện lại
        controller.recordLiveSuccess(DateTime.now());
        await tester.pump();
        controller.recordCacheFallback(DateTime.now());
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('offline-cache-banner')), findsOneWidget);

        // Khi kết nối lại thành công -> tự ẩn banner
        controller.recordLiveSuccess(DateTime.now());
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('offline-cache-banner')), findsNothing);
      },
    );

    for (final themeEntry in <String, ThemeData>{
      'dark': MetaGymTheme.dark,
      'light': MetaGymTheme.light,
    }.entries) {
      for (final viewport in const [Size(375, 812), Size(667, 375)]) {
        testWidgets(
          'renders cleanly without overflow (${themeEntry.key}, ${viewport.width.toInt()}x${viewport.height.toInt()})',
          (tester) async {
            tester.view.physicalSize = viewport;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final controller = ApiCacheStatusController();
            addTearDown(controller.dispose);
            controller.recordCacheFallback(DateTime.now());

            await tester.pumpWidget(
              MaterialApp(
                theme: themeEntry.value,
                home: OfflineCacheBannerOverlay(
                  controller: controller,
                  child: const Scaffold(body: SizedBox.expand()),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(
              find.byKey(const Key('offline-cache-banner')),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets(
      'works cleanly inside MaterialApp builder above Navigator/Overlay without No Overlay error',
      (tester) async {
        final controller = ApiCacheStatusController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            builder: (context, child) => OfflineCacheBannerOverlay(
              controller: controller,
              child: child!,
            ),
            home: const Scaffold(body: Center(child: Text('Body'))),
          ),
        );

        controller.recordCacheFallback(DateTime.now());
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('offline-cache-banner')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('offline-cache-banner-dismiss')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('offline-cache-banner')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'displays pending offline mutation count and syncing indicator cleanly',
      (tester) async {
        final controller = ApiCacheStatusController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: MetaGymTheme.dark,
            builder: (context, child) => OfflineCacheBannerOverlay(
              controller: controller,
              child: child!,
            ),
            home: const Scaffold(body: Center(child: Text('Body'))),
          ),
        );

        controller.setDeviceOffline(true);
        controller.setPendingMutationCount(2);
        await tester.pumpAndSettle();
        expect(
          find.text('Đang ngoại tuyến · Chờ đồng bộ 2 thao tác'),
          findsOneWidget,
        );

        controller.setSyncing(true);
        await tester.pumpAndSettle();
        expect(
          find.text('Đang đồng bộ 2 thao tác lên máy chủ...'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('offline-cache-banner-dismiss')),
          findsNothing,
        );

        controller.setPendingMutationCount(0);
        controller.setSyncing(false);
        controller.recordLiveSuccess(DateTime.now());
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('offline-cache-banner')), findsNothing);
        expect(tester.takeException(), isNull);

        controller.setSyncWarning(
          'Không thể đồng bộ lịch tự tập: máy chủ hiện tại chưa bật API nhiều buổi mới.',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('offline-cache-banner')), findsOneWidget);
        expect(
          find.textContaining('Không thể đồng bộ lịch tự tập'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('offline-cache-banner-dismiss')));
        await tester.pumpAndSettle();
        expect(controller.syncWarningMessage, isNull);
        expect(find.byKey(const Key('offline-cache-banner')), findsNothing);
      },
    );
  });
}
