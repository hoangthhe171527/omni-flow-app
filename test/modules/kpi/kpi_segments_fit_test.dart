import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/demo/demo_seed.dart';
import 'package:omni_app/design/components/omni_segmented.dart';
import 'package:omni_app/modules/kpi/routes.dart';
import 'package:omni_app/modules/team/team.dart';

import 'kpi_harness.dart';

/// Ô phân đoạn chia đều: nhãn dài bị "…" ở khổ 390 (chụp kiểm 10/12/2026 bắt
/// hai lần: "% trên số làm ra", "Hệ số × ngày công"). Đo bằng phông Be Vietnam
/// Pro THẬT — phông thử Ahem rộng 1em mỗi chữ, đo sai.
Future<void> _loadFonts() async {
  final loader = FontLoader('Be Vietnam Pro');
  for (final f in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/BeVietnamPro-$f.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

final _team = teamMembersProvider.overrideWith(
  (_) async => [
    for (final p in demoPeople)
      TeamMember(membershipId: p.membershipId, userId: p.id, name: p.name),
  ],
);

void main() {
  setUpAll(() async {
    await kpiInit();
    await _loadFonts();
  });

  for (final (name, path, open) in [
    (
      'Đội đàn điện › Chia trong nhóm',
      () => '/kpi/workshop/kpi-dan-dien-$thisMonth',
      'wp-split-row',
    ),
    ('Giao chỉ tiêu', () => KpiRoutes.salesAssignPath, null),
  ]) {
    testWidgets('$name: không ô phân đoạn nào bị cắt chữ ở 390', (t) async {
      phone(t);
      await t.pumpWidget(kpiApp(initial: path(), overrides: [_team]));
      await settle(t);
      if (open != null) {
        await t.tap(find.byKey(ValueKey(open)));
        await settle(t);
      }
      final segs = find.byType(OmniSegmented);
      expect(segs, findsWidgets);
      for (final p in t.renderObjectList<RenderParagraph>(
        find.descendant(of: segs, matching: find.byType(RichText)),
      )) {
        expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
      }
    });
  }
}
