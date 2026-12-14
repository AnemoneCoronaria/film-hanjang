---
name: project-structure
description: flutter_application_1(풍경용 카메라 앱 "필름 한 장")의 전체 구조(폴더, 화면, 필터, 설정, 프로/야간 모드, 고쳐 쓰는 카메라 플러그인, 검증 명령). 이 프로젝트의 코드를 찾거나 고치거나 파일을 추가하기 전에 사용한다.
---

# flutter_application_1 구조

2026-12-15 기준. 코드와 다르면 코드가 맞다. 구조를 바꾸면 이 파일도 고친다.

도심·하늘·산 풍경을 찍는 무음 카메라 앱. 대상 기기는 사용자의 갤럭시 S23 울트라(adb 모델 SM-S918N, Android 주 대상).
앱 이름 "필름 한 장"은 임시 이름이다 (패키지명과 앱 ID는 아직 안 바꿈).

## 폴더

```
lib/main.dart            앱 시작, 세로 고정, 흑백(monochrome) 테마
lib/camera_screen.dart   카메라 화면. 촬영 모드(야간/사진/프로), 야간 연속 촬영, 타이머, 저장 줄. appName 상수
lib/controls.dart        작은 부품: TextTab(모드), QuickButton(위 줄), FilmSwatch(필터 원), LastPhoto, ZoomPill,
                         ShutterButton(진행 고리), StopList, ThinSlider, 가림막·격자·초점 painter
lib/settings.dart        CameraSettings(저장: shared_preferences), FrameRatio(4:3/16:9/1:1), 설정 시트(스위치만)
lib/level.dart           수평계, 삼성 방식 (sensors_plus 가속도계). 세워 찍기: 가로선(좌우) + 가운데 원·점(상하).
                         눕혀 찍기(30° 안): 고정 십자 + 움직이는 원. 맞으면 노란색 + 진동
lib/gallery.dart         저장: 안드로이드는 MethodChannel "film/gallery" → DCIM/Camera, 실패·iOS는 gal
lib/pro_panel.dart       프로 모드 조절판: ISO, 셔터, WB, 초점, EV
lib/camera_extras.dart   고친 플러그인과 이야기하는 MethodChannel "film/camera"
lib/film.dart            필터 목록 films, develop()(화면비 자르기 + 필터 + JPEG), developStack()(야간 합성)
lib/volume_shutter.dart  볼륨 버튼 셔터: MethodChannel "film/keys" (설정 volumeShutter, 기본 켜짐)
android/.../MainActivity.kt  "film/gallery" 채널: MediaStore로 DCIM/Camera에 저장 (갤러리 "카메라" 앨범)
                         "film/keys" 채널: dispatchKeyEvent에서 볼륨 키를 가로채 "shutter" 전달 (소리 크기 안 바뀜)
packages/camera_android_camerax/   고쳐 쓰는 카메라 플러그인 사본 (pubspec dependency_overrides)
test/widget_test.dart    모드 선택, 야간 합성(노이즈 감소), develop() 해상도·회전·색·자르기, FrameRatio 테스트
```

`build/`, `.dart_tool/`, `.widget_preview/`는 생성물이므로 고치지 않는다.

## 고쳐 쓰는 플러그인 (packages/camera_android_camerax)

원본은 pub의 camera_android_camerax 0.7.6+4. 바꾼 곳은 모두 "필름 한 장" 주석이 있다.
- `FilmExtras.java` (새 파일): 화질 우선 플래그, 확장 기능(AUTO/NIGHT/HDR) 선택, 프로 모드(Camera2 interop), 실제 ISO·셔터 읽기
- `CameraAndroidCameraxPlugin.java`: FilmExtras 등록
- `ImageCaptureProxyApi.java`: 화질 우선이면 CAPTURE_MODE_MAXIMIZE_QUALITY
- `ProcessCameraProviderProxyApi.java`: bind를 `FilmExtras.bind`에 맡김. 확장 기능이 켜지면 ImageAnalysis를 빼고 켜고,
  실패하면 보통 카메라로 켠다. 실제 적용 여부는 채널 메서드 `active` (앱은 '삼성 자동 보정' 배지/안내로 보여 줌)
- `PreviewProxyApi.java`: 확장 기능이 꺼져 있을 때만 capture callback(실제 ISO·셔터) 붙임
- `build.gradle.kts`: camera-extensions 추가

플러그인 버전을 올리려면 이 수정을 새 버전에 다시 해야 한다. 이 폴더는 analysis에서 제외되어 있다.

## 화면 배치 (위에서 아래)

빠른 버튼 줄(타이머 · 화면비 · 필터 · 밝기 · 설정) → 미리보기(화면 너비 가득, 아래에 확대 버튼과 열리는 조절판:
필터 원 / 밝기 슬라이더 / 프로 조절판) → 촬영 모드 탭 → 최근 사진 · 셔터 · 카메라 전환.

## 흐름

```
CameraScreen → configure(화질 우선, 확장 기능) → CameraController(ResolutionPreset.max, JPEG)
  사진/프로: takePicture() → 저장 줄(한 장씩) → develop(사진, 필터, 화면비) → Gallery.save → DCIM/Camera
  야간:      초점·노출 고정 → 6장 연속 → developStack(맞춰 겹치기 + 평균) → Gallery.save
```

- 이 갤럭시는 CameraX 확장 기능 중 AUTO만 열어 준다 (NIGHT·HDR 없음). 그래서
  - 야간 모드 = 앱이 직접 합성 (`_stacking`). 연속 촬영을 빠르게 하려고 화질 우선은 끈다
  - 설정의 "삼성 자동 보정" = 사진 모드에서 AUTO 확장 기능 (`samsungAuto`)
- developStack: 회색 사진을 1/8 → 1/2 → 원래 크기로 손떨림 밀림을 찾고, 첫 장과 많이 다른 곳(움직인 물체)은 겹치지 않는다
- 화질 우선이나 확장 기능이 바뀌면 카메라를 다시 켠다 (`_config` vs `_openedConfig`)
- 프로 모드에서 ISO나 셔터 중 하나만 정하면 다른 하나는 그 순간 값으로 고정된다 (Camera2 제약)
- 필터 추가: `film.dart`의 `films`에 `_combine([...])`로 한 줄. 테스트는 '원본', '선명', '흑백' 이름에 기댄다
- 화면비·타이머는 위쪽 빠른 버튼에서 바꾼다 (설정 시트에는 격자·수평계·화질 우선·볼륨 버튼 촬영·삼성 자동 보정 스위치)
- 미리보기(ColorFilter)와 저장 사진(develop)은 같은 색 변환표를 쓴다
- '원본' + 4:3은 카메라 JPEG를 다시 인코딩하지 않는다. 화면비 자르기는 가로·세로 사진 모두 긴 변 기준
- UI는 세로 고정, 촬영 방향은 잠그지 않는다. CameraPreview가 미리보기 회전을 보정한다
- 셔터 소리 없음. 진동 + 화면 깜빡임
- 상태 관리는 `setState`만 쓴다

## 검증

```
flutter analyze
flutter test
dart format --output=none --set-exit-if-changed lib test
flutter build apk --release   # Java 수정은 빌드해야 확인된다
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell monkey -p com.example.flutter_application_1 -c android.intent.category.LAUNCHER 1
adb exec-out screencap -p > 스크래치패드/x.png   # 폰 화면이 켜져 있어야 한다
```

## 배포

- GitHub: AnemoneCoronaria/film-hanjang (공개). README(사용법·화면), docs/ARCHITECTURE.md(구조도), docs/images(화면 캡처)
- 앱 ID com.filmhanjang.camera. 릴리스 서명 키 android/app/film-release.jks + android/key.properties (git에 안 올림)
- 새 버전: pubspec version 올리기 → flutter build apk --release → gh release create vX.Y.Z <apk>
- 커밋 이메일은 GitHub noreply (저장소 git config). 화면 캡처는 개인 화면·얼굴이 안 보이게 확인 후 올린다

adb 위치: ~/Library/Android/sdk/platform-tools/adb. 사용자가 폰을 쓰는 중이면 adb로 누르지 않는다.
