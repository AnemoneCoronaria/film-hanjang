// 설정 값, 저장, 설정 화면(오른쪽 위 톱니바퀴). 화면비·타이머는 위쪽 빠른 버튼에서 바꾼다.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum FrameRatio {
  standard('4:3', null),
  wide('16:9', 16 / 9),
  square('1:1', 1);

  const FrameRatio(this.label, this.longOverShort);

  final String label;

  /// 위쪽 빠른 버튼을 누를 때마다 다음 화면비로.
  FrameRatio get next => values[(index + 1) % values.length];

  /// 긴 변 ÷ 짧은 변. null이면 카메라가 찍은 그대로 (자르지 않음).
  final double? longOverShort;

  /// [box](세로 화면의 미리보기) 안에서 실제로 찍히는 영역.
  Rect frameIn(Size box) {
    final r = longOverShort;
    if (r == null) return Offset.zero & box;
    final aspect = 1 / r; // 세로 화면이라 가로 ÷ 세로 = 짧은 변 ÷ 긴 변
    final width = math.min(box.width, box.height * aspect);
    return Rect.fromCenter(
      center: box.center(Offset.zero),
      width: width,
      height: width / aspect,
    );
  }
}

@immutable
class CameraSettings {
  const CameraSettings({
    this.grid = true,
    this.level = true,
    this.maximizeQuality = true,
    this.samsungAuto = false,
    this.volumeShutter = true,
    this.ratio = FrameRatio.standard,
    this.timer = 0,
    this.film = '선명',
  });

  final bool grid;
  final bool level;
  final bool maximizeQuality;

  /// 삼성 자동 보정 (사진 모드).
  final bool samsungAuto;

  /// 볼륨 버튼으로 찍기.
  final bool volumeShutter;
  final FrameRatio ratio;

  /// 셔터를 누른 뒤 기다리는 초 (0이면 바로).
  final int timer;

  /// 마지막으로 고른 필터 이름.
  final String film;

  CameraSettings copyWith({
    bool? grid,
    bool? level,
    bool? maximizeQuality,
    bool? samsungAuto,
    bool? volumeShutter,
    FrameRatio? ratio,
    int? timer,
    String? film,
  }) => CameraSettings(
    grid: grid ?? this.grid,
    level: level ?? this.level,
    maximizeQuality: maximizeQuality ?? this.maximizeQuality,
    samsungAuto: samsungAuto ?? this.samsungAuto,
    volumeShutter: volumeShutter ?? this.volumeShutter,
    ratio: ratio ?? this.ratio,
    timer: timer ?? this.timer,
    film: film ?? this.film,
  );

  static const _keys = {
    'grid',
    'level',
    'maximizeQuality',
    'samsungAuto',
    'volumeShutter',
    'ratio',
    'timer',
    'film',
  };

  /// 저장된 설정. 읽지 못하면 기본값.
  static Future<CameraSettings> load() async {
    try {
      final m = await SharedPreferencesAsync().getAll(allowList: _keys);
      const d = CameraSettings();
      return CameraSettings(
        grid: m['grid'] as bool? ?? d.grid,
        level: m['level'] as bool? ?? d.level,
        maximizeQuality: m['maximizeQuality'] as bool? ?? d.maximizeQuality,
        samsungAuto: m['samsungAuto'] as bool? ?? d.samsungAuto,
        volumeShutter: m['volumeShutter'] as bool? ?? d.volumeShutter,
        ratio: FrameRatio.values.asNameMap()[m['ratio']] ?? d.ratio,
        timer: m['timer'] as int? ?? d.timer,
        film: m['film'] as String? ?? d.film,
      );
    } on Object {
      return const CameraSettings();
    }
  }

  Future<void> save() async {
    try {
      final p = SharedPreferencesAsync();
      await Future.wait([
        p.setBool('grid', grid),
        p.setBool('level', level),
        p.setBool('maximizeQuality', maximizeQuality),
        p.setBool('samsungAuto', samsungAuto),
        p.setBool('volumeShutter', volumeShutter),
        p.setString('ratio', ratio.name),
        p.setInt('timer', timer),
        p.setString('film', film),
      ]);
    } on Object {
      // 저장 못 해도 이번 실행에는 그대로 쓴다.
    }
  }
}

Future<void> showSettingsSheet(
  BuildContext context, {
  required CameraSettings settings,
  required bool samsungAutoAvailable,
  required ValueChanged<CameraSettings> onChanged,
}) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: const Color(0xFF1C1C1E),
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _SettingsSheet(
      initial: settings,
      samsungAutoAvailable: samsungAutoAvailable,
      onChanged: onChanged,
    ),
  );
}

class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({
    required this.initial,
    required this.samsungAutoAvailable,
    required this.onChanged,
  });

  final CameraSettings initial;
  final bool samsungAutoAvailable;
  final ValueChanged<CameraSettings> onChanged;

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late CameraSettings _s = widget.initial;

  void _set(CameraSettings next) {
    setState(() => _s = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Text('설정', style: text.titleLarge?.copyWith(fontWeight: .w600)),
            const SizedBox(height: 20),
            const SizedBox(height: 4),
            _Switch(
              title: '격자',
              subtitle: '구도를 잡는 3×3 선',
              value: _s.grid,
              onChanged: (v) => _set(_s.copyWith(grid: v)),
            ),
            _Switch(
              title: '수평계',
              subtitle: '수평이 맞으면 노란색으로 바뀝니다',
              value: _s.level,
              onChanged: (v) => _set(_s.copyWith(level: v)),
            ),
            _Switch(
              title: '화질 우선',
              subtitle: '한 장 찍는 데 조금 더 걸리지만 더 깨끗하게 찍습니다',
              value: _s.maximizeQuality,
              onChanged: (v) => _set(_s.copyWith(maximizeQuality: v)),
            ),
            _Switch(
              title: '볼륨 버튼으로 촬영',
              subtitle: '볼륨 버튼을 누르면 찍습니다. 화면을 안 눌러서 덜 흔들립니다',
              value: _s.volumeShutter,
              onChanged: (v) => _set(_s.copyWith(volumeShutter: v)),
            ),
            if (widget.samsungAutoAvailable)
              _Switch(
                title: '삼성 자동 보정',
                subtitle: '장면에 맞춰 삼성이 밝기·색·노이즈를 처리합니다 (사진 모드)',
                value: _s.samsungAuto,
                onChanged: (v) => _set(_s.copyWith(samsungAuto: v)),
              ),
          ],
        ),
      ),
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(
        subtitle,
        style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}
