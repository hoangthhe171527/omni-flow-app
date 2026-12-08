import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/domain/industry_vocabulary.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/domain/nk_process.dart';
import 'package:omni_app/modules/import/import_module.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/inventory_module.dart';
import 'package:omni_app/modules/plans/domain/work_services.dart';
import 'package:omni_app/security/permissions/access_policy.dart';

/// Gói ngành Đợt 2b (`omni-flow-docs/api/da-nganh/02-DANH-MUC.md`): chặng lô,
/// loại phiếu dịch vụ, nhãn mục menu lấy từ `GET /apps`. Gói `piano` và API
/// cũ (thiếu trường) phải ra ĐÚNG từng chữ app viết cứng trước Đợt 2.

// Chữ cũ chép nguyên văn từ code trước Đợt 2b.
const _oldNkShort = [
  'Đặt hàng',
  'Xuất cảng',
  'Trên tàu',
  'Về cảng',
  'Thông quan',
  'Về kho',
];
const _oldNkLabel = [
  'Đã đặt hàng',
  'Đã xuất cảng Nhật',
  'Đang trên tàu',
  'Đã về cảng',
  'Đang thông quan',
  'Đã về kho',
];
const _oldKhoLabel = [
  'Đã đặt hàng',
  'Đã xuất cảng',
  'Đang trên tàu',
  'Đã về cảng',
  'Đang thông quan',
  'Đã về kho',
];
const _oldServiceKinds = [
  'Chỉnh âm',
  'Sửa chữa',
  'Vệ sinh, bảo dưỡng',
  'Lắp đặt, di dời',
  'Khác',
];

/// `industry.catalogs` của gói `piano` (API PR #285).
const _pianoCatalogs = {
  'import_stages': [
    {'key': 'ordered', 'label': 'Đã đặt hàng', 'short': 'Đặt hàng'},
    {
      'key': 'departed',
      'label': 'Đã xuất cảng',
      'short': 'Xuất cảng',
      'long': 'Đã xuất cảng Nhật',
    },
    {'key': 'on_board', 'label': 'Đang trên tàu', 'short': 'Trên tàu'},
    {'key': 'at_port', 'label': 'Đã về cảng', 'short': 'Về cảng'},
    {'key': 'clearing', 'label': 'Đang thông quan', 'short': 'Thông quan'},
    {'key': 'received', 'label': 'Đã về kho', 'short': 'Về kho'},
  ],
  'service_kinds': [
    {'key': 'tuning', 'label': 'Chỉnh âm'},
    {'key': 'repair', 'label': 'Sửa chữa'},
    {'key': 'maintenance', 'label': 'Vệ sinh, bảo dưỡng'},
    {'key': 'install', 'label': 'Lắp đặt, di dời'},
    {'key': 'other', 'label': 'Khác'},
  ],
};

/// Gói `chung`: departed/on_board trung tính, `tuning` = "Hiệu chỉnh", không
/// có `long`.
const _chungCatalogs = {
  'import_stages': [
    {'key': 'ordered', 'label': 'Đã đặt hàng', 'short': 'Đặt hàng'},
    {'key': 'departed', 'label': 'Đã xuất hàng', 'short': 'Xuất hàng'},
    {'key': 'on_board', 'label': 'Đang vận chuyển', 'short': 'Vận chuyển'},
    {'key': 'at_port', 'label': 'Đã về cảng', 'short': 'Về cảng'},
    {'key': 'clearing', 'label': 'Đang thông quan', 'short': 'Thông quan'},
    {'key': 'received', 'label': 'Đã về kho', 'short': 'Về kho'},
  ],
  'service_kinds': [
    {'key': 'tuning', 'label': 'Hiệu chỉnh'},
    {'key': 'repair', 'label': 'Sửa chữa'},
    {'key': 'maintenance', 'label': 'Vệ sinh, bảo dưỡng'},
    {'key': 'install', 'label': 'Lắp đặt, di dời'},
    {'key': 'other', 'label': 'Khác'},
  ],
};

void _use(Object? catalogs, {String pack = 'piano'}) {
  Vocab.current = AppManifest.fromJson({
    'shell': true,
    'industry': {'pack': pack, 'vocabulary': const {}, 'catalogs': catalogs},
  }).vocabulary;
}

void _expectOldLabels() {
  expect([for (final s in NkStage.values) s.short], _oldNkShort);
  expect([for (final s in NkStage.values) s.label], _oldNkLabel);
  expect([for (final s in KhoLotStage.values) s.short], _oldNkShort);
  expect([for (final s in KhoLotStage.values) s.label], _oldKhoLabel);
  expect([for (final s in NkStage.values) nkStepStageLabels[s]], _oldKhoLabel);
  expect([for (final k in ServiceKind.values) k.label], _oldServiceKinds);
}

void main() {
  tearDown(Vocab.reset);

  group('chặng lô + loại phiếu dịch vụ', () {
    test(
      'chưa có bản khai báo / không có catalogs → danh mục piano đóng sẵn',
      () {
        expect(Vocab.catalogs, IndustryCatalogs.piano);
        _expectOldLabels();
        Vocab.current = AppManifest.fromJson({
          'shell': true,
          'industry': {'pack': 'piano', 'vocabulary': const {}},
        }).vocabulary;
        expect(Vocab.catalogs, IndustryCatalogs.piano);
        _expectOldLabels();
      },
    );

    test('gói piano của API → đúng chữ cũ (NkStage dùng long ?? label)', () {
      _use(_pianoCatalogs);
      expect(Vocab.catalogs.hasImportStages, isTrue);
      expect(Vocab.catalogs.hasServiceKinds, isTrue);
      _expectOldLabels();
    });

    test('gói chung → chữ trung tính, mã giữ nguyên', () {
      _use(_chungCatalogs, pack: 'chung');
      expect(NkStage.departed.short, 'Xuất hàng');
      expect(NkStage.departed.label, 'Đã xuất hàng');
      expect(NkStage.onBoard.short, 'Vận chuyển');
      expect(NkStage.onBoard.label, 'Đang vận chuyển');
      expect(KhoLotStage.departed.label, 'Đã xuất hàng');
      expect(KhoLotStage.onBoard.short, 'Vận chuyển');
      expect(nkStepStageLabels[NkStage.departed], 'Đã xuất hàng');
      expect(ServiceKind.tuning.label, 'Hiệu chỉnh');
      expect(ServiceKind.repair.label, 'Sửa chữa');
      // Bốn chặng còn lại như piano; mã không đổi.
      expect(NkStage.clearing.label, 'Đang thông quan');
      expect(NkStage.departed.key, 'departed');
      expect(NkStage.of('on_board'), NkStage.onBoard);
      expect(KhoLotStage.parse('departed'), KhoLotStage.departed);
      expect(ServiceKind.of('tuning'), ServiceKind.tuning);
    });

    test('thiếu mã / nhãn rỗng → chữ cũ của đúng mã đó', () {
      _use({
        'import_stages': [
          {'key': 'departed', 'label': 'Đã gửi', 'short': '  '},
          {'key': 'on_board', 'label': '', 'short': 'Đi đường'},
        ],
        'service_kinds': [
          {'key': 'tuning', 'label': ''},
          {'key': 'repair', 'label': 'Sửa'},
        ],
      });
      expect(NkStage.departed.label, 'Đã gửi', reason: 'không long → label');
      expect(NkStage.departed.short, 'Xuất cảng');
      expect(NkStage.onBoard.label, 'Đang trên tàu');
      expect(NkStage.onBoard.short, 'Đi đường');
      expect(NkStage.ordered.label, 'Đã đặt hàng');
      expect(ServiceKind.tuning.label, 'Chỉnh âm');
      expect(ServiceKind.repair.label, 'Sửa');
      expect(ServiceKind.other.label, 'Khác');
    });

    test('catalogs hỏng → chữ cũ, không ném lỗi', () {
      for (final bad in <Object?>[
        null,
        'x',
        42,
        const [],
        const {'import_stages': 'x', 'service_kinds': 3},
        const {
          'import_stages': [
            null,
            1,
            'ordered',
            {'label': 'Không mã'},
            {'key': 7, 'label': 'Mã số'},
            {'key': '', 'label': 'Mã rỗng'},
            {'key': 'ordered', 'label': 5, 'short': false},
          ],
          'service_kinds': [
            {'key': 'tuning'},
            {'key': 'repair', 'label': null},
          ],
        },
      ]) {
        _use(bad);
        expect(Vocab.catalogs, IndustryCatalogs.piano, reason: '$bad');
        _expectOldLabels();
      }
    });

    test('mã lạ được bỏ qua; khối industry khác catalogs → từ vựng khác', () {
      final a = IndustryVocabulary.fromJson({
        'pack': 'piano',
        'catalogs': {
          'import_stages': [
            {'key': 'teleport', 'label': 'Dịch chuyển'},
          ],
          'future_catalog': [1, 2],
        },
      });
      expect(a.catalogs.stageLabel('teleport'), 'Dịch chuyển');
      expect(a.catalogs.stageLabel('ordered'), isNull);
      expect(
        a == IndustryVocabulary.fromJson(const {'pack': 'piano'}),
        isFalse,
        reason: 'catalogs khác → Vocab.current đổi, màn dựng lại',
      );
      expect(
        IndustryVocabulary.fromJson({
          'pack': 'piano',
          'catalogs': _pianoCatalogs,
        }),
        IndustryVocabulary.fromJson({
          'pack': 'piano',
          'catalogs': _pianoCatalogs,
        }),
      );
    });
  });

  group('nhãn mục menu', () {
    test('đọc label của mục; vắng / rỗng / sai kiểu → null', () {
      final m = AppManifest.fromJson({
        'shell': true,
        'apps': [
          {
            'key': 'work',
            'name': 'Công việc',
            'items': [
              {'key': 'ap_refurb', 'label': 'Quy trình đầy đủ'},
              {'key': 'ep_refurb'},
              {'key': 'work_allocation', 'label': '  '},
              {'key': 'kho_lots', 'label': 3},
            ],
          },
        ],
      });
      final items = m.apps.single.items;
      expect(
        [for (final i in items) i.label],
        ['Quy trình đầy đủ', null, null, null],
      );
    });

    AppShellLayout layoutOf(List<ManifestItem> items) {
      final modules = [const InventoryModule(), const ImportModule()];
      final entries = [for (final m in modules) ...m.navEntries()];
      final policy = AccessPolicy({
        'kho.read',
        'kho.cost',
        'inventory.read',
        'nk.read',
      });
      return buildAppShellLayout(
        manifest: AppManifest(
          shell: true,
          apps: [
            ManifestApp(
              key: 'stock',
              name: 'Kho',
              order: 1,
              enabled: true,
              items: items,
            ),
          ],
        ),
        declared: entries,
        visible: [
          for (final e in entries)
            if (e.access.isSatisfiedBy(policy)) e,
        ],
        routes: {
          for (final m in modules)
            for (final r in m.routes()) r.name: r,
        },
        allowed: (r) => r.access.isSatisfiedBy(policy),
        supports: (_) => true,
      );
    }

    test('chỉ mục có label mới đổi nhãn; mục khác như cũ', () {
      final before = layoutOf(const [
        ManifestItem('kho_stock'),
        ManifestItem('kho_lots'),
      ]).byKey('stock')!;
      final after = layoutOf(const [
        ManifestItem('kho_stock'),
        ManifestItem('kho_lots', label: 'Lô hàng về'),
      ]).byKey('stock')!;
      Map<String, String> labels(List<ShellItem> items) => {
        for (final i in items) i.key: i.entry.label,
      };
      final old = labels(before.items);
      expect(old.keys.toList(), ['kho_stock', 'kho_lots']);
      expect(old['kho_lots'], isNot('Lô hàng về'));
      expect(labels(after.items), {
        'kho_stock': old['kho_stock'],
        'kho_lots': 'Lô hàng về',
      });
      // Các trường khác của mục giữ nguyên.
      final a = after.items.last.entry;
      final b = before.items.last.entry;
      expect(a.routeName, b.routeName);
      expect(a.icon, b.icon);
      expect(a.access.permissions, b.access.permissions);
      expect(a.access.requireAll, b.access.requireAll);
      expect(a.area, b.area);
    });
  });
}
