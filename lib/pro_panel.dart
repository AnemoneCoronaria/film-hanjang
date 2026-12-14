// 프로 모드 조절판: ISO, 셔터 속도, 화이트밸런스, 초점, 밝기(EV).
import 'package:material_ui/material_ui.dart';

import 'camera_extras.dart';
import 'controls.dart';

enum ProControl { iso, shutter, wb, focus, ev }

const _isoStops = [50, 100, 200, 400, 800, 1600, 3200, 6400];

/// 셔터 속도 후보 (나노초). 1/4000초 ~ 30초.
const _shutterStops = [
  250000, 500000, 1000000, 2000000, 4000000, 8000000, 16666667, //
  33333333, 66666667, 125000000, 250000000, 500000000, //
  1000000000, 2000000000, 4000000000, 8000000000, 15000000000, 30000000000,
];

/// 화이트밸런스 (Camera2 CONTROL_AWB_MODE 값).
const _whiteBalances = {5: '맑음', 6: '흐림', 8: '그늘', 7: '황혼', 2: '전구', 3: '형광등'};

class ProPanel extends StatelessWidget {
  const ProPanel({
    super.key,
    required this.caps,
    required this.manual,
    required this.readout,
    required this.selected,
    required this.exposure,
    required this.minExposure,
    required this.maxExposure,
    required this.onSelect,
    required this.onManual,
    required this.onExposure,
  });

  final ManualCapabilities caps;
  final ManualSettings manual;
  final Readout readout;
  final ProControl selected;
  final double exposure, minExposure, maxExposure;
  final ValueChanged<ProControl> onSelect;
  final ValueChanged<ManualSettings> onManual;
  final ValueChanged<double> onExposure;

  @override
  Widget build(BuildContext context) {
    final controls = caps.supported ? ProControl.values : const [ProControl.ev];
    final current = controls.contains(selected) ? selected : controls.first;
    return Column(
      mainAxisSize: .min,
      children: [
        SizedBox(height: 48, child: _picker(current)),
        SizedBox(
          height: 52,
          child: Row(
            mainAxisAlignment: .spaceEvenly,
            children: [
              for (final c in controls)
                _ControlButton(
                  name: _name(c),
                  value: _value(c),
                  selected: c == current,
                  onTap: () => onSelect(c),
                ),
            ],
          ),
        ),
        if (!caps.supported)
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text(
              '이 카메라는 수동 조절을 지원하지 않습니다',
              style: TextStyle(color: dimWhite, fontSize: 12),
            ),
          ),
      ],
    );
  }

  String _name(ProControl c) => switch (c) {
    ProControl.iso => 'ISO',
    ProControl.shutter => '셔터',
    ProControl.wb => 'WB',
    ProControl.focus => '초점',
    ProControl.ev => 'EV',
  };

  String _value(ProControl c) => switch (c) {
    ProControl.iso => manual.iso?.toString() ?? 'AUTO',
    ProControl.shutter =>
      manual.exposureNs == null ? 'AUTO' : shutterLabel(manual.exposureNs!),
    ProControl.wb => manual.awb == null ? 'AUTO' : _whiteBalances[manual.awb]!,
    ProControl.focus => switch (manual.focus) {
      null => 'AF',
      0 => '∞',
      final d => '${(1 / d).toStringAsFixed(d > 1 ? 2 : 1)}m',
    },
    ProControl.ev => evLabel(exposure),
  };

  Widget _picker(ProControl c) {
    switch (c) {
      case ProControl.iso:
        return StopList(
          labels: [
            'AUTO',
            for (final v in _isoStops)
              if (v >= caps.isoMin && v <= caps.isoMax) '$v',
          ],
          selected: manual.iso?.toString() ?? 'AUTO',
          onSelect: (label) =>
              onManual(manual.copyWith(iso: () => int.tryParse(label))),
        );
      case ProControl.shutter:
        final stops = [
          for (final v in _shutterStops)
            if (v >= caps.exposureMinNs && v <= caps.exposureMaxNs) v,
        ];
        return StopList(
          labels: ['AUTO', for (final v in stops) shutterLabel(v)],
          selected: manual.exposureNs == null
              ? 'AUTO'
              : shutterLabel(manual.exposureNs!),
          onSelect: (label) => onManual(
            manual.copyWith(
              exposureNs: () => label == 'AUTO'
                  ? null
                  : stops.firstWhere((v) => shutterLabel(v) == label),
            ),
          ),
        );
      case ProControl.wb:
        final modes = [
          for (final m in _whiteBalances.keys)
            if (caps.awbModes.contains(m)) m,
        ];
        return StopList(
          labels: ['AUTO', for (final m in modes) _whiteBalances[m]!],
          selected: manual.awb == null ? 'AUTO' : _whiteBalances[manual.awb]!,
          onSelect: (label) => onManual(
            manual.copyWith(
              awb: () => label == 'AUTO'
                  ? null
                  : modes.firstWhere((m) => _whiteBalances[m] == label),
            ),
          ),
        );
      case ProControl.focus:
        return Row(
          children: [
            const SizedBox(width: 12),
            StopChip(
              label: 'AF',
              selected: manual.focus == null,
              onTap: () => onManual(manual.copyWith(focus: () => null)),
            ),
            const SizedBox(width: 4),
            const Text('∞', style: TextStyle(color: dimWhite)),
            Expanded(
              child: ThinSlider(
                // 왼쪽 끝이 무한대(먼 풍경), 오른쪽으로 갈수록 가까이.
                value: manual.focus ?? 0,
                min: 0,
                max: caps.minFocus > 0 ? caps.minFocus : 1,
                onChanged: caps.minFocus > 0
                    ? (v) => onManual(manual.copyWith(focus: () => v))
                    : null,
              ),
            ),
            const Icon(Icons.local_florist_outlined, color: dimWhite, size: 16),
            const SizedBox(width: 16),
          ],
        );
      case ProControl.ev:
        if (!manual.exposureAuto) {
          return const Center(
            child: Text(
              'ISO나 셔터를 직접 정하면 EV는 쓰지 않습니다',
              style: TextStyle(color: dimWhite, fontSize: 12),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ThinSlider(
            value: exposure,
            min: minExposure,
            max: maxExposure,
            onChanged: maxExposure > minExposure ? onExposure : null,
          ),
        );
    }
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.name,
    required this.value,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final String value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 64,
        child: Column(
          mainAxisAlignment: .center,
          children: [
            Text(
              name,
              style: TextStyle(
                color: selected ? const Color(0xFFFFD60A) : dimWhite,
                fontSize: 11,
                fontWeight: .w600,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              value,
              style: TextStyle(
                color: selected ? Colors.white : const Color(0xCCFFFFFF),
                fontSize: 13,
                fontWeight: .w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
