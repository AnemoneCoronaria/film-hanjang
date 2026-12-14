// 수평계 (삼성 기본 카메라 방식). 폰을 어떻게 드느냐에 따라 두 가지로 바뀐다.
//
// 세워서 찍을 때 (풍경, 건물)
//   좌우: 가운데 가로선. 양 끝 짧은 선은 고정, 가운데 선이 기울기를 따라 돈다.
//         수평이면 세 선이 한 줄로 이어지며 노란색.
//   상하: 가운데 작은 원과 점. 폰이 앞뒤로 숙여지면 점이 위아래로 움직인다.
//         폰이 똑바로 서면(건물 세로선이 곧게 나온다) 점이 원 안에 들어가며 노란색.
//
// 눕혀서 찍을 때 (위에서 내려다보기, 하늘 올려다보기)
//   가운데 고정 십자 + 기울기를 따라 움직이는 원. 상하좌우가 모두 맞으면 겹치며 노란색.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

const _deg = math.pi / 180;

/// 좌우가 이보다 덜 기울면 "수평".
const _rollTolerance = 1 * _deg;

/// 상하(앞뒤)가 이보다 덜 기울면 "똑바로".
const _pitchTolerance = 1.5 * _deg;

/// 좌우로 이보다 많이 기울이면 일부러 기울인 것으로 보고 가로선을 숨긴다.
const _rollHide = 20 * _deg;

/// 앞뒤로 이보다 많이 숙이면 일부러 그런 것으로 보고 상하 표시를 숨긴다 (하늘 찍기 등).
const _pitchHide = 15 * _deg;

/// 화면이 하늘이나 땅에서 이만큼 안쪽이면 "눕혀서 찍기"로 본다.
const _flatWithin = 30 * _deg;

const _yellow = Color(0xFFFFD60A);

/// 수평계가 보는 폰 자세.
sealed class _Pose {
  const _Pose();
}

/// 세워서 찍기. [base]는 가까운 세로/가로 방향, [roll]은 거기서 좌우로 더 기운 각도,
/// [pitch]는 앞뒤로 숙인 각도 (+면 카메라가 위를 본다).
final class _Upright extends _Pose {
  const _Upright(this.base, this.roll, this.pitch);

  final double base, roll, pitch;

  bool get rollLevel => roll.abs() < _rollTolerance;
  bool get pitchLevel => pitch.abs() < _pitchTolerance;
}

/// 눕혀서 찍기. [tiltX], [tiltY]는 화면 기준 좌우·상하로 기운 각도.
final class _Flat extends _Pose {
  const _Flat(this.tiltX, this.tiltY);

  final double tiltX, tiltY;

  bool get level =>
      tiltX.abs() < _pitchTolerance && tiltY.abs() < _pitchTolerance;
}

class LevelIndicator extends StatefulWidget {
  const LevelIndicator({super.key});

  @override
  State<LevelIndicator> createState() => _LevelIndicatorState();
}

class _LevelIndicatorState extends State<LevelIndicator> {
  StreamSubscription<AccelerometerEvent>? _sub;
  // 센서 값이 떨리지 않게 천천히 따라가는 값 (폰 기준 중력 방향).
  double _x = 0, _y = 9.8, _z = 0;
  bool _available = true;
  // 수평에 들어선 순간에만 진동하려고 기억해 두는 직전 상태.
  bool _wasRollLevel = false, _wasPitchLevel = false, _wasFlatLevel = false;

  @override
  void initState() {
    super.initState();
    _sub = accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval)
        .listen(
          _onSensor,
          onError: (Object _) => setState(() => _available = false),
          cancelOnError: true,
        );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _onSensor(AccelerometerEvent e) {
    setState(() {
      _x += (e.x - _x) * 0.25;
      _y += (e.y - _y) * 0.25;
      _z += (e.z - _z) * 0.25;
    });
    // 수평에 들어서는 순간 아주 짧은 진동으로 알려 준다.
    final pose = _pose();
    final roll = pose is _Upright && pose.rollLevel;
    final pitch = pose is _Upright && pose.pitchLevel;
    final flat = pose is _Flat && pose.level;
    if ((roll && !_wasRollLevel) ||
        (pitch && !_wasPitchLevel) ||
        (flat && !_wasFlatLevel)) {
      HapticFeedback.selectionClick();
    }
    _wasRollLevel = roll;
    _wasPitchLevel = pitch;
    _wasFlatLevel = flat;
  }

  _Pose? _pose() {
    if (!_available) return null;
    final side = math.sqrt(_x * _x + _y * _y);
    if (side + _z.abs() < 3) return null; // 센서 값이 이상함
    // 화면이 하늘/땅 쪽을 거의 똑바로 보고 있으면 눕혀서 찍기.
    if (math.atan2(side, _z.abs()) < _flatWithin) {
      return _Flat(math.atan2(_x, _z.abs()), math.atan2(_y, _z.abs()));
    }
    // 폰이 시계 방향으로 기운 각도.
    final tilt = math.atan2(-_x, _y);
    // 세로/가로 중 가까운 쪽 (폰을 옆으로 들고 찍어도 동작하게).
    final base = (tilt / (math.pi / 2)).round() * (math.pi / 2);
    return _Upright(base, tilt - base, math.atan2(_z, side));
  }

  @override
  Widget build(BuildContext context) {
    final pose = _pose();
    if (pose == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: switch (pose) {
        _Upright() => _Joined(
          on: pose.rollLevel,
          builder: (roll) => _Joined(
            on: pose.pitchLevel,
            builder: (pitch) => CustomPaint(
              painter: _UprightPainter(pose, rollJoined: roll, pitchOn: pitch),
            ),
          ),
        ),
        _Flat() => _Joined(
          on: pose.level,
          builder: (t) => CustomPaint(painter: _FlatPainter(pose, joined: t)),
        ),
      },
    );
  }
}

/// [on]이 바뀌면 0↔1을 부드럽게 오간다 (흰색 → 노란색, 떨어진 선 → 이어진 선).
class _Joined extends StatelessWidget {
  const _Joined({required this.on, required this.builder});

  final bool on;
  final Widget Function(double t) builder;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: on ? 1 : 0),
      duration: const Duration(milliseconds: 160),
      builder: (context, t, _) => builder(t),
    );
  }
}

/// 밝은 하늘 위에서도 보이게 선 아래에 까는 옅은 그림자.
final _shadow = Paint()
  ..color = const Color(0x59000000)
  ..strokeWidth = 3.6
  ..strokeCap = StrokeCap.round
  ..style = PaintingStyle.stroke
  ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5);

Paint _stroke(Color color) => Paint()
  ..color = color
  ..strokeWidth = 1.6
  ..strokeCap = StrokeCap.round
  ..style = PaintingStyle.stroke;

class _UprightPainter extends CustomPainter {
  const _UprightPainter(
    this.pose, {
    required this.rollJoined,
    required this.pitchOn,
  });

  final _Upright pose;
  final double rollJoined, pitchOn;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    // 폰을 옆으로 들었으면 선도 그 방향으로 눕힌다.
    canvas.rotate(-pose.base);
    final sideways = pose.base.abs() > 0.1;
    final span = (sideways ? size.height : size.width) * 0.5;

    // ── 좌우: 가로선 ──
    if (pose.roll.abs() < _rollHide) {
      final line = _stroke(Color.lerp(Colors.white, _yellow, rollJoined)!);
      void draw(Offset a, Offset b) {
        canvas.drawLine(a, b, _shadow);
        canvas.drawLine(a, b, line);
      }

      // 가운데 선의 반 길이, 바깥 선이 시작하는 곳, 끝나는 곳.
      final inner = span * 0.36;
      final gap = span * (0.46 - 0.10 * rollJoined);
      final outer = span * 0.62;
      draw(Offset(-outer, 0), Offset(-gap, 0));
      draw(Offset(gap, 0), Offset(outer, 0));
      canvas.save();
      canvas.rotate(-pose.roll * (1 - rollJoined));
      final reach = inner + (gap - inner) * rollJoined;
      // 가운데 원 자리는 비워 둔다.
      draw(Offset(-reach, 0), const Offset(-14, 0));
      draw(const Offset(14, 0), Offset(reach, 0));
      canvas.restore();
    }

    // ── 상하: 가운데 원과 점 ──
    if (pose.pitch.abs() < _pitchHide) {
      final color = Color.lerp(Colors.white, _yellow, pitchOn)!;
      const radius = 9.0;
      canvas.drawCircle(Offset.zero, radius, _shadow);
      canvas.drawCircle(Offset.zero, radius, _stroke(color));
      // 카메라가 위를 보면 실제 수평선이 아래로 내려가듯 점도 아래로.
      final dy = (pose.pitch / _deg * 4).clamp(-40.0, 40.0) * (1 - pitchOn);
      canvas.drawCircle(
        Offset(0, dy),
        4.5,
        Paint()..color = const Color(0x59000000),
      );
      canvas.drawCircle(Offset(0, dy), 3.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_UprightPainter old) =>
      old.pose.base != pose.base ||
      old.pose.roll != pose.roll ||
      old.pose.pitch != pose.pitch ||
      old.rollJoined != rollJoined ||
      old.pitchOn != pitchOn;
}

class _FlatPainter extends CustomPainter {
  const _FlatPainter(this.pose, {required this.joined});

  final _Flat pose;
  final double joined;

  @override
  void paint(Canvas canvas, Size size) {
    final color = Color.lerp(Colors.white, _yellow, joined)!;
    final line = _stroke(color);
    canvas.translate(size.width / 2, size.height / 2);

    // 가운데 고정 십자.
    const arm = 12.0;
    for (final (a, b) in [
      (const Offset(-arm, 0), const Offset(arm, 0)),
      (const Offset(0, -arm), const Offset(0, arm)),
    ]) {
      canvas.drawLine(a, b, _shadow);
      canvas.drawLine(a, b, line);
    }

    // 기울기를 따라 움직이는 원 (물방울 수평계처럼 높은 쪽으로 간다).
    final limit = size.shortestSide * 0.3;
    final offset =
        Offset(
          (pose.tiltX / _deg * 5).clamp(-limit, limit),
          (-pose.tiltY / _deg * 5).clamp(-limit, limit),
        ) *
        (1 - joined);
    const radius = 22.0;
    canvas.drawCircle(offset, radius, _shadow);
    canvas.drawCircle(offset, radius, line);
  }

  @override
  bool shouldRepaint(_FlatPainter old) =>
      old.pose.tiltX != pose.tiltX ||
      old.pose.tiltY != pose.tiltY ||
      old.joined != joined;
}
