package com.rtics.money

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import org.json.JSONArray
import org.json.JSONObject

/**
 * 수신 SMS를 가로채 로컬 큐(SharedPreferences)에 쌓는다.
 *
 * RECEIVE_SMS + SMS_RECEIVED는 매니페스트 등록 리시버라 앱이 꺼져 있어도, 앱을 업데이트해도
 * 시스템이 직접 깨워 호출한다(알림 접근 서비스처럼 재바인딩이 끊길 일이 없다). 원본 SMS를
 * 1차 소스로 받으므로 발신번호·본문이 정확하다. 파싱·필터·가계부 등록 같은 비즈니스 로직은
 * 전부 Dart가 책임진다. 여기서는 멀티파트 메시지를 발신자 기준으로 이어붙여
 * `{sender, body, ts}` 한 건으로 만들고 큐에 덧붙이기만 한다. 앱이 다음에 실행될 때
 * [SmsQueue.drain]이 비운다.
 */
class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        if (messages.isEmpty()) return

        // 멀티파트는 같은 발신자로 쪼개져 오므로 body를 순서대로 이어붙인다.
        val sender = messages.first().displayOriginatingAddress ?: ""
        val body = buildString {
            for (m in messages) append(m.displayMessageBody ?: "")
        }
        if (body.isBlank()) return
        val ts = messages.first().timestampMillis

        SmsQueue.append(context, sender, body, ts)
    }
}

/** 수신 SMS 큐를 SharedPreferences에 JSON 배열로 보관하는 헬퍼. */
object SmsQueue {
    private const val PREFS = "money_sms_queue"
    private const val KEY = "pending"

    /** 처리 전 큐가 무한정 커지지 않게 최근 이 건수만 남긴다. */
    private const val MAX = 500

    fun append(context: Context, sender: String, body: String, ts: Long) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val arr = JSONArray(prefs.getString(KEY, "[]"))
        // 같은 SMS가 여러 번 들어와도 한 번만 쌓는다(ts+body로 판정).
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

    /** 쌓인 SMS를 모두 돌려주고 큐를 비운다. */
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
