import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meta_gym_app/features/face_id/presentation/face_id_scan_page.dart';

class _NoCamera extends CameraPlatform {
  @override
  Future<List<CameraDescription>> availableCameras() async => [];
}

void main() {
  testWidgets(
    'missing camera offers retry and cannot authorize or submit an image',
    (tester) async {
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
      await tester.tap(find.byKey(const Key('face-id-scan')));
      await tester.pumpAndSettle();
      expect(submissions, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
