// 볼륨 버튼으로 찍기 (삼성 카메라처럼). 버튼은 안드로이드 쪽(MainActivity.kt)에서 먼저 받는다.
import 'dart:io';

import 'package:flutter/services.dart';

abstract final class VolumeShutter {
  static const _channel = MethodChannel('film/keys');

  /// 볼륨 버튼을 누를 때마다 [onShutter]를 부른다. null이면 그만 듣는다.
  static void listen(void Function()? onShutter) {
    _channel.setMethodCallHandler(
      onShutter == null
          ? null
          : (call) async {
              if (call.method == 'shutter') onShutter();
            },
    );
  }

  /// 켜면 볼륨 버튼이 소리 크기 대신 셔터가 된다.
  static Future<void> enable(bool on) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('setVolumeShutter', on);
    } on Object {
      // 안 되면 볼륨 버튼은 원래대로 소리 크기를 바꾼다.
    }
  }
}
