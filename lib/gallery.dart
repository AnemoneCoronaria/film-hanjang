// 갤러리 저장. 안드로이드는 삼성 기본 카메라와 같은 DCIM/Camera에 저장한다 (MainActivity.kt).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:gal/gal.dart';

abstract final class Gallery {
  static const _channel = MethodChannel('film/gallery');

  static Future<void> save(Uint8List jpeg, DateTime takenAt) async {
    if (Platform.isAndroid) {
      final saved = await _channel.invokeMethod<bool>('saveToCamera', {
        'bytes': jpeg,
        'takenAt': takenAt.millisecondsSinceEpoch,
      });
      if (saved == true) return;
    }
    // iOS, 그리고 Android 9 이하
    await Gal.putImageBytes(
      jpeg,
      name: 'IMG_${takenAt.millisecondsSinceEpoch}',
    );
  }
}
