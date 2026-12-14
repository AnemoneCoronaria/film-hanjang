import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'package:flutter_application_1/controls.dart';
import 'package:flutter_application_1/film.dart';
import 'package:flutter_application_1/main.dart';
import 'package:flutter_application_1/settings.dart';

Film film(String name) => films.firstWhere((f) => f.name == name);

void main() {
  testWidgets('촬영 모드를 바꿀 수 있다 (야간 모드도 늘 쓸 수 있다)', (tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump();

    await tester.tap(find.text('야간'));
    await tester.pump();

    final tab = tester.widget<TextTab>(find.widgetWithText(TextTab, '야간'));
    expect(tab.selected, isTrue);
  });

  test('야간 합성: 흔들려 밀린 사진들을 맞춰 겹치면 노이즈가 줄어든다', () async {
    const w = 320, h = 240;
    double scene(num x, num y) =>
        128 +
        60 * math.sin(x / 9) * math.cos(y / 7) +
        40 * math.sin((x + y) / 23);
    final random = math.Random(1);
    // 손떨림: 장마다 몇 화소씩 밀리고, 어두운 곳처럼 노이즈가 낀다.
    const shakes = [(0, 0), (5, -3), (-4, 2), (2, 6), (-6, -5), (3, 1)];
    final frames = [
      for (final (dx, dy) in shakes)
        img.encodeJpg(quality: 100, () {
          final image = img.Image(width: w, height: h);
          for (var y = 0; y < h; y++) {
            for (var x = 0; x < w; x++) {
              final v = (scene(x - dx, y - dy) + random.nextInt(41) - 20)
                  .clamp(0, 255)
                  .round();
              image.setPixelRgb(x, y, v, v, v);
            }
          }
          return image;
        }()),
    ];

    double error(img.Image image) {
      var sum = 0.0, n = 0;
      for (var y = 40; y < h - 40; y++) {
        for (var x = 40; x < w - 40; x++) {
          sum += (image.getPixel(x, y).r - scene(x, y)).abs();
          n++;
        }
      }
      return sum / n;
    }

    final single = error(img.decodeJpg(frames.first)!);
    final stacked = img.decodeJpg(await developStack(frames, film('원본')))!;
    expect((stacked.width, stacked.height), (w, h));
    expect(error(stacked), lessThan(single * 0.6));
  });

  test('화면비대로 가운데를 자른다 (가로 사진도 세로 사진도)', () async {
    Future<(int, int)> size(int w, int h, FrameRatio ratio) async {
      final jpg = img.encodeJpg(img.Image(width: w, height: h));
      final out = img.decodeJpg(await develop(jpg, film('원본'), ratio: ratio))!;
      return (out.width, out.height);
    }

    expect(await size(400, 300, FrameRatio.wide), (400, 225));
    expect(await size(300, 400, FrameRatio.wide), (225, 400));
    expect(await size(400, 300, FrameRatio.square), (300, 300));
  });

  test('미리보기에서 가리는 영역도 같은 비율이다', () {
    const box = Size(300, 400);
    expect(FrameRatio.standard.frameIn(box).size, box);
    expect(FrameRatio.wide.frameIn(box).size, const Size(225, 400));
    expect(FrameRatio.square.frameIn(box).size, const Size(300, 300));
  });

  test('원본은 카메라 파일을 그대로 저장한다', () async {
    final jpg = img.encodeJpg(img.Image(width: 4, height: 4));
    expect(await develop(jpg, film('원본')), same(jpg));
  });

  test('필터를 입혀도 해상도를 지키고 옆으로 찍은 사진을 바로 세운다', () async {
    // 가로 40 × 세로 30, "90도 돌려서 보여 줘"(EXIF 6)라고 적힌 빨간 사진.
    final source = img.Image(width: 40, height: 30);
    img.fill(source, color: img.ColorRgb8(204, 51, 34));
    source.exif.imageIfd.orientation = 6;

    final result = img.decodeJpg(
      await develop(img.encodeJpg(source), film('흑백')),
    )!;

    expect((result.width, result.height), (30, 40));
    expect(result.exif.imageIfd.hasOrientation, isFalse);
    final p = result.getPixel(15, 20);
    expect((p.r - p.b).abs(), lessThan(6));
  });

  test('선명 필터는 채도를 올린다', () async {
    final source = img.Image(width: 8, height: 8);
    img.fill(source, color: img.ColorRgb8(150, 110, 90));

    final p = img
        .decodeJpg(
          await develop(img.encodeJpg(source, quality: 100), film('선명')),
        )!
        .getPixel(4, 4);

    expect(p.r - p.b, greaterThan(60));
  });
}
