package com.rtics.money

import android.content.Intent
import android.provider.Settings
import androidx.annotation.NonNull
import androidx.core.app.NotificationManagerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter ↔ 네이티브 알림 캡처 다리.
 *
 * 채널 `com.rtics.money/sms`로 다음을 노출한다(파싱/등록은 전부 Dart):
 *  - `hasPermission` : 알림 접근(NotificationListener) 허용 여부(Boolean)
 *  - `openSettings`  : 알림 접근 설정 화면 열기(권한은 사용자가 직접 토글) → 열었으면 true
 *  - `drainPending`  : 쌓인 수신 알림을 모두 반환하고 큐를 비움(List<Map>)
 */
class MainActivity : FlutterActivity() {
    private val channelName = "com.rtics.money/sms"

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(hasNotificationAccess())
                    "openSettings" -> {
                        openNotificationAccessSettings()
                        result.success(true)
                    }
                    "drainPending" -> result.success(SmsQueue.drain(this))
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasNotificationAccess(): Boolean =
        NotificationManagerCompat.getEnabledListenerPackages(this).contains(packageName)

    /** 알림 접근 권한은 다이얼로그로 못 받고 설정에서만 켤 수 있다. */
    private fun openNotificationAccessSettings() {
        startActivity(
            Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
    }
}
