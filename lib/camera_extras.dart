// 고쳐 쓰는 카메라 플러그인(packages/camera_android_camerax의 FilmExtras.java)과 이야기하는 통로.
// 안드로이드가 아니거나 테스트 중이면 기능이 없는 것으로 돌려준다.
import 'package:flutter/services.dart';

/// 삼성 처리 중 앱이 쓸 수 있는 것. 이 갤럭시(S23 울트라)는 자동 보정만 열어 준다.
typedef Extensions = ({bool auto, bool night, bool hdr});
typedef Readout = ({int? iso, int? exposureNs});

/// 지금 켜진 카메라가 수동 조절을 얼마나 지원하는지.
class ManualCapabilities {
  const ManualCapabilities({
    this.supported = false,
    this.isoMin = 100,
    this.isoMax = 3200,
    this.exposureMinNs = 0,
    this.exposureMaxNs = 0,
    this.minFocus = 0,
    this.awbModes = const [],
  });

  factory ManualCapabilities.fromMap(Map<Object?, Object?> m) =>
      ManualCapabilities(
        supported: m['manual'] == true,
        isoMin: (m['isoMin'] as num?)?.toInt() ?? 100,
        isoMax: (m['isoMax'] as num?)?.toInt() ?? 3200,
        exposureMinNs: (m['exposureMinNs'] as num?)?.toInt() ?? 0,
        exposureMaxNs: (m['exposureMaxNs'] as num?)?.toInt() ?? 0,
        minFocus: (m['minFocus'] as num?)?.toDouble() ?? 0,
        awbModes: [for (final v in m['awbModes'] as List? ?? []) v as int],
      );

  final bool supported;
  final int isoMin, isoMax;
  final int exposureMinNs, exposureMaxNs;

  /// 가장 가까이 초점을 맞출 수 있는 거리 (디옵터 = 1/미터). 0이면 초점 조절 불가.
  final double minFocus;

  /// 쓸 수 있는 화이트밸런스 모드 (Camera2 CONTROL_AWB_MODE 값).
  final List<int> awbModes;
}

/// 프로 모드 값. null인 항목은 자동이다.
class ManualSettings {
  const ManualSettings({this.iso, this.exposureNs, this.awb, this.focus});

  final int? iso;
  final int? exposureNs;
  final int? awb;

  /// 초점 거리 (디옵터). 0은 무한대(먼 풍경).
  final double? focus;

  bool get exposureAuto => iso == null && exposureNs == null;

  ManualSettings copyWith({
    int? Function()? iso,
    int? Function()? exposureNs,
    int? Function()? awb,
    double? Function()? focus,
  }) => ManualSettings(
    iso: iso == null ? this.iso : iso(),
    exposureNs: exposureNs == null ? this.exposureNs : exposureNs(),
    awb: awb == null ? this.awb : awb(),
    focus: focus == null ? this.focus : focus(),
  );
}

abstract final class CameraExtras {
  static const _channel = MethodChannel('film/camera');

  /// 삼성 처리(확장 기능)를 준비하고, 후면 카메라가 무엇을 지원하는지 알려 준다.
  /// 카메라를 켜기 전에 한 번 불러야 한다.
  static Future<Extensions> extensions() async {
    try {
      final m = await _channel.invokeMapMethod<String, bool>('extensions');
      return (
        auto: m?['auto'] ?? false,
        night: m?['night'] ?? false,
        hdr: m?['hdr'] ?? false,
      );
    } on Object {
      return (auto: false, night: false, hdr: false);
    }
  }

  /// 다음에 카메라를 켤 때 쓸 설정. [extension]은 'none', 'auto', 'night', 'hdr'.
  static Future<void> configure({
    required bool maximizeQuality,
    required String extension,
  }) async {
    try {
      await _channel.invokeMethod('configure', {
        'maximizeQuality': maximizeQuality,
        'extension': extension,
      });
    } on Object {
      // 기능이 없는 플랫폼
    }
  }

  static Future<ManualCapabilities> capabilities() async {
    try {
      final m = await _channel.invokeMapMethod<Object?, Object?>(
        'capabilities',
      );
      return ManualCapabilities.fromMap(m ?? {});
    } on Object {
      return const ManualCapabilities();
    }
  }

  static Future<void> setManual(ManualSettings s) async {
    try {
      await _channel.invokeMethod('setManual', {
        'iso': s.iso,
        'exposureNs': s.exposureNs,
        'awb': s.awb,
        'focus': s.focus,
      });
    } on Object {
      // 기능이 없는 플랫폼
    }
  }

  /// 카메라가 지금 실제로 쓰는 ISO와 셔터 속도.
  /// 지금 켜진 카메라에 실제로 적용된 확장 기능 ('none', 'auto', 'night', 'hdr').
  /// 켜 달라고 했어도 폰이 거부하면 'none'.
  static Future<String> active() async {
    try {
      return await _channel.invokeMethod<String>('active') ?? 'none';
    } catch (_) {
      return 'none';
    }
  }

  static Future<Readout> readout() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('readout');
      return (
        iso: (m?['iso'] as num?)?.toInt(),
        exposureNs: (m?['exposureNs'] as num?)?.toInt(),
      );
    } on Object {
      return (iso: null, exposureNs: null);
    }
  }
}

/// 1/60, 2" 같은 셔터 속도 표기.
String shutterLabel(int ns) {
  if (ns >= 1000000000) {
    final s = ns / 1e9;
    return '${s == s.roundToDouble() ? s.toInt() : s.toStringAsFixed(1)}"';
  }
  return '1/${(1e9 / ns).round()}';
}
