import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:meta_gym_app/features/progress/data/member_photo_service.dart';

void main() {
  test('normalizes a resized JPEG that Android still names PNG', () async {
    final directory = await Directory.systemTemp.createTemp('photo-picker-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File.fromUri(directory.uri.resolve('scaled_301.png'));
    final bytes = Uint8List.fromList([255, 216, 255, 225, 0, 106]);
    await file.writeAsBytes(bytes);

    final image = await DeviceProgressPhotoPicker(
      _Picker(XFile(file.path, mimeType: 'image/png')),
    ).pick();

    expect(image!.mimeType, 'image/jpeg');
    expect(image.name, 'scaled_301.jpg');
    expect(image.bytes, bytes);
    expect(validateProgressImage(image), isNull);
  });

  test('keeps PNG bytes valid and rejects unsupported encoded data', () async {
    final directory = await Directory.systemTemp.createTemp('photo-picker-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File.fromUri(directory.uri.resolve('photo.jpg'));
    await file.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10]);
    final picker = DeviceProgressPhotoPicker(
      _Picker(XFile(file.path, mimeType: 'image/jpeg')),
    );
    final png = await picker.pick();
    expect(png!.mimeType, 'image/png');
    expect(png.name, 'photo.png');
    expect(validateProgressImage(png), isNull);

    await file.writeAsBytes([1, 2, 3]);
    expect(validateProgressImage((await picker.pick())!), isNotNull);
    expect(await DeviceProgressPhotoPicker(_Picker(null)).pick(), isNull);
  });
}

class _Picker extends ImagePicker {
  _Picker(this.file);
  final XFile? file;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => file;
}
