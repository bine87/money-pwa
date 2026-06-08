import '../models/category.dart';

/// 앱 최초 실행 시 categories.json이 없으면 자동 생성하는 기본 카테고리.
///
/// Plan 기준: 지출 9개 + 수입 4개. id는 영어, name은 한글로 표시한다.
/// sortOrder는 type별로 10 단위 간격을 둬서 나중에 사이에 끼워 넣기 쉽게 한다.
const List<Category> defaultCategories = [
  // 지출
  Category(id: 'food', name: '식비', type: 'expense', sortOrder: 10),
  Category(id: 'transport', name: '교통', type: 'expense', sortOrder: 20),
  Category(id: 'housing', name: '주거', type: 'expense', sortOrder: 30),
  Category(id: 'communication', name: '통신', type: 'expense', sortOrder: 40),
  Category(id: 'medical', name: '의료', type: 'expense', sortOrder: 50),
  Category(id: 'shopping', name: '쇼핑', type: 'expense', sortOrder: 60),
  Category(id: 'subscription', name: '구독', type: 'expense', sortOrder: 70),
  Category(id: 'leisure', name: '여가', type: 'expense', sortOrder: 80),
  Category(id: 'other_expense', name: '기타', type: 'expense', sortOrder: 90),
  // 수입
  Category(id: 'salary', name: '급여', type: 'income', sortOrder: 10),
  Category(id: 'bonus', name: '보너스', type: 'income', sortOrder: 20),
  Category(id: 'interest', name: '이자', type: 'income', sortOrder: 30),
  Category(id: 'other_income', name: '기타수입', type: 'income', sortOrder: 40),
];
