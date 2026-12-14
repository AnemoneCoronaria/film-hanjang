// 카메라 화면에서 쓰는 작은 부품들 (버튼, 탭, 선, 가림막, 수평/격자/초점 그림).
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'film.dart';
import 'settings.dart';

const dimWhite = Color(0x99FFFFFF);
const faintWhite = Color(0x33FFFFFF);
const glass = Color(0x73000000);
const accent = Color(0xFFFFD60A);

/// +0.7, −1.0, ±0 같은 밝기 표기.
String evLabel(double ev) =>
    ev.abs() < 0.05 ? '±0' : (ev > 0 ? '+' : '−') + ev.abs().toStringAsFixed(1);

/// 글자로 된 탭 (촬영 모드). 고른 것은 둥근 배경 위 흰 글자.
class TextTab extends StatelessWidget {
  const TextTab({
    super.key,
    required this.name,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  final String name;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? const Color(0x2EFFFFFF) : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            name,
            style: TextStyle(
              color: selected
                  ? Colors.white
                  : (enabled ? dimWhite : faintWhite),
              fontSize: 14,
              fontWeight: selected ? .w700 : .w500,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ),
    );
  }
}

/// 위쪽 줄의 빠른 버튼. 켜져 있으면 노란색.
class QuickButton extends StatelessWidget {
  const QuickButton({
    super.key,
    required this.tooltip,
    required this.onTap,
    this.icon,
    this.text,
    this.active = false,
  });

  final String tooltip;
  final VoidCallback? onTap;
  final IconData? icon;

  /// 아이콘 대신 글자 (화면비 "4:3" 같은 것).
  final String? text;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = onTap == null ? faintWhite : (active ? accent : Colors.white);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: text == null
                  ? Icon(icon, color: color, size: 23)
                  : Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: color, width: 1.4),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        text!,
                        style: TextStyle(
                          color: color,
                          fontSize: 11,
                          fontWeight: .w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 필터 고르기: 하늘·숲·노을이 들어간 작은 원에 필터를 입혀 미리 보여 준다.
class FilmSwatch extends StatelessWidget {
  const FilmSwatch({
    super.key,
    required this.film,
    required this.selected,
    required this.onTap,
  });

  final Film film;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      label: film.name,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 60,
          child: Column(
            mainAxisSize: .min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? Colors.white : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: ColorFiltered(
                  colorFilter: film.colorFilter,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFF4C83C3), // 하늘
                          Color(0xFF9DBEDD),
                          Color(0xFFE2A66B), // 노을
                          Color(0xFF4F7A45), // 숲
                          Color(0xFF2E3A2A),
                        ],
                        stops: [0, 0.35, 0.55, 0.72, 1],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                film.name,
                style: TextStyle(
                  color: selected ? Colors.white : dimWhite,
                  fontSize: 11,
                  fontWeight: selected ? .w700 : .w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 방금 찍은 사진 (동그란 미리보기). 저장 중이면 테두리가 돈다.
class LastPhoto extends StatelessWidget {
  const LastPhoto({
    super.key,
    required this.photo,
    required this.saving,
    required this.onTap,
  });

  final Uint8List? photo;
  final bool saving;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final photo = this.photo;
    return Semantics(
      button: true,
      label: '갤러리 열기',
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox.square(
          dimension: 52,
          child: Stack(
            fit: .expand,
            children: [
              Container(
                margin: const EdgeInsets.all(3),
                clipBehavior: .antiAlias,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFF1C1C1E),
                ),
                child: photo == null
                    ? null
                    : Image.memory(
                        photo,
                        fit: .cover,
                        cacheWidth: 156,
                        gaplessPlayback: true,
                      ),
              ),
              if (saving)
                const CircularProgressIndicator(
                  strokeWidth: 1.6,
                  color: Colors.white,
                )
              else
                const DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.fromBorderSide(
                      BorderSide(color: Color(0x80FFFFFF), width: 1.2),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 가로로 넘기는 값 목록 (ISO 100 · 200 · 400 …).
class StopList extends StatelessWidget {
  const StopList({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final List<String> labels;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return ListView(
      scrollDirection: .horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      children: [
        for (final label in labels)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: StopChip(
              label: label,
              selected: label == selected,
              onTap: () => onSelect(label),
            ),
          ),
      ],
    );
  }
}

class StopChip extends StatelessWidget {
  const StopChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: .center,
        decoration: BoxDecoration(
          color: selected ? Colors.white : const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : Colors.white,
            fontSize: 13,
            fontWeight: .w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class ThinSlider extends StatelessWidget {
  const ThinSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final double value, min, max;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SliderTheme(
      data: const SliderThemeData(
        trackHeight: 2,
        activeTrackColor: Colors.white,
        inactiveTrackColor: faintWhite,
        thumbColor: Colors.white,
        overlayColor: Colors.transparent,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      child: Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        onChanged: onChanged,
      ),
    );
  }
}

/// 미리보기 아래쪽 반투명 확대 버튼 묶음.
class ZoomPill extends StatelessWidget {
  const ZoomPill({
    super.key,
    required this.stops,
    required this.zoom,
    required this.onZoom,
  });

  final List<double> stops;
  final double zoom;
  final ValueChanged<double> onZoom;

  /// 2.0 → "2", 2.4 → "2.4", 0.6 → ".6"
  static String text(double z) {
    final s = z.toStringAsFixed(1);
    if (s.endsWith('.0')) return s.substring(0, s.length - 2);
    return s.startsWith('0') ? s.substring(1) : s;
  }

  @override
  Widget build(BuildContext context) {
    if (stops.length < 2) return const SizedBox.shrink();
    // 지금 배율 이하인 버튼 중 가장 큰 것이 지금 배율을 보여 준다.
    final active = stops
        .lastIndexWhere((z) => z <= zoom + 0.05)
        .clamp(0, stops.length - 1);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: glass,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: .min,
        children: [
          for (var i = 0; i < stops.length; i++)
            GestureDetector(
              onTap: () => onZoom(stops[i]),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                constraints: const BoxConstraints(minWidth: 38),
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: .center,
                decoration: BoxDecoration(
                  color: i == active
                      ? const Color(0x2EFFFFFF)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  i == active ? '${text(zoom)}×' : text(stops[i]),
                  style: TextStyle(
                    color: i == active ? Colors.white : dimWhite,
                    fontSize: i == active ? 13 : 12,
                    fontWeight: .w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 흰 테두리 안에 흰 원. 누르는 동안 안쪽 원이 살짝 작아진다.
/// 타이머가 도는 중에는 남은 초를, 야간 연속 촬영 중에는 진행 고리를 보여 준다.
class ShutterButton extends StatefulWidget {
  const ShutterButton({
    super.key,
    required this.onPressed,
    this.countdown,
    this.progress,
    this.night = false,
  });

  final VoidCallback? onPressed;
  final int? countdown;

  /// 0~1. 야간 모드에서 몇 장째 찍는 중인지.
  final double? progress;

  /// 야간 모드면 가운데에 달 표시.
  final bool night;

  @override
  State<ShutterButton> createState() => _ShutterButtonState();
}

class _ShutterButtonState extends State<ShutterButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final countdown = widget.countdown;
    return Semantics(
      button: true,
      enabled: enabled,
      label: countdown == null ? '촬영' : '타이머 취소',
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: enabled
            ? (_) {
                setState(() => _down = false);
                widget.onPressed!();
              }
            : null,
        child: Container(
          width: 78,
          height: 78,
          padding: const EdgeInsets.all(6),
          foregroundDecoration: widget.progress == null
              ? null
              : _ProgressDecoration(widget.progress!),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: enabled || widget.progress != null
                  ? Colors.white
                  : faintWhite,
              width: 3,
            ),
          ),
          child: AnimatedScale(
            scale: _down ? 0.86 : 1,
            duration: const Duration(milliseconds: 90),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: countdown != null
                    ? Colors.transparent
                    : (enabled ? Colors.white : faintWhite),
              ),
              child: countdown == null
                  ? (widget.night
                        ? const Icon(
                            Icons.nightlight_round,
                            color: Color(0xFF1C1C1E),
                            size: 26,
                          )
                        : null)
                  : Center(
                      child: Text(
                        '$countdown',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: .w600,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 셔터 테두리 위에 노란 진행 고리.
class _ProgressDecoration extends Decoration {
  const _ProgressDecoration(this.progress);

  final double progress;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _ProgressPainter(progress);
}

class _ProgressPainter extends BoxPainter {
  _ProgressPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = (offset & configuration.size!).deflate(1.5);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }
}

/// 화면비에 맞춰 찍히지 않는 부분을 어둡게 가린다.
class FrameMaskPainter extends CustomPainter {
  const FrameMaskPainter(this.ratio);

  final FrameRatio ratio;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = ratio.frameIn(size);
    if (frame.size == size) return;
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRect(frame),
      ),
      Paint()..color = const Color(0xB3000000),
    );
  }

  @override
  bool shouldRepaint(FrameMaskPainter old) => old.ratio != ratio;
}

/// 3×3 격자. 찍히는 영역 안에만 그린다.
class GridPainter extends CustomPainter {
  const GridPainter(this.ratio);

  final FrameRatio ratio;

  @override
  void paint(Canvas canvas, Size size) {
    final f = ratio.frameIn(size);
    final paint = Paint()
      ..color = const Color(0x40FFFFFF)
      ..strokeWidth = 0.8;
    for (var i = 1; i < 3; i++) {
      final x = f.left + f.width * i / 3, y = f.top + f.height * i / 3;
      canvas.drawLine(Offset(x, f.top), Offset(x, f.bottom), paint);
      canvas.drawLine(Offset(f.left, y), Offset(f.right, y), paint);
    }
  }

  @override
  bool shouldRepaint(GridPainter old) => old.ratio != ratio;
}

/// 초점 표시: 네 모서리만 있는 사각형.
class FocusPainter extends CustomPainter {
  const FocusPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = accent
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    const arm = 12.0;
    final w = size.width, h = size.height;
    for (final (x, y, dx, dy) in [
      (0.0, 0.0, 1, 1),
      (w, 0.0, -1, 1),
      (0.0, h, 1, -1),
      (w, h, -1, -1),
    ]) {
      canvas.drawLine(Offset(x, y), Offset(x + arm * dx, y), paint);
      canvas.drawLine(Offset(x, y), Offset(x, y + arm * dy), paint);
    }
  }

  @override
  bool shouldRepaint(FocusPainter old) => false;
}
