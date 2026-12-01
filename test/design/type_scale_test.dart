import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/design/tokens/omni_colors.dart';
import 'package:omni_app/design/tokens/omni_typography.dart';

/// Không cỡ chữ nào trong thang chung dưới 12.
///
/// `micro` từng là 11 và đi vào `labelSmall` — dòng phụ của mọi dòng việc
/// ("KAWAI HAT-5 · Phục chế T9"), nhãn thanh điều hướng, giờ trên thẻ. Tiếng
/// Việt xếp dấu cả trên lẫn dưới thân chữ (ế, ộ, ữ, ằ); ở 11px, dấu là một
/// vệt và "Hằng" với "Hắng" đọc như nhau ở khoảng cách một cánh tay ngoài
/// xưởng. 12 là sàn của mọi hướng dẫn trợ năng cho chữ đọc được, và là sàn
/// của app này từ đây.
void main() {
  const floor = 12.0;

  final scale = <String, TextStyle>{
    'displayLg': OmniType.displayLg,
    'title': OmniType.title,
    'section': OmniType.section,
    'overline': OmniType.overline,
    'bodyStrong': OmniType.bodyStrong,
    'body': OmniType.body,
    'bodySm': OmniType.bodySm,
    'search': OmniType.search,
    'searchHint': OmniType.searchHint,
    'caption': OmniType.caption,
    'micro': OmniType.micro,
    'input': OmniType.input,
    'listTitle': OmniType.listTitle,
    'chip': OmniType.chip,
    'money': OmniType.money,
    'moneyHero': OmniType.moneyHero,
  };

  test('ô tìm: chữ và gợi ý đều thẳng, cỡ 16 (thanh tìm chung 01/12)', () {
    expect(OmniType.search.fontStyle, FontStyle.normal);
    expect(OmniType.searchHint.fontStyle, FontStyle.normal);
    expect(OmniType.search.fontSize, 16);
    expect(OmniType.searchHint.fontSize, OmniType.search.fontSize);
    expect(OmniType.searchHint.fontWeight, OmniType.search.fontWeight);
  });

  for (final entry in scale.entries) {
    test('${entry.key} không dưới ${floor.toInt()}px', () {
      expect(
        entry.value.fontSize,
        greaterThanOrEqualTo(floor),
        reason:
            '${entry.key} = ${entry.value.fontSize}. Đây là sàn đọc được, '
            'không phải sở thích — muốn nhỏ hơn thì bỏ dòng chữ đó đi, đừng '
            'thu nó lại.',
      );
    });
  }

  test('labelSmall của theme cũng đứng trên sàn', () {
    // Đây là khe mà `micro` đi vào, và là style phần lớn màn hình gọi tới
    // qua `text.labelSmall` chứ không gọi `OmniType.micro` trực tiếp.
    final theme = OmniType.textTheme(
      OmniColors.foreground,
      OmniColors.mutedForeground,
    );

    expect(theme.labelSmall?.fontSize, greaterThanOrEqualTo(floor));
  });

  test('thang vẫn có thứ bậc: micro < caption < body', () {
    // Nâng sàn không được san phẳng thang. Nếu micro đuổi kịp caption thì
    // dòng phụ và dòng chính của một thẻ trông như nhau.
    expect(OmniType.micro.fontSize!, lessThan(OmniType.caption.fontSize!));
    expect(OmniType.caption.fontSize!, lessThan(OmniType.body.fontSize!));
  });

  // Tiếng Việt xếp dấu cả trên lẫn dưới thân chữ: dòng khít hơn 1,4 thì dấu
  // của dòng dưới chạm chân dòng trên (`SFonts.dc.html`).
  for (final entry in scale.entries) {
    test('${entry.key}: khoảng dòng ≥ 1,4', () {
      expect(entry.value.height, greaterThanOrEqualTo(1.4));
    });
  }

  // Trần 800 (spec phong cách iOS 25/11/2026 §3.3–3.5: tên màn 28/800, tiền
  // 30/800, tiêu đề sheet 20/700, tiền trong dòng 16/700). Trần 600 cũ có vì
  // xin độ đậm không đóng gói thì máy tô đậm giả — nên 700 và 800 PHẢI có
  // trong pubspec (bài dưới), và 900 thì không có nên vẫn cấm.
  test('không chữ nào trong lib/ đậm hơn 800', () {
    final heavy = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (RegExp(r'FontWeight\.(w900)').hasMatch(lines[i])) {
          heavy.add('${entity.path.replaceAll(r'\', '/')}:${i + 1}');
        }
      }
    }

    expect(heavy, isEmpty);
  });

  test('độ đậm 700 và 800 có tệp font thật (không tô đậm giả)', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('BeVietnamPro-Bold.ttf'));
    expect(pubspec, contains('weight: 700'));
    expect(pubspec, contains('BeVietnamPro-ExtraBold.ttf'));
    expect(pubspec, contains('weight: 800'));
  });

  test('font giao diện là Be Vietnam Pro', () {
    expect(OmniType.family, 'Be Vietnam Pro');
    expect(OmniType.body.fontFamily, 'Be Vietnam Pro');
    expect(OmniType.wordmark.fontFamily, 'Be Vietnam Pro');
  });
}
