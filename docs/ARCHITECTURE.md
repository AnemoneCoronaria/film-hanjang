# 구조

이 앱의 코드를 읽거나 고치려는 사람을 위한 문서입니다.

## 폴더

```
lib/
  main.dart             앱 시작. 세로 고정, 어두운 흑백 테마
  camera_screen.dart    카메라 화면 전체. 촬영 모드, 야간 연속 촬영, 타이머, 저장 줄
  controls.dart         작은 부품: 모드 탭, 빠른 버튼, 필터 원, 최근 사진, 확대 버튼, 셔터,
                        가림막·격자·초점 그림
  level.dart            수평계 (가속도 센서). 세워 찍기 / 눕혀 찍기 두 모양
  pro_panel.dart        프로 모드 조절판: ISO, 셔터, WB, 초점, EV
  settings.dart         설정 값과 저장(shared_preferences), 화면비, 설정 시트
  film.dart             필터(색 변환표), develop()(자르기+필터), developStack()(야간 합성)
  camera_extras.dart    고친 카메라 플러그인과 이야기하는 통로 ("film/camera")
  gallery.dart          사진 저장 ("film/gallery", 안 되면 gal 패키지)
  volume_shutter.dart   볼륨 버튼 셔터 ("film/keys")
android/app/src/main/kotlin/.../MainActivity.kt
                        DCIM/Camera에 저장, 볼륨 버튼 가로채기
packages/camera_android_camerax/
                        공식 카메라 플러그인(0.7.6+4)을 고친 사본 (pubspec의 dependency_overrides)
test/widget_test.dart   모드 선택, 야간 합성, 필터·회전·자르기, 화면비 테스트
```

## 모듈 관계

```mermaid
flowchart LR
  subgraph Dart["Flutter (lib/)"]
    screen["camera_screen"]
    film["film<br/>필터 · 야간 합성"]
    settings["settings"]
    level["level"]
    extras["camera_extras"]
    gallery["gallery"]
    volume["volume_shutter"]
  end
  subgraph Android["Android"]
    plugin["camera_android_camerax<br/>(고친 사본)"]
    fx["FilmExtras.java"]
    activity["MainActivity.kt"]
  end
  screen -- "camera 패키지" --> plugin
  extras -- "film/camera" --> fx
  fx --- plugin
  gallery -- "film/gallery" --> activity
  volume -- "film/keys" --> activity
  plugin --> cx["CameraX / Camera2"]
  activity --> ms["MediaStore → DCIM/Camera"]
  level --> sensor["가속도 센서 (sensors_plus)"]
  screen --> film & settings & level & extras & gallery & volume
```

## 촬영 흐름

```mermaid
sequenceDiagram
  participant U as 사용자
  participant S as camera_screen
  participant C as 카메라 (CameraX)
  participant F as film.dart (다른 isolate)
  participant G as 갤러리 (DCIM/Camera)

  U->>S: 셔터 또는 볼륨 버튼
  S->>S: 진동 + 화면 깜빡임 (소리 없음)
  alt 사진 · 프로 모드
    S->>C: takePicture()
    C-->>S: JPEG
    S->>F: develop(사진, 필터, 화면비)
  else 야간 모드
    S->>C: 초점·노출 고정
    loop 6장
      S->>C: takePicture()
    end
    S->>C: 초점·노출 자동으로
    S->>F: developStack(6장, 필터, 화면비)
  end
  F-->>S: 완성된 JPEG
  S->>G: Gallery.save (파일 이름 20261215_143012.jpg)
```

- 저장은 줄을 세워 한 장씩 처리합니다 (큰 사진 여러 장을 동시에 처리하면 메모리가 모자람).
- 처리하는 동안에도 다음 사진을 찍을 수 있습니다.

## 필터

- 필터 하나 = 4×5 색 변환표. 미리보기(`ColorFilter`)와 저장 사진(`develop`)이 **같은 표**를 씁니다.
- 새 필터는 `film.dart`의 `films`에 `_combine([...])`로 한 줄 추가합니다.
- "원본" + 4:3이면 카메라 JPEG를 다시 인코딩하지 않고 그대로 저장합니다.
- 사진의 EXIF(날짜, 기종)는 지키고, 회전 정보는 실제로 돌려서 저장합니다.

## 야간 합성 (`developStack`)

1. 첫 장을 기준으로 삼습니다.
2. 각 사진을 회색으로 바꾸고 1/8, 1/2 크기를 만듭니다.
3. 1/8 크기에서 크게(±96화소) 밀림을 찾고, 1/2 → 원래 크기에서 1화소까지 다듬습니다.
4. 밀린 만큼 맞춰 더합니다. 단, 첫 장과 밝기가 많이 다른 곳(움직인 물체)은 더하지 않습니다.
5. 평균을 내고, 회전 → 자르기 → 필터 → JPEG.

테스트에서 노이즈가 10.2 → 4.8로 줄었습니다 (6장일 때 이론상 최선은 약 4.2).

## 고친 카메라 플러그인

원본은 pub의 `camera_android_camerax` 0.7.6+4입니다. 바꾼 곳에는 "필름 한 장" 주석이 있습니다.

| 파일 | 바꾼 것 |
|---|---|
| `FilmExtras.java` (새 파일) | 화질 우선, 확장 기능(AUTO/NIGHT/HDR), 프로 모드(Camera2 interop), 실제 ISO·셔터 읽기 |
| `CameraAndroidCameraxPlugin.java` | FilmExtras 등록 |
| `ImageCaptureProxyApi.java` | 화질 우선이면 `CAPTURE_MODE_MAXIMIZE_QUALITY` |
| `ProcessCameraProviderProxyApi.java` | 카메라 켜기를 `FilmExtras.bind`에 맡김. 확장 기능이 켜지면 ImageAnalysis를 빼고 켜고, 실패하면 보통 카메라로 |
| `PreviewProxyApi.java` | 확장 기능이 꺼져 있을 때만 실제 ISO·셔터를 읽는 콜백을 붙임 |
| `build.gradle.kts` | `camera-extensions` 추가 |

플러그인 버전을 올리려면 이 수정을 새 버전에 다시 해야 합니다.

### 알아 둘 점

- 갤럭시 S23 울트라는 CameraX 확장 기능 중 **AUTO만** 앱에 열어 줍니다 (NIGHT·HDR 없음).
  그래서 야간 모드는 앱이 직접 합성하고, "삼성 자동 보정"이 AUTO를 씁니다.
- 프로 모드에서 ISO나 셔터 중 하나만 정하면, 다른 하나는 그 순간 값으로 고정됩니다 (Camera2는 둘을 함께 정해야 함).
- 화질 우선이나 확장 기능이 바뀌면 카메라를 다시 켭니다 (`_config`와 `_openedConfig` 비교).
- 화면은 세로로 고정이지만 촬영 방향은 잠그지 않습니다. 가로로 들고 찍으면 가로 사진이 됩니다.

## 검증

```
flutter analyze
flutter test
dart format --output=none --set-exit-if-changed lib test
flutter build apk --release
```

Java·Kotlin 수정은 빌드해야 확인됩니다.
