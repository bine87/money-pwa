# 거래 태그 기능 추가 — 작업 계획

> 새 세션에서 이 파일을 열어 **STEP 순서대로** 진행한다. 각 STEP은 독립 커밋 단위.
> 메모리 지침: 작업 완료 시 유저 승인 없이 커밋. 빌드/푸시는 `/build` + Claude가 직접 수행.

## Context

가계부를 **가족 생활비**와 **내 용돈** 두 용도로 함께 쓰려는 상황. 생활비는 용돈을 포함하는 상위 개념이라, 일정 기간마다 생활비를 와이프에게 청구해야 한다. 아직 받지 못한 돈을 추적하려고 거래에 `미수금생활카드` 같은 태그를 달고, 돈을 받으면 `생활카드`로 바꾸는 수동 워크플로우를 쓰고 있다.

거래에 **태그(여러 개)** 를 달 수 있게 하고, 자주 쓰는 태그를 장부별 즐겨찾기로 관리하며, 미수금 청구 워크플로우를 돕는 편의 기능(태그 검색·칩 표시·합계·일괄 변경)을 추가한다.

확정된 범위:
- 태그는 한 거래에 **여러 개** 가능
- 즐겨찾기 태그는 **장부별**(`tags.json`, 백업 포함)
- 편의 기능 4종 모두 포함
- 용돈↔생활비 양쪽 장부 동시 기록(교차 입력)은 **이번 범위 아님** — 다음 작업

기본 즐겨찾기 태그: `미수금생활카드`, `생활카드`, `미수금세금카드`, `세금카드`, `술사회`

---

## STEP 1 — 데이터 모델: Transaction에 tags 추가 ✅ (완료)

**파일:** `lib/models/transaction.dart`

- `final List<String> tags` 필드 추가(기본 `const []`), 생성자/`copyWith`에 반영.
- CSV에 `tags` 컬럼을 **맨 끝(8번째)** 추가 — `item`이 7번째로 추가됐던 하위호환 패턴을 그대로 따른다.
  - `csvHeader`에 `'tags'` 추가(길이 8).
  - 한 셀 안에 여러 태그를 `|`로 join. CSV 인코더가 셀 단위 따옴표를 처리하므로 콤마 충돌 없음. 입력 시 `|`는 제거(살균)한다.
  - 헬퍼 `static String encodeTags(List<String>)` / `static List<String> decodeTags(String)` 추가(빈 문자열·공백 제거).
  - `fromCells`: 허용 길이를 **6~8**로 확장. `tags: cells.length > 7 ? decodeTags(cells[7]) : const []`.
  - `toCells`: 끝에 `encodeTags(tags)` 추가.

**테스트:** `test/models_test.dart` — tags `toCells`/`fromCells` 라운드트립, 6/7컬럼 옛 CSV 하위호환(tags 빈 목록), `encodeTags`/`decodeTags`.

**검증:** `flutter test test/models_test.dart`

---

## STEP 2 — 즐겨찾기 태그 저장소(장부별) ✅ (완료)

**파일:** `lib/data/app_paths.dart`, `lib/data/tag_repository.dart`(신규)

- `app_paths.dart`: `File get tagsFile => File('${dataDir.path}/tags.json');` 추가(`categoriesFile` 옆, 백업 포함됨).
- `tag_repository.dart`: `CategoryRepository` 패턴을 따른 작은 저장소.
  - `load()`: 파일 없으면 기본 태그 5종 저장 후 반환. JSON은 문자열 배열.
  - `save(List<String>)`, `add(String)`(중복·공백 무시), `remove(String)`.
  - 기본 목록 상수 `_defaultTags`를 파일 상단에 둔다.

**테스트:** `test/tag_repository_test.dart`(신규) — `category_repository_test.dart` 패턴으로 기본값 생성/추가/삭제.

**검증:** `flutter test test/tag_repository_test.dart`

---

## STEP 3 — 거래 추가/수정 화면: 태그 입력 ✅ (완료)

**파일:** `lib/screens/transaction_form_screen.dart`

- `TagRepository`를 `RecentCategoryStore`와 같은 방식(`widget.transactions.paths`)으로 생성. `initState`에서 즐겨찾기 비동기 로드(`_favoriteTags`). 수정 모드면 `existing.tags`로 `_selectedTags` 초기화.
- 메모 필드 아래에 **태그 필드** 추가:
  - 선택된 태그를 `Wrap` + `Chip(onDeleted:)`로 표시(검색 화면 카테고리 칩 패턴 재사용).
  - "태그 추가" 버튼 → `_TagPicker` 바텀시트.
- `_TagPicker`(신규 private 위젯 — `_CategoryPicker` 패턴):
  - 상단: 직접 입력 `TextField` + "추가" → 입력 텍스트를 거래 태그에 추가.
  - "자주 쓰는 태그" 섹션: 즐겨찾기를 `FilterChip`으로 표시, 탭하면 거래 태그에 토글.
  - 편집 모드 토글(연필 아이콘): 각 즐겨찾기 칩에 삭제(x) → `TagRepository.remove`; "+ 즐겨찾기 추가" → 입력 다이얼로그로 `TagRepository.add`. 즐겨찾기 변경은 즉시 저장.
  - 닫으면 갱신된 선택 태그 목록 반환; 폼은 즐겨찾기 재로드.
- `_save()`에서 `Transaction(... tags: _selectedTags)` / `copyWith(tags: _selectedTags)`로 저장.

**검증:** `flutter analyze` + 앱 실행으로 태그 부착/즐겨찾기 추가·삭제 수동 확인.

---

## STEP 4 — 내역에 태그 칩 표시 ✅ (완료)

**파일:** `lib/screens/home_screen.dart`, `lib/screens/search_screen.dart`

- `_TransactionTile`(home)·`_ResultTile`(search)에 `transaction.tags`가 있으면 항목명 아래 작은 칩 줄(`Wrap`, 컴팩트 스타일)로 표시.
- 고밀도 레이아웃을 해치지 않도록 태그 없으면 줄 자체를 생략.

**검증:** 앱 실행으로 목록 칩 표시 확인.

---

## STEP 5 — 검색에서 태그 필터 ✅ (완료)

**파일:** `lib/models/search_query.dart`, `lib/screens/search_screen.dart`

- `SearchQuery`에 `Set<String> tags` 추가. `_hasTags`·`hasCriteria` 반영. `matches`에서 `checks.add(t.tags.any(tags.contains))`(어느 하나라도 일치).
- `search_screen.dart`: 카테고리 선택기 패턴을 복제한 **태그 선택기** 추가(즐겨찾기를 `TagRepository`로 로드해 체크박스/칩 선택). `_buildQuery`/`_summary`에 태그 반영.

**테스트:** `test/search_query_test.dart` — 태그 any-match, AND/OR 결합, 태그 미지정 시 통과.

**검증:** `flutter test test/search_query_test.dart` + 앱에서 태그 필터 동작.

---

## STEP 6 — 태그별 미수금 합계 ✅ (완료)

**파일:** `lib/screens/search_screen.dart`

- 검색 결과 헤더(현재 "n건")에 결과 금액 **합계**를 함께 표시: `n건 · 합계 1,234,000원`.
- 태그로 필터하면 그 태그의 미수금 총액이 바로 보인다. 수입/지출이 섞일 수 있으나 단일 태그 필터 시 보통 동일 구분이라 단순 합계로 충분(섞이면 `수입 …원 · 지출 …원`으로 분리 표기).

**검증:** 앱에서 태그 필터 후 합계 확인.

---

## STEP 7 — 일괄 태그 변경 ✅ (완료)

**파일:** `lib/screens/search_screen.dart`

- 검색 결과에 **선택 모드** 추가: "선택" 버튼으로 진입 → 각 결과에 체크박스, "전체 선택", 하단에 "태그 변경" 액션.
- "태그 변경" 다이얼로그: `제거할 태그`(선택 거래들의 태그 중)와 `추가할 태그`(즐겨찾기/직접입력) 지정 → 선택된 각 거래에 `tags = (tags - 제거) + 추가` 계산 후 `transactions.update`로 저장. 완료 후 재검색.
- 워크플로우: `미수금생활카드`로 검색 → 전체 선택 → `미수금생활카드` 제거 + `생활카드` 추가.

**테스트:** `test/transaction_repository_test.dart` — tags 포함 거래 저장→로드 라운드트립.

**검증:** `flutter test` 전체 통과 + 앱에서 일괄 변경 워크플로우 확인.

---

## 변경 파일 요약

| 파일 | 변경 | STEP |
|---|---|---|
| `lib/models/transaction.dart` | tags 필드 + CSV 인코딩/디코딩, 하위호환 | 1 |
| `lib/data/app_paths.dart` | `tagsFile` 경로 | 2 |
| `lib/data/tag_repository.dart` | 신규 — 장부별 즐겨찾기 저장소 + 기본값 | 2 |
| `lib/screens/transaction_form_screen.dart` | 태그 입력 필드 + `_TagPicker` ✅ | 3 |
| `lib/screens/home_screen.dart` | 내역 태그 칩 ✅ | 4 |
| `lib/models/search_query.dart` | tags 필터 ✅ | 5 |
| `lib/screens/search_screen.dart` | 태그 선택기 · 합계 · 선택/일괄변경 ✅ | 4,5,6,7 |
| `test/*` | 모델/검색/저장소 테스트 | 1,2,5,7 |

## 최종 검증

1. `flutter analyze` 통과.
2. `flutter test` 전체 통과.
3. 앱 실행으로 수동 확인:
   - 거래 추가 시 즐겨찾기 칩 + 직접 입력으로 태그 부착, 즐겨찾기 추가/삭제 동작.
   - 옛 데이터(태그 없는 CSV) 정상 로드, 저장 후 8컬럼으로 마이그레이션됨.
   - 홈/검색 목록에 태그 칩 표시.
   - 검색에서 `미수금생활카드` 필터 → 결과 + 합계 → 전체 선택 → `생활카드`로 일괄 변경 → 재검색 반영.
