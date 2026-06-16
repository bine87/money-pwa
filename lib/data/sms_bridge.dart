import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 네이티브가 큐에 쌓아둔 수신 SMS 한 건.
class RawSms {
  final String sender;
  final String body;
  final DateTime receivedAt;

  const RawSms({
    required this.sender,
    required this.body,
    required this.receivedAt,
  });
}

/// Android 네이티브의 SMS capture/drain 기능을 부르는 다리.
///
/// 채널 `com.rtics.money/sms`로 권한 확인/요청과 큐 비우기를 호출한다.
/// **Android가 아니면 모든 메서드가 no-op**(false / 빈 리스트)이라,
/// 다른 플랫폼 빌드·동작에 영향이 없다.
class SmsBridge {
  static const MethodChannel _channel = MethodChannel('com.rtics.money/sms');

  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// RECEIVE_SMS 권한 보유 여부.
  Future<bool> hasPermission() async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('hasPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 권한을 요청하고, 사용자가 응답한 뒤 부여 여부를 돌려준다.
  Future<bool> requestPermission() async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 쌓인 수신 SMS를 모두 가져오고 네이티브 큐를 비운다.
  Future<List<RawSms>> drainPending() async {
    if (!_supported) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>('drainPending');
      if (raw == null) return const [];
      return raw.map((e) {
        final m = (e as Map).cast<dynamic, dynamic>();
        final ts = (m['ts'] as num?)?.toInt() ?? 0;
        return RawSms(
          sender: (m['sender'] as String?) ?? '',
          body: (m['body'] as String?) ?? '',
          receivedAt: DateTime.fromMillisecondsSinceEpoch(ts),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }
}
