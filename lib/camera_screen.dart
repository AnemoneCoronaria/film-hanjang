// 카메라 화면: 미리보기, 확대, 초점, 밝기, 필터, 촬영 모드(야간/사진/프로), 무음 촬영, 저장.
//
// 화면 배치 (위에서 아래로)
//   빠른 버튼 줄   타이머 · 화면비 · 필터 · 밝기 · 설정
//   미리보기       화면 너비 가득. 아래쪽에 확대 버튼, 그 아래 열리는 조절판
//   촬영 모드      야간 · 사진 · 프로
//   셔터 줄        최근 사진 · 셔터 · 카메라 전환
import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';

import 'camera_extras.dart';
import 'controls.dart';
import 'film.dart';
import 'gallery.dart';
import 'level.dart';
import 'pro_panel.dart';
import 'settings.dart';
import 'volume_shutter.dart';

const appName = '필름 한 장';

/// 확대 버튼. 폰이 지원하는 범위 안의 것만 보인다.
const _zoomStops = [0.6, 1.0, 2.0, 3.0, 5.0];

/// 야간 모드에서 연달아 찍어 겹치는 장수.
const nightFrames = 6;

enum ShootingMode {
  night('야간'),
  photo('사진'),
  pro('프로');

  const ShootingMode(this.label);

  final String label;
}

/// 미리보기 아래쪽에 열리는 조절판.
enum _Panel { none, film, exposure }

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  late final AppLifecycleListener _lifecycle;

  // 카메라를 켜고 끄는 일은 이 줄에 세워서 한 번에 하나씩 한다.
  Future<void> _queue = Future.value();
  // 사진 저장도 한 장씩 (큰 사진 여러 장을 동시에 처리하면 메모리가 부족해진다).
  Future<void> _saveQueue = Future.value();

  CameraSettings _settings = const CameraSettings();
  Extensions _extensions = (auto: false, night: false, hdr: false);
  ShootingMode _mode = ShootingMode.photo;
  _Panel _panel = _Panel.none;

  List<CameraDescription> _cameras = [];
  CameraController? _controller;
  int _cameraIndex = 0;

  /// 지금 켜진 카메라를 만들 때 쓴 설정. 바뀌면 카메라를 다시 켠다.
  String? _openedConfig;

  /// 지금 카메라에 실제로 적용된 삼성 처리 ('none', 'auto', 'night', 'hdr').
  String _activeExtension = 'none';
  String? _error;
  bool _capturing = false;
  bool _flash = false;
  int _saving = 0;
  Uint8List? _lastPhoto;

  /// 야간 모드에서 지금까지 찍은 장수 (찍는 중이 아니면 null).
  int? _nightShots;

  double _zoom = 1, _minZoom = 1, _maxZoom = 1, _pinchStartZoom = 1;
  double _exposure = 0, _minExposure = 0, _maxExposure = 0;
  Offset? _focus;
  Timer? _focusTimer;

  int? _countdown;
  Timer? _countdownTimer;

  ManualCapabilities _caps = const ManualCapabilities();
  ManualSettings _manual = const ManualSettings();
  ProControl _proControl = ProControl.iso;
  Readout _readout = (iso: null, exposureNs: null);
  Timer? _readoutTimer;

  Film get _film =>
      films.firstWhere((f) => f.name == _settings.film, orElse: () => films[1]);

  /// 야간 모드를 삼성 처리 없이 앱이 직접 여러 장 겹쳐서 하는지.
  /// (이 갤럭시는 야간 처리를 다른 앱에 열어 주지 않는다.)
  bool get _stacking => _mode == ShootingMode.night && !_extensions.night;

  /// 삼성 처리(확장 기능) 중 무엇을 쓸지.
  String get _extension => switch (_mode) {
    ShootingMode.night when _extensions.night => 'night',
    ShootingMode.photo when _settings.samsungAuto && _extensions.auto => 'auto',
    _ => 'none',
  };

  /// 연속 촬영은 빨라야 장면이 덜 바뀌므로 화질 우선을 끈다.
  bool get _maximizeQuality => _settings.maximizeQuality && !_stacking;

  String get _config => '$_maximizeQuality/$_extension';

  @override
  void initState() {
    super.initState();
    // 앱이 안 보일 때는 카메라를 놓아주고, 돌아오면 다시 켠다.
    _lifecycle = AppLifecycleListener(
      onHide: () => _enqueue(_close),
      onShow: () => _enqueue(_open),
    );
    _enqueue(() async {
      final (settings, extensions) = await (
        CameraSettings.load(),
        CameraExtras.extensions(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _extensions = extensions;
      });
      await VolumeShutter.enable(settings.volumeShutter);
    });
    VolumeShutter.listen(_onVolumeButton);
    _enqueue(_open);
  }

  @override
  void dispose() {
    VolumeShutter.listen(null);
    VolumeShutter.enable(false);
    _lifecycle.dispose();
    _focusTimer?.cancel();
    _countdownTimer?.cancel();
    _readoutTimer?.cancel();
    _queue.whenComplete(() => _controller?.dispose());
    super.dispose();
  }

  void _enqueue(Future<void> Function() job) {
    _queue = _queue.then((_) => job());
  }

  Future<void> _close() async {
    _readoutTimer?.cancel();
    final old = _controller;
    if (old == null || !mounted) return;
    setState(() => _controller = null);
    await old.dispose();
  }

  Future<void> _open() async {
    await _close();
    if (!mounted) return;
    CameraController? next;
    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
        // 후면 카메라로 시작한다.
        final back = _cameras.indexWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
        );
        _cameraIndex = back < 0 ? 0 : back;
      }
      if (_cameras.isEmpty) throw CameraException('none', '카메라가 없어요.');
      final config = _config;
      await CameraExtras.configure(
        maximizeQuality: _maximizeQuality,
        extension: _extension,
      );
      next = CameraController(
        _cameras[_cameraIndex],
        ResolutionPreset.max, // 폰이 앱에 주는 가장 큰 해상도
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await next.initialize();
      final (minZoom, maxZoom, minExposure, maxExposure) = await (
        next.getMinZoomLevel(),
        next.getMaxZoomLevel(),
        next.getMinExposureOffset(),
        next.getMaxExposureOffset(),
      ).wait;
      if (!mounted) {
        await next.dispose();
        return;
      }
      setState(() {
        _controller = next;
        _openedConfig = config;
        _error = null;
        _minZoom = minZoom;
        _maxZoom = maxZoom;
        _zoom = 1.0.clamp(minZoom, maxZoom);
        _minExposure = minExposure;
        _maxExposure = maxExposure;
        _exposure = 0;
      });
      await next.setZoomLevel(_zoom);
      final active = await CameraExtras.active();
      if (!mounted) return;
      setState(() => _activeExtension = active);
      if (_extension != 'none' && active == 'none') {
        _toast('이 폰이 삼성 처리를 거부해서 일반 촬영으로 찍습니다');
      }
      await _applyMode();
    } catch (e) {
      await next?.dispose();
      if (!mounted) return;
      final denied = e is CameraException && e.code.contains('AccessDenied');
      setState(
        () => _error = denied
            ? '카메라 권한이 필요합니다.\n설정에서 허용한 뒤 다시 시도해 주세요.'
            : '카메라를 시작하지 못했습니다.',
      );
    }
  }

  /// 프로 모드면 수동 값을 적용하고 실제 값을 읽기 시작한다. 아니면 모두 자동으로 되돌린다.
  Future<void> _applyMode() async {
    _readoutTimer?.cancel();
    if (_mode != ShootingMode.pro) {
      await CameraExtras.setManual(const ManualSettings());
      return;
    }
    final caps = await CameraExtras.capabilities();
    if (!mounted) return;
    setState(() => _caps = caps);
    await CameraExtras.setManual(_manual);
    _readoutTimer = Timer.periodic(const Duration(milliseconds: 400), (
      _,
    ) async {
      final r = await CameraExtras.readout();
      if (mounted && r != _readout) setState(() => _readout = r);
    });
  }

  void _setMode(ShootingMode mode) {
    if (mode == _mode || _capturing) return;
    HapticFeedback.selectionClick();
    setState(() {
      _mode = mode;
      if (mode == ShootingMode.pro && _panel == _Panel.exposure) {
        _panel = _Panel.none; // 프로 모드는 조절판에 EV가 따로 있다.
      }
    });
    _enqueue(() => _config == _openedConfig ? _applyMode() : _open());
  }

  void _togglePanel(_Panel panel) {
    HapticFeedback.selectionClick();
    setState(() => _panel = _panel == panel ? _Panel.none : panel);
  }

  void _setManual(ManualSettings manual) {
    setState(() => _manual = manual);
    CameraExtras.setManual(manual);
  }

  void _changeSettings(CameraSettings next) {
    if (next.volumeShutter != _settings.volumeShutter) {
      VolumeShutter.enable(next.volumeShutter);
    }
    setState(() => _settings = next);
    next.save();
    if (_config != _openedConfig) _enqueue(_open);
  }

  void _openSettings() {
    showSettingsSheet(
      context,
      settings: _settings,
      samsungAutoAvailable: _extensions.auto,
      onChanged: _changeSettings,
    );
  }

  void _switchCamera() {
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    _enqueue(_open);
  }

  void _setZoom(double zoom) {
    final controller = _controller;
    if (controller == null) return;
    setState(() => _zoom = zoom.clamp(_minZoom, _maxZoom));
    controller.setZoomLevel(_zoom).catchError((_) {});
  }

  void _setExposure(double value) {
    setState(() => _exposure = value);
    _controller?.setExposureOffset(value).catchError((_) => value);
  }

  /// 누른 곳에 초점과 노출을 맞춘다. 프로 모드에서 직접 정한 값은 건드리지 않는다.
  void _focusAt(Offset position, Size box) {
    final controller = _controller;
    if (controller == null) return;
    final pro = _mode == ShootingMode.pro;
    final point = Offset(position.dx / box.width, position.dy / box.height);
    if (!pro || _manual.focus == null) {
      controller.setFocusPoint(point).catchError((_) {});
    }
    if (!pro || _manual.exposureAuto) {
      controller.setExposurePoint(point).catchError((_) {});
    }
    _focusTimer?.cancel();
    setState(() => _focus = position);
    _focusTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _focus = null);
    });
  }

  /// 볼륨 버튼. 설정 시트 같은 다른 화면이 위에 떠 있으면 찍지 않는다.
  void _onVolumeButton() {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    if (_controller == null || _capturing) return;
    _onShutter();
  }

  /// 셔터 버튼. 타이머가 켜져 있으면 세고 나서 찍고, 세는 중에 누르면 취소한다.
  void _onShutter() {
    if (_countdown != null) {
      _countdownTimer?.cancel();
      setState(() => _countdown = null);
      return;
    }
    if (_settings.timer == 0) {
      _shoot();
      return;
    }
    setState(() => _countdown = _settings.timer);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final left = _countdown! - 1;
      if (left > 0) {
        HapticFeedback.selectionClick();
        setState(() => _countdown = left);
        return;
      }
      timer.cancel();
      setState(() => _countdown = null);
      _shoot();
    });
  }

  Future<void> _shoot() async {
    final controller = _controller;
    if (controller == null || _capturing) return;
    final takenAt = DateTime.now();
    final film = _film, ratio = _settings.ratio, stacking = _stacking;
    // 소리 대신 진동과 화면 깜빡임으로 찍힌 걸 알려 준다.
    HapticFeedback.mediumImpact();
    setState(() {
      _capturing = _flash = true;
      _nightShots = stacking ? 0 : null;
    });
    Timer(const Duration(milliseconds: 90), () {
      if (mounted) setState(() => _flash = false);
    });
    try {
      if (stacking) {
        final frames = await _burst(controller);
        HapticFeedback.lightImpact(); // 이제 움직여도 된다
        _enqueueSave(
          frames.first,
          () => developStack(frames, film, ratio: ratio),
          takenAt,
        );
      } else {
        final bytes = await _take(controller);
        _enqueueSave(bytes, () => develop(bytes, film, ratio: ratio), takenAt);
      }
    } catch (e) {
      debugPrint('$e');
      _toast('촬영하지 못했습니다');
    } finally {
      if (mounted) {
        setState(() {
          _capturing = false;
          _nightShots = null;
        });
      }
    }
  }

  Future<Uint8List> _take(CameraController controller) async {
    final shot = await controller.takePicture();
    final bytes = await shot.readAsBytes();
    File(shot.path).delete().ignore(); // 임시 파일 정리
    return bytes;
  }

  /// 야간 모드: 초점과 밝기를 고정하고 [nightFrames]장을 연달아 찍는다.
  Future<List<Uint8List>> _burst(CameraController controller) async {
    await controller.setFocusMode(FocusMode.locked).catchError((_) {});
    await controller.setExposureMode(ExposureMode.locked).catchError((_) {});
    try {
      final frames = <Uint8List>[];
      for (var i = 0; i < nightFrames; i++) {
        frames.add(await _take(controller));
        if (mounted) setState(() => _nightShots = i + 1);
      }
      return frames;
    } finally {
      await controller.setExposureMode(ExposureMode.auto).catchError((_) {});
      await controller.setFocusMode(FocusMode.auto).catchError((_) {});
    }
  }

  /// [process]로 필터·합성을 하고 갤러리에 저장한다. 실패하면 [original]을 저장한다.
  void _enqueueSave(
    Uint8List original,
    Future<Uint8List> Function() process,
    DateTime takenAt,
  ) {
    if (mounted) setState(() => _saving++);
    _saveQueue = _saveQueue.then((_) => _save(original, process, takenAt));
  }

  Future<void> _save(
    Uint8List original,
    Future<Uint8List> Function() process,
    DateTime takenAt,
  ) async {
    String? problem;
    var photo = original;
    try {
      photo = await process();
    } catch (e) {
      debugPrint('$e');
      problem = '보정하지 못해 원본으로 저장했습니다';
    }
    var saved = false;
    try {
      // 갤러리 → 앨범 → "카메라"에 기본 카메라 사진과 함께 들어간다.
      await Gallery.save(photo, takenAt);
      saved = true;
    } on GalException catch (e) {
      problem = '저장하지 못했습니다: ${e.type.message}';
    } catch (e) {
      debugPrint('$e');
      problem = '저장하지 못했습니다';
    }
    if (!mounted) return;
    setState(() {
      _saving--;
      if (saved) _lastPhoto = photo;
    });
    if (problem != null) _toast(problem);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ───────────────────────── 화면 ─────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            const topBar = 52.0, bottomMin = 168.0;
            // 미리보기는 화면 너비를 가득 채운다 (작은 화면에서는 줄인다).
            final previewSize = _controller?.value.previewSize;
            final aspect = previewSize == null
                ? 3 / 4
                : previewSize.height / previewSize.width;
            var w = box.maxWidth, h = w / aspect;
            final maxH = box.maxHeight - topBar - bottomMin;
            if (h > maxH) {
              h = maxH;
              w = h * aspect;
            }
            return Column(
              children: [
                SizedBox(height: topBar, child: _topBar()),
                SizedBox(width: w, height: h, child: _viewfinder(Size(w, h))),
                Expanded(
                  child: Column(
                    mainAxisAlignment: .spaceEvenly,
                    children: [_modePicker(), _controls()],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _topBar() {
    final timerIcon = switch (_settings.timer) {
      3 => Icons.timer_3_outlined,
      10 => Icons.timer_10_outlined,
      _ => Icons.timer_off_outlined,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: .spaceBetween,
        children: [
          QuickButton(
            tooltip: '타이머',
            icon: timerIcon,
            active: _settings.timer > 0,
            onTap: () {
              HapticFeedback.selectionClick();
              final next = switch (_settings.timer) {
                0 => 3,
                3 => 10,
                _ => 0,
              };
              _changeSettings(_settings.copyWith(timer: next));
            },
          ),
          QuickButton(
            tooltip: '화면비',
            text: _settings.ratio.label,
            onTap: () {
              HapticFeedback.selectionClick();
              _changeSettings(_settings.copyWith(ratio: _settings.ratio.next));
            },
          ),
          QuickButton(
            tooltip: '필터',
            icon: Icons.auto_awesome_outlined,
            active: _panel == _Panel.film,
            onTap: () => _togglePanel(_Panel.film),
          ),
          QuickButton(
            tooltip: '밝기',
            icon: Icons.exposure,
            active: _panel == _Panel.exposure || _exposure.abs() >= 0.05,
            onTap: _mode == ShootingMode.pro || _maxExposure <= _minExposure
                ? null
                : () => _togglePanel(_Panel.exposure),
          ),
          QuickButton(
            tooltip: '설정',
            icon: Icons.settings_outlined,
            onTap: _openSettings,
          ),
        ],
      ),
    );
  }

  Widget _viewfinder(Size size) {
    if (_error case final error?) {
      return Center(
        child: Column(
          mainAxisSize: .min,
          children: [
            const Icon(
              Icons.no_photography_outlined,
              color: dimWhite,
              size: 32,
            ),
            const SizedBox(height: 12),
            Text(
              error,
              textAlign: .center,
              style: const TextStyle(color: dimWhite, height: 1.5),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => _enqueue(_open),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: faintWhite),
              ),
              child: const Text('다시 시도'),
            ),
          ],
        ),
      );
    }
    final controller = _controller;
    if (controller == null) {
      return const ColoredBox(color: Color(0xFF0A0A0A));
    }

    // previewSize는 가로 기준이라 세로 화면에서는 뒤집어 쓴다.
    final preview = controller.value.previewSize!;
    final ratio = _settings.ratio;
    final frame = ratio.frameIn(size);
    final stops = _zoomStops
        .where((z) => z >= _minZoom - 0.01 && z <= _maxZoom + 0.01)
        .toList();
    final panel = _panelContent();
    return Stack(
      fit: .expand,
      children: [
        // 미리보기와 그 위의 선들. 누르면 초점, 두 손가락으로 확대.
        GestureDetector(
          onScaleStart: (_) => _pinchStartZoom = _zoom,
          onScaleUpdate: (d) {
            if (d.pointerCount > 1) _setZoom(_pinchStartZoom * d.scale);
          },
          onTapUp: (d) => _focusAt(d.localPosition, size),
          child: Stack(
            fit: .expand,
            children: [
              ColorFiltered(
                colorFilter: _film.colorFilter,
                child: FittedBox(
                  fit: .cover,
                  clipBehavior: .hardEdge,
                  child: SizedBox(
                    width: preview.height,
                    height: preview.width,
                    child: CameraPreview(controller),
                  ),
                ),
              ),
              CustomPaint(painter: FrameMaskPainter(ratio)),
              if (_settings.grid) CustomPaint(painter: GridPainter(ratio)),
              if (_settings.level)
                Positioned.fromRect(rect: frame, child: const LevelIndicator()),
              if (_focus case final focus?)
                Positioned(
                  left: focus.dx - 36,
                  top: focus.dy - 36,
                  child: const IgnorePointer(
                    child: SizedBox.square(
                      dimension: 72,
                      child: CustomPaint(painter: FocusPainter()),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_mode == ShootingMode.pro) _proReadout(frame),
        if (_mode == ShootingMode.photo && _activeExtension == 'auto')
          Positioned(
            right: frame.left + 12,
            top: frame.top + 12,
            child: const _Badge('삼성 자동 보정', icon: Icons.auto_fix_high),
          ),
        if (_mode == ShootingMode.night)
          Positioned(
            left: 0,
            right: 0,
            top: frame.top + 14,
            child: Center(
              child: _Badge(
                _nightShots == null
                    ? '야간 · $nightFrames장 합성'
                    : '움직이지 마세요  $_nightShots/$nightFrames',
                icon: Icons.nightlight_round,
              ),
            ),
          ),
        if (_countdown case final count?)
          IgnorePointer(
            child: Center(
              child: Text(
                '$count',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 96,
                  fontWeight: .w200,
                ),
              ),
            ),
          ),
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: _flash ? 1 : 0,
            duration: const Duration(milliseconds: 120),
            child: const ColoredBox(color: Colors.black),
          ),
        ),
        // 아래쪽: 확대 버튼, 그 아래에 열린 조절판.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Column(
            mainAxisSize: .min,
            children: [
              ZoomPill(stops: stops, zoom: _zoom, onZoom: _setZoom),
              const SizedBox(height: 12),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                child: panel == null
                    ? SizedBox(
                        width: double.infinity,
                        height: size.height - frame.bottom,
                      )
                    : Container(
                        width: double.infinity,
                        color: const Color(0xA6000000),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: panel,
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 열려 있는 조절판의 내용. 프로 모드에서는 항상 프로 조절판이 열린다.
  Widget? _panelContent() {
    if (_panel == _Panel.film) return _filmPicker();
    if (_mode == ShootingMode.pro) {
      return ProPanel(
        caps: _caps,
        manual: _manual,
        readout: _readout,
        selected: _proControl,
        exposure: _exposure,
        minExposure: _minExposure,
        maxExposure: _maxExposure,
        onSelect: (c) => setState(() => _proControl = c),
        onManual: _setManual,
        onExposure: _setExposure,
      );
    }
    if (_panel == _Panel.exposure) return _exposureBar();
    return null;
  }

  /// 프로 모드: 카메라가 지금 실제로 쓰는 ISO와 셔터 속도.
  Widget _proReadout(Rect frame) {
    final (:iso, :exposureNs) = _readout;
    if (iso == null && exposureNs == null) return const SizedBox.shrink();
    return Positioned(
      left: frame.left + 12,
      top: frame.top + 12,
      child: _Badge(
        [
          if (iso != null) 'ISO $iso',
          if (exposureNs != null) shutterLabel(exposureNs),
        ].join('   '),
      ),
    );
  }

  Widget _exposureBar() {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          const SizedBox(width: 18),
          const Icon(Icons.wb_sunny_outlined, color: dimWhite, size: 18),
          Expanded(
            child: ThinSlider(
              value: _exposure,
              min: _minExposure,
              max: _maxExposure,
              onChanged: _setExposure,
            ),
          ),
          GestureDetector(
            onTap: () => _setExposure(0),
            child: SizedBox(
              width: 52,
              child: Text(
                evLabel(_exposure),
                textAlign: .center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: .w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _filmPicker() {
    return SizedBox(
      height: 68,
      child: ListView(
        scrollDirection: .horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        children: [
          for (final film in films)
            FilmSwatch(
              film: film,
              selected: film == _film,
              onTap: () {
                HapticFeedback.selectionClick();
                _changeSettings(_settings.copyWith(film: film.name));
              },
            ),
        ],
      ),
    );
  }

  Widget _modePicker() {
    return Row(
      mainAxisAlignment: .center,
      children: [
        for (final mode in ShootingMode.values)
          TextTab(
            name: mode.label,
            selected: mode == _mode,
            onTap: () => _setMode(mode),
          ),
      ],
    );
  }

  Widget _controls() {
    final ready = _controller != null && !_capturing;
    final night = _nightShots;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 36),
      child: Row(
        mainAxisAlignment: .spaceBetween,
        children: [
          // 방금 찍은 사진. 누르면 갤러리를 연다.
          LastPhoto(photo: _lastPhoto, saving: _saving > 0, onTap: Gal.open),
          ShutterButton(
            onPressed: ready ? _onShutter : null,
            countdown: _countdown,
            night: _mode == ShootingMode.night,
            progress: night == null ? null : night / nightFrames,
          ),
          SizedBox.square(
            dimension: 52,
            child: IconButton(
              tooltip: '카메라 전환',
              onPressed: ready && _countdown == null && _cameras.length > 1
                  ? _switchCamera
                  : null,
              style: IconButton.styleFrom(
                backgroundColor: const Color(0x24FFFFFF),
                foregroundColor: Colors.white,
                disabledForegroundColor: faintWhite,
              ),
              icon: const Icon(Icons.cameraswitch_outlined, size: 22),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: glass,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: .min,
          children: [
            if (icon != null) ...[
              Icon(icon, color: accent, size: 13),
              const SizedBox(width: 6),
            ],
            Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: .w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
