package com.example.flutter_application_1

import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class MainActivity : FlutterActivity() {
    /** 볼륨 버튼을 셔터로 쓰는 중인지 (앱의 카메라 화면이 켜고 끈다). */
    @Volatile
    private var volumeShutter = false
    private var keys: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 볼륨 버튼 → 앱에 "shutter"를 알린다. 켜져 있는 동안은 소리 크기를 바꾸지 않는다.
        keys = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "film/keys").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "setVolumeShutter") {
                    volumeShutter = call.arguments == true
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        }
        // 사진을 삼성 기본 카메라와 같은 곳(DCIM/Camera)에 저장한다 → 갤러리의 "카메라" 앨범.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "film/gallery")
            .setMethodCallHandler { call, result ->
                if (call.method != "saveToCamera") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                // Android 9 이하는 앱 쪽(gal 패키지)에서 저장한다.
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")!!
                val takenAt = call.argument<Number>("takenAt")?.toLong()
                    ?: System.currentTimeMillis()
                Thread {
                    try {
                        saveToCamera(bytes, takenAt)
                        runOnUiThread { result.success(true) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("save", e.message, null) }
                    }
                }.start()
            }
    }

    // Flutter 화면보다 먼저 볼륨 버튼을 가로챈다.
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val volume = event.keyCode == KeyEvent.KEYCODE_VOLUME_UP ||
            event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN
        if (volumeShutter && volume) {
            // 꾹 누르고 있어도 한 번만 찍는다.
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                keys?.invokeMethod("shutter", null)
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    private fun saveToCamera(bytes: ByteArray, takenAt: Long) {
        // 삼성 카메라처럼 20261215_143012.jpg. 같은 초에 찍으면 시스템이 뒤에 (1)을 붙인다.
        val name = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date(takenAt))
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "$name.jpg")
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
            put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_DCIM}/Camera")
            put(MediaStore.Images.Media.DATE_TAKEN, takenAt)
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
            values,
        ) ?: error("갤러리에 파일을 만들지 못했습니다")
        try {
            contentResolver.openOutputStream(uri)!!.use { it.write(bytes) }
            contentResolver.update(
                uri,
                ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) },
                null,
                null,
            )
        } catch (e: Exception) {
            contentResolver.delete(uri, null, null)
            throw e
        }
    }
}
