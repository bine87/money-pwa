import 'dart:convert';

/// 장부 비밀번호를 **가볍게 난독화**해 저장하기 위한 XOR 유틸.
///
/// 강한 암호화가 아니다 — 키가 코드에 하드코딩돼 있으므로, 파일을 그대로
/// 들여다봤을 때 비밀번호가 평문으로 보이지 않게 하는 정도의 목적이다.
/// (장부 데이터를 진짜로 보호하려면 백업 zip의 AES-256 암호화를 쓴다.)
///
/// 저장형은 `XOR(평문) → base64` 문자열. 빈 문자열이면 비밀번호 없음을 뜻한다.
class Secret {
  Secret._();

  /// 하드코딩 XOR 키. (바꾸면 기존에 저장된 비밀번호를 못 읽으니 주의)
  static const List<int> _key = [0x4D, 0x6F, 0x6E, 0x65, 0x79, 0x4B, 0x65, 0x79];

  /// 평문을 XOR 난독화한 base64 문자열로 바꾼다. 빈 입력은 빈 문자열.
  static String obfuscate(String plain) {
    if (plain.isEmpty) return '';
    final bytes = utf8.encode(plain);
    final out = List<int>.generate(
      bytes.length,
      (i) => bytes[i] ^ _key[i % _key.length],
    );
    return base64.encode(out);
  }

  /// [obfuscate]로 만든 저장형을 평문으로 되돌린다. 빈 입력은 빈 문자열.
  static String deobfuscate(String stored) {
    if (stored.isEmpty) return '';
    final bytes = base64.decode(stored);
    final out = List<int>.generate(
      bytes.length,
      (i) => bytes[i] ^ _key[i % _key.length],
    );
    return utf8.decode(out);
  }
}
