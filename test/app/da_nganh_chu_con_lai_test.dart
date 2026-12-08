import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/domain/industry_vocabulary.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/modules/inventory/domain/kho_moi_models.dart';
import 'package:omni_app/modules/plans/domain/ep_refurb.dart';

/// Dọn cuối Gói ngành (`omni-flow-docs/api/da-nganh`): chữ "đàn" còn sót đi
/// qua [Vocab]. Gói `piano` giữ y chữ cũ; gói `chung` ra chữ trung tính.
const _chungCatalogs = {
  'workflows': [
    {
      'key': 'xu_ly',
      'flow': 'checklist',
      'name': 'Xử lý hàng',
      'sections': ['Đang xử lý', 'Đã duyệt'],
    },
    {
      'key': 'loose_tasks',
      'flow': 'loose',
      'name': 'Việc lẻ',
      'sections': ['Bảo hành', 'Nội bộ'],
    },
  ],
  'templates': [
    {
      'key': 'xu_ly',
      'label': 'Xử lý hàng',
      'short': 'Xử lý',
      'workflow': 'xu_ly',
      'alloc': 'equal',
    },
    {'key': 'none', 'label': 'Không xử lý', 'workflow': null, 'alloc': null},
  ],
};

void _useChung() => Vocab.current = IndustryVocabulary.fromJson({
  'pack': 'chung',
  'vocabulary': {
    'unit': 'chiếc',
    'unit_cap': 'Chiếc',
    'refurb': 'xử lý',
    'refurb_cap': 'Xử lý',
  },
  'catalogs': _chungCatalogs,
});

/// Mục quy trình dựng từ `appItemSpecs` (không phải mục module khai báo).
ModuleNavEntry _entry(String route) => ModuleNavEntry(
  moduleId: 'plans',
  label: appItemSpecs.values.firstWhere((s) => s.routeName == route).label!,
  icon: const IconData(0xe000),
  selectedIcon: const IconData(0xe000),
  routeName: route,
  area: NavArea.work,
);

void main() {
  tearDown(Vocab.reset);

  group('gói piano: chữ cũ nguyên văn', () {
    test('từ ghép', () {
      expect(Vocab.unitNoun, 'cây đàn');
      expect(Vocab.unitNounCap, 'Cây đàn');
      expect(Vocab.goods, 'đàn');
      expect(Vocab.goodsCap, 'Đàn');
      expect(Vocab.checklistName, 'Đàn điện');
      expect(Vocab.checklistNoun, 'đàn điện');
      expect(Vocab.checklistWork, 'tân trang đàn điện');
      expect(Vocab.notChecklist, 'không phải đàn điện');
      expect(Vocab.boardName, 'Đàn cơ');
    });

    test('Đàn điện, Kho, thanh tab', () {
      expect(EpCol.unit.label, 'Cây đàn');
      expect(
        const EpCreateResult(created: 0, notElectric: 2).extra,
        '2 cây đàn cơ bị bỏ qua.',
      );
      expect(
        const KhoRefurbResult(notElectric: true).reason,
        'Cây này không phải đàn điện.',
      );
      expect(
        const KhoRefurbResult(notInStock: true).reason,
        'Cây đã giao, không đưa vào tân trang đàn điện được.',
      );
      expect(tabLabelOf(_entry('plans.electric')), 'Đàn điện');
      expect(tabLabelOf(_entry('plans.acoustic')), 'Đàn cơ');
      expect(appItemSpecs['ap_refurb']!.label, 'Đàn cơ');
      expect(appItemSpecs['ep_refurb']!.label, 'Đàn điện');
    });

    test('pack chung nhưng API chưa gửi quy trình: vẫn chữ checklist cũ', () {
      Vocab.current = IndustryVocabulary.fromJson({'pack': 'chung'});
      expect(Vocab.checklistNoun, 'đàn điện');
      expect(Vocab.checklistWork, 'tân trang đàn điện');
    });
  });

  group('gói chung: chữ trung tính', () {
    setUp(_useChung);

    test('từ ghép', () {
      expect(Vocab.unitNoun, 'chiếc');
      expect(Vocab.unitNounCap, 'Chiếc');
      expect(Vocab.goods, 'hàng');
      expect(Vocab.goodsCap, 'Hàng');
      expect(Vocab.checklistName, 'Xử lý hàng');
      expect(Vocab.checklistNoun, 'xử lý hàng');
      expect(Vocab.checklistWork, 'xử lý hàng');
      expect(Vocab.notChecklist, 'không thuộc quy trình xử lý hàng');
      expect(Vocab.boardName, 'Bảng việc');
    });

    test('Đàn điện, Kho, thanh tab', () {
      expect(EpCol.unit.label, 'Chiếc');
      expect(
        const EpCreateResult(created: 0, notElectric: 2).extra,
        '2 chiếc không thuộc quy trình xử lý hàng bị bỏ qua.',
      );
      expect(
        const KhoRefurbResult(notElectric: true).reason,
        'Chiếc này không thuộc quy trình xử lý hàng.',
      );
      expect(
        const KhoRefurbResult(notInStock: true).reason,
        'Chiếc đã giao, không đưa vào xử lý hàng được.',
      );
      expect(tabLabelOf(_entry('plans.electric')), 'Xử lý');
      expect(appItemSpecs['ep_refurb']!.label, 'Xử lý hàng');
      expect(appItemSpecs['ap_refurb']!.label, 'Bảng việc');
      for (final s in [
        EpCol.unit.label,
        Vocab.unitNoun,
        Vocab.goods,
        Vocab.checklistWork,
        Vocab.notChecklist,
      ]) {
        expect(s.toLowerCase(), isNot(contains('đàn')));
      }
    });
  });
}
