/// 한 장부의 SMS 자동 등록 설정.
///
/// 수신 문자를 어떤 장부에 등록할지 가르는 규칙을 담는다. 모든 매칭은
/// **대소문자 구분 없는 부분 포함**으로 판정한다(한글이 대부분이라 사실상 부분 포함).
///
/// 내부 데이터는 영어 키, 값은 사용자가 넣은 문자열 그대로다.
class SmsLedgerConfig {
  /// 이 장부가 수신 문자로부터 자동 등록을 받을지 여부.
  final bool enabled;

  /// 본문에 이 중 하나라도 포함되어야 통과(비어 있으면 본문 조건 없음).
  final List<String> whitelist;

  /// 본문에 이 중 하나라도 포함되면 거부.
  final List<String> blacklist;

  /// 발신번호/발신자에 이 중 하나라도 포함되어야 통과(비어 있으면 발신자 조건 없음).
  final List<String> senderFilters;

  const SmsLedgerConfig({
    this.enabled = false,
    this.whitelist = const [],
    this.blacklist = const [],
    this.senderFilters = const [],
  });

  /// 주어진 발신자/본문이 이 장부에 등록될 자격이 있는지 판정한다.
  ///
  /// 순서: 발신자 필터 → 블랙리스트(거부 우선) → 화이트리스트.
  bool accepts(String sender, String body) {
    final lowerSender = sender.toLowerCase();
    final lowerBody = body.toLowerCase();

    // 공백뿐인 항목은 조건으로 치지 않는다(설정 화면에서 걸러지지만 방어적으로 처리).
    List<String> clean(List<String> xs) =>
        [for (final x in xs) if (x.trim().isNotEmpty) x.trim().toLowerCase()];
    bool containsAny(List<String> needles, String haystack) =>
        needles.any(haystack.contains);

    final senders = clean(senderFilters);
    final whites = clean(whitelist);
    final blacks = clean(blacklist);

    if (senders.isNotEmpty && !containsAny(senders, lowerSender)) return false;
    if (containsAny(blacks, lowerBody)) return false;
    if (whites.isNotEmpty && !containsAny(whites, lowerBody)) return false;
    return true;
  }

  factory SmsLedgerConfig.fromJson(Map<String, dynamic> json) {
    List<String> list(Object? v) =>
        v is List ? v.map((e) => e.toString()).toList() : const [];
    return SmsLedgerConfig(
      enabled: json['enabled'] == true,
      whitelist: list(json['whitelist']),
      blacklist: list(json['blacklist']),
      senderFilters: list(json['senderFilters']),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'whitelist': whitelist,
    'blacklist': blacklist,
    'senderFilters': senderFilters,
  };

  SmsLedgerConfig copyWith({
    bool? enabled,
    List<String>? whitelist,
    List<String>? blacklist,
    List<String>? senderFilters,
  }) {
    return SmsLedgerConfig(
      enabled: enabled ?? this.enabled,
      whitelist: whitelist ?? this.whitelist,
      blacklist: blacklist ?? this.blacklist,
      senderFilters: senderFilters ?? this.senderFilters,
    );
  }
}
