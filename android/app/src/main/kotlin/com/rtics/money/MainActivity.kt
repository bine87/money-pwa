package com.rtics.money

import android.Manifest
import android.content.pm.PackageManager
import androidx.annotation.NonNull
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter ↔ 네이티브 SMS 다리.
 *
 * 채널 `com.rtics.money/sms`로 다음을 노출한다(파싱/등록은 전부 Dart):
 *  - `hasPermission`    : RECEIVE_SMS 권한 보유 여부(Boolean)
 *  - `requestPermission`: 권한 요청 → 사용자가 응답하면 부여 여부(Boolean) 콜백
 *  - `drainPending`     : 쌓인 수신 SMS를 모두 반환하고 큐를 비움(List<Map>)
 */
class MainActivity : FlutterActivity() {
    private val channelName = "com.rtics.money/sms"
    private val permissionRequestCode = 4201

    /** 권한 요청 결과를 돌려줄 대기 중인 Flutter 호출(동시 1건). */
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(hasSmsPermission())
                    "requestPermission" -> requestSmsPermission(result)
                    "drainPending" -> result.success(SmsQueue.drain(this))
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasSmsPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.RECEIVE_SMS) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestSmsPermission(result: MethodChannel.Result) {
        if (hasSmsPermission()) {
            result.success(true)
            return
        }
        // 이전 요청이 응답을 못 받고 남아 있으면 정리한다(중복 요청 방지).
        pendingPermissionResult?.success(false)
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.RECEIVE_SMS),
            permissionRequestCode,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != permissionRequestCode) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingPermissionResult?.success(granted)
        pendingPermissionResult = null
    }
}
