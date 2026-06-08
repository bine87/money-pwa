import '../models/category.dart';

/// 사용 중인 카테고리를 삭제했을 때 기존 거래를 모아두는 "미분류" 카테고리의 id.
/// type별로 따로 둔다(거래는 자기 type에 맞는 미분류로 옮겨진다).
const String uncategorizedExpenseId = 'uncategorized_expense';
const String uncategorizedIncomeId = 'uncategorized_income';

/// 해당 type의 미분류 카테고리 id.
String uncategorizedIdFor(String type) =>
    type == 'income' ? uncategorizedIncomeId : uncategorizedExpenseId;

/// 해당 id가 미분류(삭제 금지 대상)인지.
bool isUncategorizedId(String id) =>
    id == uncategorizedExpenseId || id == uncategorizedIncomeId;

/// 해당 type의 미분류 카테고리(대분류, 자식 없음). 옛 파일에 없으면 만들어 붙인다.
Category uncategorizedCategory(String type) => Category(
  id: uncategorizedIdFor(type),
  name: '미분류',
  type: type,
  parentId: '',
  sortOrder: _uncategorizedSortOrder,
);

/// 미분류는 항상 같은 type의 목록 맨 뒤에 오도록 큰 값을 준다.
const int _uncategorizedSortOrder = 9999;

/// 앱 최초 실행 시 categories.json이 없으면 자동 생성하는 기본 카테고리.
///
/// 2단계 구조: 대분류(parentId 없음) → 소분류(parentId = 대분류 id).
/// id/parentId/type은 영어, name은 한글. sortOrder는 형제 그룹 안에서 10 단위 간격.
const List<Category> defaultCategories = [
  // ── 지출 대분류 ──────────────────────────────────────────────
  Category(id: 'food', name: '식비', type: 'expense', sortOrder: 10),
  Category(id: 'transport', name: '교통', type: 'expense', sortOrder: 20),
  Category(id: 'housing', name: '주거', type: 'expense', sortOrder: 30),
  Category(id: 'communication', name: '통신', type: 'expense', sortOrder: 40),
  Category(id: 'medical', name: '의료', type: 'expense', sortOrder: 50),
  Category(id: 'shopping', name: '쇼핑', type: 'expense', sortOrder: 60),
  Category(id: 'subscription', name: '구독', type: 'expense', sortOrder: 70),
  Category(id: 'leisure', name: '여가', type: 'expense', sortOrder: 80),
  Category(id: 'other_expense', name: '기타', type: 'expense', sortOrder: 90),
  Category(
    id: uncategorizedExpenseId,
    name: '미분류',
    type: 'expense',
    sortOrder: _uncategorizedSortOrder,
  ),
  // ── 지출 소분류 ──────────────────────────────────────────────
  Category(id: 'food_grocery', name: '식료품', type: 'expense', parentId: 'food', sortOrder: 10),
  Category(id: 'food_dining', name: '외식', type: 'expense', parentId: 'food', sortOrder: 20),
  Category(id: 'food_cafe', name: '카페/간식', type: 'expense', parentId: 'food', sortOrder: 30),
  Category(id: 'transport_public', name: '대중교통', type: 'expense', parentId: 'transport', sortOrder: 10),
  Category(id: 'transport_taxi', name: '택시', type: 'expense', parentId: 'transport', sortOrder: 20),
  Category(id: 'transport_car', name: '자가용/주유', type: 'expense', parentId: 'transport', sortOrder: 30),
  Category(id: 'housing_rent', name: '월세/관리비', type: 'expense', parentId: 'housing', sortOrder: 10),
  Category(id: 'housing_utility', name: '공과금', type: 'expense', parentId: 'housing', sortOrder: 20),
  Category(id: 'communication_mobile', name: '휴대폰', type: 'expense', parentId: 'communication', sortOrder: 10),
  Category(id: 'communication_internet', name: '인터넷', type: 'expense', parentId: 'communication', sortOrder: 20),
  Category(id: 'medical_hospital', name: '병원', type: 'expense', parentId: 'medical', sortOrder: 10),
  Category(id: 'medical_pharmacy', name: '약국', type: 'expense', parentId: 'medical', sortOrder: 20),
  Category(id: 'shopping_clothes', name: '의류', type: 'expense', parentId: 'shopping', sortOrder: 10),
  Category(id: 'shopping_living', name: '생활용품', type: 'expense', parentId: 'shopping', sortOrder: 20),
  Category(id: 'subscription_ott', name: 'OTT', type: 'expense', parentId: 'subscription', sortOrder: 10),
  Category(id: 'subscription_membership', name: '멤버십', type: 'expense', parentId: 'subscription', sortOrder: 20),
  Category(id: 'leisure_hobby', name: '취미', type: 'expense', parentId: 'leisure', sortOrder: 10),
  Category(id: 'leisure_travel', name: '여행', type: 'expense', parentId: 'leisure', sortOrder: 20),
  // ── 수입 대분류 (소분류는 사용자가 필요 시 추가) ─────────────────
  Category(id: 'salary', name: '급여', type: 'income', sortOrder: 10),
  Category(id: 'bonus', name: '보너스', type: 'income', sortOrder: 20),
  Category(id: 'interest', name: '이자', type: 'income', sortOrder: 30),
  Category(id: 'other_income', name: '기타수입', type: 'income', sortOrder: 40),
  Category(
    id: uncategorizedIncomeId,
    name: '미분류',
    type: 'income',
    sortOrder: _uncategorizedSortOrder,
  ),
];
