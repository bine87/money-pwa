import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 도움말 화면.
///
/// 가계부의 주요 기능을 한 곳에 모아 설명한다(읽기 전용). 메인 메뉴 가장 아래
/// "도움말"에서 연다. 외부 링크/네트워크 없이 정적 텍스트만 보여준다.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  /// 앱 버전 문자열("1.1.4 (6)")을 읽어온다. 실패하면 빈 문자열.
  Future<String> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return '${info.version} (${info.buildNumber})';
    } catch (_) {
      return '';
    }
  }

  /// 기능 설명 묶음. (제목, 아이콘, 설명) 순서대로 화면에 카드로 펼친다.
  static const List<_HelpItem> _items = [
    _HelpItem(
      Icons.add_circle_outline,
      '수입·지출 기록',
      '오른쪽 아래 "지출"·"수입" 버튼으로 거래를 추가합니다. 날짜·금액·카테고리·'
          '항목·메모를 넣고, 목록에서 거래를 누르면 수정하거나 삭제할 수 있습니다.',
    ),
    _HelpItem(
      Icons.menu_book_outlined,
      '여러 장부 관리',
      '생활비·용돈처럼 가계부를 여러 권으로 나눠 쓸 수 있습니다. 상단 제목을 누르면 '
          '장부를 고르거나 순서를 바꾸고, "장부 관리"에서 추가·이름변경·삭제합니다. '
          '본문을 좌우로 밀면 이전·다음 장부로 바로 넘어갑니다.',
    ),
    _HelpItem(
      Icons.lock_outline,
      '장부 잠금',
      '장부마다 비밀번호를 걸 수 있습니다. 잠긴 장부는 비밀번호를 맞춰야 내용을 봅니다.',
    ),
    _HelpItem(
      Icons.category_outlined,
      '카테고리 관리',
      '대분류·소분류 2단계로 카테고리를 정리합니다. 쓰던 카테고리를 지우면 그 거래는 '
          '"미분류"로 자동 옮겨집니다.',
    ),
    _HelpItem(
      Icons.search,
      '검색',
      '항목·메모·금액(범위)을 AND/OR 조건으로, 기간(이번 달·최근 1년·전체) 안에서 '
          '찾습니다. 검색 결과를 골라 카테고리·태그를 한 번에 바꿀 수도 있습니다.',
    ),
    _HelpItem(
      Icons.bar_chart_outlined,
      '분석',
      '월별·연별 추이를 막대 차트로 보고, 카테고리별 지출·수입 비중을 확인합니다.',
    ),
    _HelpItem(
      Icons.request_quote_outlined,
      '태그·청구',
      '거래에 태그를 달아 묶어 볼 수 있습니다. "청구" 버튼으로 즐겨찾는 태그의 최근 '
          '거래를 바로 검색해 합계를 확인합니다.',
    ),
    _HelpItem(
      Icons.tune,
      '보기 옵션',
      '메뉴에서 "오늘로 이동"·"올해 보기"·"만원 단위"로 목록 보기 방식을 바꿉니다.',
    ),
    _HelpItem(
      Icons.sms_outlined,
      '문자 자동 등록 (안드로이드)',
      '카드 승인 문자를 받아 지출로 자동 등록합니다. 장부별로 켜고 끄며, 발신번호 '
          '필터를 둘 수 있습니다. 안드로이드에서만 동작합니다.',
    ),
    _HelpItem(
      Icons.backup_outlined,
      '백업·복원',
      '모든 장부를 zip 한 개로 묶어 저장하고 되돌립니다. 파일로 직접 저장하거나 '
          'Google Drive에 올릴 수 있고, 비밀번호로 백업을 암호화할 수 있습니다.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('도움말')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          Text('가계부 사용 안내', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            '서버 없이 내 기기에만 저장되는 가계부입니다. 주요 기능을 아래에 정리했습니다.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          for (final item in _items) ...[
            _HelpCard(item: item),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          Card(
            color: theme.colorScheme.surfaceContainerHighest,
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('만든 사람'),
                  SizedBox(height: 4),
                  SelectableText('2002tic@daum.net'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: FutureBuilder<String>(
              future: _loadVersion(),
              builder: (context, snapshot) {
                final version = snapshot.data ?? '';
                return Text(
                  version.isEmpty ? '가계부' : '가계부 v$version',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 도움말 한 항목(아이콘·제목·설명).
class _HelpItem {
  const _HelpItem(this.icon, this.title, this.body);

  final IconData icon;
  final String title;
  final String body;
}

/// [_HelpItem] 하나를 카드로 그린다.
class _HelpCard extends StatelessWidget {
  const _HelpCard({required this.item});

  final _HelpItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(item.icon, color: theme.colorScheme.primary),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(item.body, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
