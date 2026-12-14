// "필름 한 장" 앱을 위해 이 플러그인 사본에 추가한 기능.
// 원래 플러그인에는 없는 것들이다:
//  - 화질 우선 촬영 (CAPTURE_MODE_MAXIMIZE_QUALITY)
//  - 삼성 자동 보정 (CameraX Extensions AUTO. 이 갤럭시는 앱에 야간·HDR은 열어 주지 않는다)
//  - 프로 모드 (ISO, 셔터 속도, 화이트밸런스, 수동 초점; Camera2 interop)
// 앱은 MethodChannel "film/camera"로 이 클래스와 이야기한다 (lib/camera_extras.dart).
package io.flutter.plugins.camerax;

import android.content.Context;
import android.hardware.camera2.CameraCaptureSession;
import android.hardware.camera2.CameraCharacteristics;
import android.hardware.camera2.CameraMetadata;
import android.hardware.camera2.CaptureRequest;
import android.hardware.camera2.CaptureResult;
import android.hardware.camera2.TotalCaptureResult;
import android.util.Range;
import androidx.annotation.NonNull;
import androidx.annotation.OptIn;
import androidx.camera.camera2.interop.Camera2CameraControl;
import androidx.camera.camera2.interop.Camera2CameraInfo;
import androidx.camera.camera2.interop.CaptureRequestOptions;
import androidx.camera.camera2.interop.ExperimentalCamera2Interop;
import androidx.camera.core.Camera;
import androidx.camera.core.CameraSelector;
import androidx.camera.core.ImageAnalysis;
import androidx.camera.core.UseCase;
import androidx.camera.extensions.ExtensionMode;
import androidx.camera.extensions.ExtensionsManager;
import androidx.camera.lifecycle.ProcessCameraProvider;
import androidx.core.content.ContextCompat;
import androidx.lifecycle.LifecycleOwner;
import com.google.common.util.concurrent.ListenableFuture;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

@OptIn(markerClass = ExperimentalCamera2Interop.class)
final class FilmExtras implements MethodChannel.MethodCallHandler {
  /** 다음에 만드는 ImageCapture가 화질 우선 모드를 쓸지. */
  static volatile boolean maximizeQuality = false;

  /** 다음에 카메라를 켤 때 쓸 확장 기능 (ExtensionMode.NONE이면 안 씀). */
  static volatile int extensionMode = ExtensionMode.NONE;

  /** 지금 켜진 카메라에 실제로 적용된 확장 기능 (켜려다 실패하면 NONE). */
  static volatile int activeExtension = ExtensionMode.NONE;

  private static volatile ExtensionsManager extensionsManager;
  private static volatile Camera camera;
  private static volatile Integer lastIso;
  private static volatile Long lastExposureNs;

  /** 미리보기 프레임마다 카메라가 실제로 쓴 ISO와 셔터 속도를 기억한다. */
  static final CameraCaptureSession.CaptureCallback captureCallback =
      new CameraCaptureSession.CaptureCallback() {
        @Override
        public void onCaptureCompleted(
            @NonNull CameraCaptureSession session,
            @NonNull CaptureRequest request,
            @NonNull TotalCaptureResult result) {
          final Integer iso = result.get(CaptureResult.SENSOR_SENSITIVITY);
          final Long exposure = result.get(CaptureResult.SENSOR_EXPOSURE_TIME);
          if (iso != null) lastIso = iso;
          if (exposure != null) lastExposureNs = exposure;
        }
      };

  private final Context context;
  private final MethodChannel channel;

  FilmExtras(@NonNull BinaryMessenger messenger, @NonNull Context context) {
    this.context = context;
    channel = new MethodChannel(messenger, "film/camera");
    channel.setMethodCallHandler(this);
  }

  void dispose() {
    channel.setMethodCallHandler(null);
  }

  /** 확장 기능을 켜 두었고 이 카메라가 지원하면, 확장 기능이 적용된 선택자로 바꾼다. */
  static CameraSelector selectorFor(@NonNull CameraSelector selector) {
    final ExtensionsManager manager = extensionsManager;
    final int mode = extensionMode;
    if (manager == null || mode == ExtensionMode.NONE) return selector;
    try {
      if (manager.isExtensionAvailable(selector, mode)) {
        return manager.getExtensionEnabledCameraSelector(selector, mode);
      }
    } catch (Exception ignored) {
      // 지원하지 않으면 그냥 기본 카메라로 찍는다.
    }
    return selector;
  }

  /**
   * 카메라를 켠다. 확장 기능을 켜 두었으면 그 카메라로 켜되, 확장 기능은 이미지 분석(ImageAnalysis)과
   * 함께 못 쓰는 폰이 많아서 분석은 빼고 켠다 (이 앱은 쓰지 않는다). 그래도 안 되면 보통 카메라로 켠다.
   */
  static Camera bind(
      @NonNull ProcessCameraProvider provider,
      @NonNull LifecycleOwner owner,
      @NonNull CameraSelector selector,
      @NonNull List<? extends UseCase> useCases) {
    final CameraSelector extended = selectorFor(selector);
    if (extended != selector) {
      final List<UseCase> withoutAnalysis = new ArrayList<>();
      for (UseCase useCase : useCases) {
        if (!(useCase instanceof ImageAnalysis)) withoutAnalysis.add(useCase);
      }
      try {
        final Camera bound =
            provider.bindToLifecycle(owner, extended, withoutAnalysis.toArray(new UseCase[0]));
        camera = bound;
        activeExtension = extensionMode;
        return bound;
      } catch (Exception e) {
        android.util.Log.w("FilmExtras", "extension bind failed, using normal camera", e);
        provider.unbindAll();
        // 다음에 다시 켤 때(미리보기 재개 등)도 같은 카메라를 쓰도록 이번 설정에서는 끈다.
        extensionMode = ExtensionMode.NONE;
      }
    }
    final Camera bound = provider.bindToLifecycle(owner, selector, useCases.toArray(new UseCase[0]));
    camera = bound;
    activeExtension = ExtensionMode.NONE;
    return bound;
  }

  @Override
  public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
    switch (call.method) {
      case "configure":
        maximizeQuality = Boolean.TRUE.equals(call.argument("maximizeQuality"));
        final String extension = call.argument("extension");
        if ("auto".equals(extension)) {
          extensionMode = ExtensionMode.AUTO;
        } else if ("night".equals(extension)) {
          extensionMode = ExtensionMode.NIGHT;
        } else if ("hdr".equals(extension)) {
          extensionMode = ExtensionMode.HDR;
        } else {
          extensionMode = ExtensionMode.NONE;
        }
        result.success(null);
        break;
      case "extensions":
        loadExtensions(result);
        break;
      case "capabilities":
        result.success(capabilities());
        break;
      case "setManual":
        setManual(call, result);
        break;
      case "active":
        result.success(extensionName(activeExtension));
        break;
      case "readout":
        final Map<String, Object> readout = new HashMap<>();
        readout.put("iso", lastIso);
        readout.put("exposureNs", lastExposureNs);
        result.success(readout);
        break;
      default:
        result.notImplemented();
    }
  }

  private static String extensionName(int mode) {
    switch (mode) {
      case ExtensionMode.AUTO:
        return "auto";
      case ExtensionMode.NIGHT:
        return "night";
      case ExtensionMode.HDR:
        return "hdr";
      default:
        return "none";
    }
  }

  /** 확장 기능을 준비하고, 후면 카메라가 자동 보정/야간/HDR을 지원하는지 알려 준다. */
  private void loadExtensions(@NonNull MethodChannel.Result result) {
    final Map<String, Boolean> available = new HashMap<>();
    final ListenableFuture<ProcessCameraProvider> providerFuture =
        ProcessCameraProvider.getInstance(context);
    providerFuture.addListener(
        () -> {
          try {
            final ListenableFuture<ExtensionsManager> managerFuture =
                ExtensionsManager.getInstanceAsync(context, providerFuture.get());
            managerFuture.addListener(
                () -> {
                  try {
                    final ExtensionsManager manager = managerFuture.get();
                    extensionsManager = manager;
                    final CameraSelector back = CameraSelector.DEFAULT_BACK_CAMERA;
                    available.put("night", manager.isExtensionAvailable(back, ExtensionMode.NIGHT));
                    available.put("hdr", manager.isExtensionAvailable(back, ExtensionMode.HDR));
                    available.put("auto", manager.isExtensionAvailable(back, ExtensionMode.AUTO));
                  } catch (Exception e) {
                    // 확장 기능을 못 쓰는 폰: 빈 결과를 돌려준다.
                    android.util.Log.w("FilmExtras", "extensions failed", e);
                  }
                  result.success(available);
                },
                ContextCompat.getMainExecutor(context));
          } catch (Exception e) {
            result.success(available);
          }
        },
        ContextCompat.getMainExecutor(context));
  }

  /** 지금 켜진 카메라가 수동 조절을 얼마나 지원하는지. */
  private Map<String, Object> capabilities() {
    final Map<String, Object> out = new HashMap<>();
    final Camera current = camera;
    if (current == null) return out;
    try {
      final Camera2CameraInfo info = Camera2CameraInfo.from(current.getCameraInfo());
      final int[] caps =
          info.getCameraCharacteristic(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES);
      boolean manualSensor = false;
      if (caps != null) {
        for (int cap : caps) {
          if (cap == CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR) {
            manualSensor = true;
          }
        }
      }
      out.put("manual", manualSensor);
      final Range<Integer> iso =
          info.getCameraCharacteristic(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE);
      if (iso != null) {
        out.put("isoMin", iso.getLower());
        out.put("isoMax", iso.getUpper());
      }
      final Range<Long> exposure =
          info.getCameraCharacteristic(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE);
      if (exposure != null) {
        out.put("exposureMinNs", exposure.getLower());
        out.put("exposureMaxNs", exposure.getUpper());
      }
      final Float minFocus =
          info.getCameraCharacteristic(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE);
      out.put("minFocus", minFocus == null ? 0.0 : minFocus.doubleValue());
      final int[] awb = info.getCameraCharacteristic(CameraCharacteristics.CONTROL_AWB_AVAILABLE_MODES);
      final List<Integer> awbModes = new ArrayList<>();
      if (awb != null) {
        for (int mode : awb) awbModes.add(mode);
      }
      out.put("awbModes", awbModes);
    } catch (Exception ignored) {
      // 확장 기능이 켜진 카메라 등: 수동 조절 없음.
    }
    return out;
  }

  /** 프로 모드 값을 적용한다. 값이 없는(null) 항목은 자동이다. 모두 null이면 원래대로 돌아간다. */
  private void setManual(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
    final Camera current = camera;
    if (current == null) {
      result.success(false);
      return;
    }
    final Number iso = call.argument("iso");
    final Number exposureNs = call.argument("exposureNs");
    final Number awb = call.argument("awb");
    final Number focus = call.argument("focus");

    final CaptureRequestOptions.Builder options = new CaptureRequestOptions.Builder();
    if (iso != null || exposureNs != null) {
      // Camera2는 ISO와 셔터 속도를 함께 정해야 해서, 자동인 쪽은 지금 값으로 고정한다.
      final Integer measuredIso = lastIso;
      final Long measuredExposure = lastExposureNs;
      options.setCaptureRequestOption(
          CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_OFF);
      options.setCaptureRequestOption(
          CaptureRequest.SENSOR_SENSITIVITY,
          iso != null ? iso.intValue() : (measuredIso != null ? measuredIso : 100));
      options.setCaptureRequestOption(
          CaptureRequest.SENSOR_EXPOSURE_TIME,
          exposureNs != null
              ? exposureNs.longValue()
              : (measuredExposure != null ? measuredExposure : 16_666_666L));
    }
    if (awb != null) {
      options.setCaptureRequestOption(CaptureRequest.CONTROL_AWB_MODE, awb.intValue());
    }
    if (focus != null) {
      options.setCaptureRequestOption(
          CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_OFF);
      options.setCaptureRequestOption(CaptureRequest.LENS_FOCUS_DISTANCE, focus.floatValue());
    }

    try {
      final ListenableFuture<Void> future =
          Camera2CameraControl.from(current.getCameraControl())
              .setCaptureRequestOptions(options.build());
      future.addListener(
          () -> {
            try {
              future.get();
              result.success(true);
            } catch (Exception e) {
              result.success(false);
            }
          },
          ContextCompat.getMainExecutor(context));
    } catch (Exception e) {
      result.success(false);
    }
  }
}
