package com.rtics.money

import android.app.Notification
import android.content.Context
import android.provider.Telephony
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject

/**
 * 기본 문자 앱이 띄운 알림을 가로채 로컬 큐(SharedPreferences)에 쌓는다.
 *
 * RECEIVE_SMS 권한 대신 "알림 접근(NotificationListener)"을 쓴다. SMS 권한이 없으니
 * Play Protect가 사이드로딩을 막지 않는다. 파싱·필터·가계부 등록 같은 비즈니스 로직은
 * 전부 Dart가 책임진다. 여기서는 알림에서 `{sender(제목), body(본문), ts}` 한 건을
 * 뽑아 JSON 배열 끝에 덧붙이기만 한다. 앱이 다음에 실행될 때 [SmsQueue.drain]이 비운다.
 *
 * 이 서비스는 사용자가 설정에서 알림 접근을 켜두면 앱이 꺼져 있어도 시스템이 띄운다.
 */
class CardNotificationListener : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification) {
        // 기본 문자 앱이 띄운 알림만 본다(카카오톡 등 다른 앱 알림은 무시 → 큐 오염 방지).
        val defaultSms = Telephony.Sms.getDefaultSmsPackage(this)
        if (defaultSms != null) {
            if (sbn.packageName != defaultSms) return
        } else if (sbn.packageName !in FALLBACK_SMS_PACKAGES) {
            return
        }

        val extras = sbn.notification.extras
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        // BigTextStyle이면 EXTRA_BIG_TEXT에 멀티라인 전문이 들어온다(카드 승인 문자가 그렇다).
        // 없으면 한 줄 EXTRA_TEXT로 폴백한다.
        val body = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
            ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString().orEmpty()
        if (body.isBlank()) return

        SmsQueue.append(this, title, body, sbn.postTime)
    }

    private companion object {
        // getDefaultSmsPackage가 null일 때만 쓰는 보수적 폴백(흔한 문자 앱들).
        val FALLBACK_SMS_PACKAGES = setOf(
            "com.samsung.android.messaging",
            "com.google.android.apps.messaging",
            "com.android.mms",
        )
    }
}

/** 수신 알림 큐를 SharedPreferences에 JSON 배열로 보관하는 헬퍼. */
object SmsQueue {
    private const val PREFS = "money_sms_queue"
    private const val KEY = "pending"

    /** 처리 전 큐가 무한정 커지지 않게 최근 이 건수만 남긴다. */
    private const val MAX = 500

    fun append(context: Context, sender: String, body: String, ts: Long) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val arr = JSONArray(prefs.getString(KEY, "[]"))
        // 같은 알림이 갱신되며 여러 번 들어와도 한 번만 쌓는다(ts+body로 판정).
        for (i in 0 until arr.length()) {
            val o = arr.getJSONObject(i)
            if (o.optLong("ts") == ts && o.optString("body") == body) return
        }
        arr.put(
            JSONObject()
                .put("sender", sender)
                .put("body", body)
                .put("ts", ts)
        )
        while (arr.length() > MAX) arr.remove(0)
        prefs.edit().putString(KEY, arr.toString()).apply()
    }

    /** 쌓인 알림을 모두 돌려주고 큐를 비운다. */
    fun drain(context: Context): List<Map<String, Any>> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val arr = JSONArray(prefs.getString(KEY, "[]"))
        prefs.edit().putString(KEY, "[]").apply()
        val out = ArrayList<Map<String, Any>>(arr.length())
        for (i in 0 until arr.length()) {
            val o = arr.getJSONObject(i)
            out.add(
                mapOf(
                    "sender" to o.optString("sender"),
                    "body" to o.optString("body"),
                    "ts" to o.optLong("ts"),
                )
            )
        }
        return out
    }
}
