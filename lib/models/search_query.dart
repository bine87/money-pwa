import 'transaction.dart';

/// 여러 조건을 묶는 방식. AND = 모두 만족, OR = 하나라도 만족.
enum SearchCombine { and, or }

/// 검색 대상 기간.
/// [recentTwoMonths]는 지난달 1일부터 이번 달 말일까지(=최근 두 달).
enum SearchPeriod { thisMonth, recentTwoMonths, lastYear, all }

/// 거래 검색 조건. 화면이 입력값으로 만들어 [matches]로 거래를 거른다.
///
/// - **항목/메모**: 부분일치(대소문자 무시). 비어 있으면 그 조건은 사용하지 않는다.
/// - **금액**: [amountMin]~[amountMax] 범위(양끝 포함). 한쪽만 주면 이상/이하로 동작한다.
///   둘 다 null이면 금액 조건은 사용하지 않는다.
/// - **카테고리**: [categoryIds]에 든 categoryId만 통과. 비어 있으면(미지정) 모든
///   카테고리를 대상으로 본다. 대분류를 고르면 그 소분류 id들까지 펼쳐 담아 넘긴다.
/// - **태그**: [tags] 중 어느 하나라도 거래의 태그에 들면 통과. 비어 있으면 사용 안 함.
/// - **결합**: 사용 중인 조건들을 [combine](AND/OR)로 묶는다. 그래서 카테고리도
///   AND면 다른 조건과 함께 만족해야 하고, OR면 그 카테고리 거래는 모두 통과한다.
///
/// 순수 Dart(모델)라 Flutter 의존이 없고 단위 테스트로 검증한다.
class SearchQuery {
  final String item;
  final String memo;
  final int? amountMin;
  final int? amountMax;
  final Set<String> categoryIds;
  final Set<String> tags;
  final SearchCombine combine;
  final SearchPeriod period;

  const SearchQuery({
    this.item = '',
    this.memo = '',
    this.amountMin,
    this.amountMax,
    this.categoryIds = const {},
    this.tags = const {},
    this.combine = SearchCombine.and,
    this.period = SearchPeriod.lastYear,
  });

  bool get _hasItem => item.trim().isNotEmpty;
  bool get _hasMemo => memo.trim().isNotEmpty;
  bool get _hasAmount => amountMin != null || amountMax != null;
  bool get _hasCategory => categoryIds.isNotEmpty;
  bool get _hasTags => tags.isNotEmpty;

  /// 기간을 빼고, 실제로 사용 중인 검색 조건이 하나라도 있는지.
  bool get hasCriteria =>
      _hasItem || _hasMemo || _hasAmount || _hasCategory || _hasTags;

  /// [period]가 가리키는 날짜 구간 (from, to) — 양끝 포함, [now] 기준.
  /// 저장소에서 이 구간의 거래만 읽어오는 데 쓴다.
  (DateTime from, DateTime to) range(DateTime now) {
    switch (period) {
      case SearchPeriod.thisMonth:
        return (
          DateTime(now.year, now.month, 1),
          DateTime(now.year, now.month + 1, 0), // 그 달 말일
        );
      case SearchPeriod.lastYear:
        return (
          DateTime(now.year - 1, now.month, now.day),
          DateTime(now.year, now.month, now.day),
        );
      case SearchPeriod.recentTwoMonths:
        return (
          DateTime(now.year, now.month - 1, 1), // 지난달 1일
          DateTime(now.year, now.month + 1, 0), // 이번 달 말일
        );
      case SearchPeriod.all:
        return (DateTime(0), DateTime(9999, 12, 31));
    }
  }

  /// [t]가 검색 조건을 만족하는지. 사용 중인 조건이 없으면(기간만 지정) 항상 true.
  /// (기간 필터는 저장소의 loadRange가 이미 적용하므로 여기선 필드 조건만 본다.)
  bool matches(Transaction t) {
    if (!hasCriteria) return true;
    final checks = <bool>[];
    if (_hasItem) {
      checks.add(t.item.toLowerCase().contains(item.trim().toLowerCase()));
    }
    if (_hasMemo) {
      checks.add(t.memo.toLowerCase().contains(memo.trim().toLowerCase()));
    }
    if (_hasAmount) {
      final okMin = amountMin == null || t.amount >= amountMin!;
      final okMax = amountMax == null || t.amount <= amountMax!;
      checks.add(okMin && okMax);
    }
    if (_hasCategory) {
      checks.add(categoryIds.contains(t.categoryId));
    }
    if (_hasTags) {
      // 거래의 태그 중 어느 하나라도 선택한 태그에 들면 통과.
      checks.add(t.tags.any(tags.contains));
    }
    return combine == SearchCombine.and
        ? checks.every((c) => c)
        : checks.any((c) => c);
  }
}
