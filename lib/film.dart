// 필터 정의와 "현상"(필터를 입혀 JPEG로 다시 저장) 처리, 야간 모드 합성.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'settings.dart';

class Film {
  const Film(this.name, this.matrix);

  final String name;

  /// 색 변환표 (4줄 × 5칸). 한 줄이 R, G, B, A이고 마지막 칸은 더해지는 밝기(0~255).
  /// 미리보기(ColorFilter)와 저장 사진(develop)이 같은 표를 쓴다.
  final List<double> matrix;

  bool get isOriginal => listEquals(matrix, _identity);

  ColorFilter get colorFilter => ColorFilter.matrix(matrix);
}

// 새 필터는 여기에 한 줄 추가. 단계는 왼쪽부터 차례로 적용된다.
final films = <Film>[
  Film('원본', _identity),
  Film('선명', _combine([_contrast(1.08), _saturation(1.18)])),
  Film(
    '하늘',
    _combine([
      _brightness(-6),
      _warmth(-0.04),
      _contrast(1.08),
      _saturation(1.2),
    ]),
  ),
  Film(
    '산',
    _combine([_gain(1, 1.06, 0.96), _contrast(1.1), _saturation(1.15)]),
  ),
  Film('도시', _combine([_warmth(-0.03), _contrast(1.15), _saturation(0.9)])),
  Film('노을', _combine([_warmth(0.07), _contrast(1.05), _saturation(1.12)])),
  Film('흑백', _combine([_saturation(0), _contrast(1.2)])),
];

const _identity = <double>[
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// 채도. 0이면 흑백, 1이면 그대로.
List<double> _saturation(double s) {
  const r = 0.2126, g = 0.7152, b = 0.0722;
  return [
    r * (1 - s) + s, g * (1 - s), b * (1 - s), 0, 0, //
    r * (1 - s), g * (1 - s) + s, b * (1 - s), 0, 0, //
    r * (1 - s), g * (1 - s), b * (1 - s) + s, 0, 0, //
    0, 0, 0, 1, 0, //
  ];
}

/// 대비. 중간 밝기(128)를 기준으로 늘린다.
List<double> _contrast(double c) {
  final o = 128 * (1 - c);
  return [
    c, 0, 0, 0, o, //
    0, c, 0, 0, o, //
    0, 0, c, 0, o, //
    0, 0, 0, 1, 0, //
  ];
}

/// 색온도. 양수면 따뜻하게(노랗게), 음수면 차갑게(파랗게).
List<double> _warmth(double t) => _gain(1 + t, 1, 1 - t);

List<double> _gain(double r, double g, double b) => [
  r, 0, 0, 0, 0, //
  0, g, 0, 0, 0, //
  0, 0, b, 0, 0, //
  0, 0, 0, 1, 0, //
];

List<double> _brightness(double o) => [
  1, 0, 0, 0, o, //
  0, 1, 0, 0, o, //
  0, 0, 1, 0, o, //
  0, 0, 0, 1, 0, //
];

List<double> _combine(List<List<double>> steps) =>
    steps.reduce((done, next) => _multiply(next, done));

/// a × b (b를 먼저 적용하고 a를 적용).
List<double> _multiply(List<double> a, List<double> b) => [
  for (var i = 0; i < 4; i++)
    for (var j = 0; j < 5; j++)
      [for (var k = 0; k < 4; k++) a[i * 5 + k] * b[k * 5 + j]]
              .reduce((x, y) => x + y) +
          (j == 4 ? a[i * 5 + 4] : 0),
];

/// 찍은 JPEG에 필터를 입히고 화면비대로 자른다. 해상도를 줄이지 않고,
/// 날짜·기종 같은 EXIF 정보도 지킨다.
/// '원본' 필터에 4:3이면 카메라가 준 파일을 손대지 않고 돌려준다.
Future<Uint8List> develop(
  Uint8List jpeg,
  Film film, {
  FrameRatio ratio = FrameRatio.standard,
}) async {
  final crop = ratio.longOverShort;
  if (film.isOriginal && crop == null) return jpeg;
  // 수천만 픽셀을 만지므로 화면이 멈추지 않게 다른 isolate에서 한다.
  return compute(_develop, (jpeg, film.isOriginal ? null : film.matrix, crop));
}

Uint8List _develop((Uint8List, List<double>?, double?) job) {
  final (jpeg, m, crop) = job;
  final decoded = img.decodeJpg(jpeg);
  if (decoded == null) throw const FormatException('JPEG를 읽지 못했어요');
  // 폰을 옆으로 들고 찍은 사진은 EXIF의 회전 정보대로 실제로 돌려 둔다.
  var image = img.bakeOrientation(decoded);
  if (crop != null) image = _cropCenter(image, crop);
  if (m != null) _applyMatrix(image, m);
  return img.encodeJpg(image, quality: 95);
}

/// 가운데를 긴 변 ÷ 짧은 변 = [longOverShort] 비율로 잘라낸다. 가로 사진도 세로 사진도 된다.
img.Image _cropCenter(img.Image image, double longOverShort) {
  final landscape = image.width >= image.height;
  var long = landscape ? image.width : image.height;
  var short = landscape ? image.height : image.width;
  if (long / short < longOverShort) {
    short = (long / longOverShort).round();
  } else {
    long = (short * longOverShort).round();
  }
  final w = landscape ? long : short, h = landscape ? short : long;
  return img.copyCrop(
    image,
    x: (image.width - w) ~/ 2,
    y: (image.height - h) ~/ 2,
    width: w,
    height: h,
  )..exif = img.ExifData.from(image.exif);
}

void _applyMatrix(img.Image image, List<double> m) {
  final px = image.buffer.asUint8List();
  final step = image.numChannels;
  int clamp(double v) => v < 0 ? 0 : (v > 255 ? 255 : v.round());
  for (var i = 0; i + 2 < px.length; i += step) {
    final r = px[i].toDouble(), g = px[i + 1].toDouble(), b = px[i + 2];
    px[i] = clamp(m[0] * r + m[1] * g + m[2] * b + m[4]);
    px[i + 1] = clamp(m[5] * r + m[6] * g + m[7] * b + m[9]);
    px[i + 2] = clamp(m[10] * r + m[11] * g + m[12] * b + m[14]);
  }
}

/// 야간 모드: 연달아 찍은 [frames]를 손떨림만큼 맞춰 겹친 뒤 평균을 낸다.
/// 여러 장의 평균이라 어두운 곳의 노이즈(자글자글함)가 크게 줄어든다.
/// 첫 장이 기준이고, 그 사이 움직인 것(차, 사람)은 첫 장 그대로 둔다.
Future<Uint8List> developStack(
  List<Uint8List> frames,
  Film film, {
  FrameRatio ratio = FrameRatio.standard,
}) {
  return compute(_developStack, (
    frames,
    film.isOriginal ? null : film.matrix,
    ratio.longOverShort,
  ));
}

Uint8List _developStack((List<Uint8List>, List<double>?, double?) job) {
  final (frames, m, crop) = job;
  final base = img.decodeJpg(frames.first);
  if (base == null) throw const FormatException('JPEG를 읽지 못했어요');
  final w = base.width, h = base.height, ch = base.numChannels;
  final px = base.toUint8List();
  final ref = _Pyramid(px, w, h, ch);

  final sum = Uint16List(w * h * 3);
  final count = Uint8List(w * h)..fillRange(0, w * h, 1);
  for (var i = 0, p = 0; i < w * h; i++, p += ch) {
    sum[i * 3] = px[p];
    sum[i * 3 + 1] = px[p + 1];
    sum[i * 3 + 2] = px[p + 2];
  }

  for (final jpeg in frames.skip(1)) {
    final frame = img.decodeJpg(jpeg);
    if (frame == null || frame.width != w || frame.height != h) continue;
    final fpx = frame.toUint8List();
    final fch = frame.numChannels;
    final other = _Pyramid(fpx, w, h, fch);
    final (dx, dy) = ref.align(other);
    final w2 = ref.w2;
    for (var y = math.max(0, -dy); y < math.min(h, h - dy); y++) {
      final ry = math.min(y >> 1, ref.h2 - 1);
      final oy = math.min((y + dy) >> 1, ref.h2 - 1);
      for (var x = math.max(0, -dx); x < math.min(w, w - dx); x++) {
        // 움직인 물체는 겹치지 않는다 (유령처럼 비치는 것 방지).
        final diff =
            ref.g2[ry * w2 + math.min(x >> 1, w2 - 1)] -
            other.g2[oy * w2 + math.min((x + dx) >> 1, w2 - 1)];
        if (diff > 24 || diff < -24) continue;
        final i = y * w + x, s = ((y + dy) * w + x + dx) * fch;
        sum[i * 3] += fpx[s];
        sum[i * 3 + 1] += fpx[s + 1];
        sum[i * 3 + 2] += fpx[s + 2];
        count[i]++;
      }
    }
  }

  for (var i = 0, p = 0; i < w * h; i++, p += ch) {
    final n = count[i], half = n >> 1;
    px[p] = (sum[i * 3] + half) ~/ n;
    px[p + 1] = (sum[i * 3 + 1] + half) ~/ n;
    px[p + 2] = (sum[i * 3 + 2] + half) ~/ n;
  }

  var image = img.bakeOrientation(base);
  if (crop != null) image = _cropCenter(image, crop);
  if (m != null) _applyMatrix(image, m);
  return img.encodeJpg(image, quality: 95);
}

/// 사진 위치 맞추기용 회색 사진 세 벌: 원래 크기, 1/2, 1/8.
class _Pyramid {
  _Pyramid(Uint8List px, int w, int h, int ch)
    : w1 = w,
      h1 = h,
      w2 = w ~/ 2,
      h2 = h ~/ 2,
      w8 = w ~/ 8,
      h8 = h ~/ 8,
      g1 = Uint8List(w * h) {
    for (var i = 0, p = 0; i < w * h; i++, p += ch) {
      g1[i] = (px[p] + 2 * px[p + 1] + px[p + 2]) >> 2;
    }
    g2 = _shrink(g1, w1, w2, h2, 2);
    g8 = _shrink(g2, w2, w8, h8, 4);
  }

  final int w1, h1, w2, h2, w8, h8;
  final Uint8List g1;
  late final Uint8List g2, g8;

  static Uint8List _shrink(Uint8List src, int sw, int w, int h, int f) {
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var s = 0;
        for (var yy = 0; yy < f; yy++) {
          final row = (y * f + yy) * sw + x * f;
          for (var xx = 0; xx < f; xx++) {
            s += src[row + xx];
          }
        }
        out[y * w + x] = s ~/ (f * f);
      }
    }
    return out;
  }

  /// [other]가 이 사진에서 얼마나 밀려 있는지 (원래 크기 화소).
  /// 작은 사진에서 크게 찾고, 큰 사진에서 다듬는다.
  (int, int) align(_Pyramid other) {
    var (x, y) = _search(g8, other.g8, w8, h8, 0, 0, math.min(12, w8 ~/ 6), 1);
    (x, y) = _search(g2, other.g2, w2, h2, x * 4, y * 4, 3, 2);
    return _search(g1, other.g1, w1, h1, x * 2, y * 2, 1, 4);
  }

  /// ([cx], [cy]) 둘레 ±[r] 안에서 두 사진의 차이가 가장 작은 밀림.
  static (int, int) _search(
    Uint8List a,
    Uint8List b,
    int w,
    int h,
    int cx,
    int cy,
    int r,
    int step,
  ) {
    final mx = cx.abs() + r + w ~/ 10, my = cy.abs() + r + h ~/ 10;
    if (mx * 2 >= w || my * 2 >= h) return (cx, cy);
    var best = (cx, cy);
    var bestScore = double.infinity;
    for (var dy = cy - r; dy <= cy + r; dy++) {
      for (var dx = cx - r; dx <= cx + r; dx++) {
        var s = 0, n = 0;
        for (var y = my; y < h - my; y += step) {
          final ra = y * w, rb = (y + dy) * w + dx;
          for (var x = mx; x < w - mx; x += step) {
            final d = a[ra + x] - b[rb + x];
            s += d < 0 ? -d : d;
            n++;
          }
        }
        final score = s / n;
        if (score < bestScore) {
          bestScore = score;
          best = (dx, dy);
        }
      }
    }
    return best;
  }
}
