/// RFC4180 규칙을 따르는 최소한의 CSV 인코딩/디코딩 유틸.
///
/// 외부 패키지 없이 직접 구현한다(의존성 최소화).
/// - 필드 구분자는 콤마, 레코드 구분자는 줄바꿈(`\n`).
/// - 필드에 콤마/따옴표/줄바꿈이 들어 있으면 큰따옴표로 감싼다.
/// - 필드 안의 큰따옴표(`"`)는 두 개(`""`)로 이스케이프한다.
/// - 디코딩 시 `\r\n`과 `\n`을 모두 레코드 구분자로 받아들인다.
class Csv {
  Csv._();

  /// 행(셀 리스트의 리스트)을 CSV 문자열로 만든다. 마지막에 줄바꿈을 붙인다.
  static String encode(List<List<String>> rows) {
    final buffer = StringBuffer();
    for (final row in rows) {
      buffer.writeln(row.map(_encodeCell).join(','));
    }
    return buffer.toString();
  }

  /// CSV 한 행(셀 리스트)을 한 줄 문자열로 만든다(줄바꿈 없음).
  static String encodeRow(List<String> cells) {
    return cells.map(_encodeCell).join(',');
  }

  static String _encodeCell(String cell) {
    final needsQuote =
        cell.contains(',') ||
        cell.contains('"') ||
        cell.contains('\n') ||
        cell.contains('\r');
    if (!needsQuote) return cell;
    final escaped = cell.replaceAll('"', '""');
    return '"$escaped"';
  }

  /// CSV 문자열 전체를 행(셀 리스트의 리스트)으로 디코딩한다.
  /// 빈 줄(마지막 줄바꿈 뒤 등)은 무시한다.
  static List<List<String>> decode(String text) {
    final rows = <List<String>>[];
    var cells = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;
    var cellStarted = false; // 현재 행에 글자가 하나라도 등장했는지

    void endCell() {
      cells.add(cell.toString());
      cell.clear();
    }

    void endRow() {
      // 완전히 빈 줄(셀도 글자도 없음)은 건너뛴다.
      if (cells.isEmpty && cell.isEmpty && !cellStarted) return;
      endCell();
      rows.add(cells);
      cells = <String>[];
      cellStarted = false;
    }

    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          final next = i + 1 < text.length ? text[i + 1] : '';
          if (next == '"') {
            cell.write('"');
            i++; // 이스케이프된 따옴표 건너뛰기
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
        continue;
      }

      switch (ch) {
        case '"':
          inQuotes = true;
          cellStarted = true;
        case ',':
          endCell();
          cellStarted = true;
        case '\r':
          // \r\n / \r 모두 한 줄 끝으로 처리. 뒤따르는 \n은 건너뛴다.
          endRow();
          if (i + 1 < text.length && text[i + 1] == '\n') i++;
        case '\n':
          endRow();
        default:
          cell.write(ch);
          cellStarted = true;
      }
    }

    // 마지막 줄에 줄바꿈이 없을 수도 있으니 마무리한다.
    endRow();
    return rows;
  }
}
