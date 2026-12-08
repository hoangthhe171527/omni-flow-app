import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/app/apps/app_rail.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/domain/industry_vocabulary.dart';
import 'package:omni_app/modules/inventory/domain/kho_catalog.dart';
import 'package:omni_app/modules/inventory/domain/kho_moi_models.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/kho_unit_sheets.dart';
import 'package:omni_app/modules/plans/domain/ep_refurb.dart';
import 'package:omni_app/modules/plans/domain/workshop_reports.dart';
import 'package:omni_app/modules/plans/plans_module.dart';

/// Đa ngành Đợt 3b (`omni-flow-docs/api/da-nganh/04-QUY-TRINH.md` §5): app
/// đọc quy trình (`workflows`), mẫu xử lý (`templates`) và nhãn ngắn yêu cầu
/// (`work_requests[].short`) từ `GET /apps`. Gói `piano` và lúc chưa có bản
/// khai báo (danh mục piano đóng sẵn) phải ra ĐÚNG từng chữ app viết cứng
/// trước Đợt 3b.

// ── Bản `/apps` theo hợp đồng §2 ─────────────────────────────────────────

const _pianoMarks = [
  {'key': 'todo', 'label': 'Chờ làm'},
  {'key': 'ready', 'label': 'Chờ duyệt', 'choice': 'Đã xong'},
  {'key': 'error', 'label': 'Lỗi'},
  {'key': 'missing', 'label': 'Không thấy'},
];

const _pianoCatalogs = {
  'workflows': [
    {
      'key': 'ap_refurb',
      'flow': 'board',
      'name': 'Tân trang đàn piano cơ',
      'sections': ['Hàng chưa bán'],
    },
    {
      'key': 'ep_refurb',
      'flow': 'checklist',
      'name': 'Tân trang đàn điện',
      'sections': ['Đang làm', 'Đã duyệt'],
      'marks': _pianoMarks,
      'requests': ['dung', 'k2', 'kall'],
      'default_request': 'dung',
    },
    {
      'key': 'loose_tasks',
      'flow': 'loose',
      'name': 'Việc lẻ',
      'sections': ['Bảo hành', 'Xưởng', 'Nội bộ'],
    },
  ],
  'templates': [
    {
      'key': 'acoustic',
      'label': 'Piano cơ · 10 việc',
      'short': 'Đàn cơ',
      'workflow': 'ap_refurb',
      'alloc': 'points',
    },
    {
      'key': 'electric',
      'label': 'Piano điện · 3 khâu',
      'short': 'Đàn điện',
      'workflow': 'ep_refurb',
      'alloc': 'equal',
    },
    {
      'key': 'none',
      'label': 'Không tân trang',
      'short': 'Không tân trang',
      'workflow': null,
      'alloc': null,
    },
  ],
  'work_requests': [
    {'key': 'dung', 'label': 'Dựng đàn', 'kind': 'ep_refurb'},
    {
      'key': 'k2',
      'label': 'Đóng kiện 2 đầu',
      'short': 'Kiện 2 đầu',
      'kind': 'ep_refurb',
    },
    {
      'key': 'kall',
      'label': 'Đóng kiện toàn bộ',
      'short': 'Kiện toàn bộ',
      'kind': 'ep_refurb',
    },
  ],
};

/// Kiểu gói `chung` (§2.5), đổi nhãn tình trạng và yêu cầu mặc định để chắc
/// app đọc từ quy trình chứ không từ hằng số.
const _chungCatalogs = {
  'workflows': [
    {
      'key': 'xu_ly',
      'flow': 'checklist',
      'name': 'Xử lý hàng',
      'sections': ['Đang xử lý', 'Đã duyệt'],
      'marks': [
        {'key': 'todo', 'label': 'Chưa xử lý'},
        {'key': 'ready', 'label': 'Chờ kiểm', 'choice': 'Xử lý xong'},
        {'key': 'error', 'label': 'Hỏng'},
        {'key': 'missing', 'label': 'Thất lạc'},
      ],
      'requests': ['kiem_tra', 've_sinh', 'dong_goi'],
      'default_request': 've_sinh',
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
  'work_requests': [
    {'key': 'kiem_tra', 'label': 'Kiểm tra', 'kind': 'xu_ly'},
    {'key': 've_sinh', 'label': 'Vệ sinh', 'kind': 'xu_ly'},
    {'key': 'dong_goi', 'label': 'Đóng gói', 'short': 'Gói', 'kind': 'xu_ly'},
  ],
};

void _use(Object? catalogs, {String pack = 'piano'}) {
  Vocab.current = AppManifest.fromJson({
    'shell': true,
    'industry': {'pack': pack, 'vocabulary': const {}, 'catalogs': catalogs},
  }).vocabulary;
}

// ── Chữ cũ chép nguyên văn từ code trước Đợt 3b ──────────────────────────

const _oldRequestLabels = ['Dựng đàn', 'Đóng kiện 2 đầu', 'Đóng kiện toàn bộ'];
const _oldRequestShort = ['Dựng đàn', 'Kiện 2 đầu', 'Kiện toàn bộ'];
const _oldMarkLabels = ['Chờ làm', 'Chờ duyệt', 'Lỗi', 'Không thấy'];
const _oldMarkChoices = ['Chờ làm', 'Đã xong', 'Lỗi', 'Không thấy'];
const _oldFilterLabels = [
  'Tất cả',
  'Chờ admin kiểm tra',
  'Chờ làm',
  'Chờ duyệt',
  'Lỗi',
  'Không thấy',
  'Đã xong tháng này',
];
const _oldTpls = {
  'acoustic': 'Piano cơ · 10 việc',
  'electric': 'Piano điện · 3 khâu',
  'none': 'Không tân trang',
};

EpRow _row(Map<String, dynamic> ep) =>
    EpRow.fromJson({'id': 't1', 'title': 'Việc', 'ep': ep});

void _expectPianoChecklist() {
  expect(EpRequest.values, [EpRequest.dung, EpRequest.k2, EpRequest.kall]);
  expect([for (final r in EpRequest.values) r.label], _oldRequestLabels);
  expect([for (final r in EpRequest.values) r.short], _oldRequestShort);
  expect(EpRequest.fallback, EpRequest.dung);
  expect([for (final m in EpMark.values) m.label], _oldMarkLabels);
  expect([for (final m in EpMark.values) m.choice], _oldMarkChoices);
  expect([for (final f in EpFilter.values) f.label], _oldFilterLabels);
  expect(epScreenTitle, 'Đàn điện');
  expect(epCreateTitle, 'Tạo việc đàn điện');
  expect(epPianoChecklist, isTrue);

  // Mã lạ đọc thành `dung` như trước; mã piano giữ nguyên.
  expect(_row({'request': 'lạ'}).request, EpRequest.dung);
  final k2 = _row({
    'request': 'k2',
    'mark': {'st': 'ready'},
  });
  expect(k2.request, EpRequest.k2);
  expect(epColValue(k2, EpCol.request), 'Kiện 2 đầu');
  expect(epColValue(k2, EpCol.status), 'Chờ duyệt');
  expect(
    EpHistoryEntry.fromJson(const {
      'type': 'ep_request',
      'user_name': 'An',
      'to': 'kall',
    })?.text,
    'An đổi yêu cầu sang Đóng kiện toàn bộ',
  );
  expect(
    EpHistoryEntry.fromJson(const {
      'type': 'ep_mark',
      'user_name': 'An',
      'to': 'ready',
    })?.text,
    'An đánh dấu Đã xong',
  );

  // Kho → "Đưa vào tân trang".
  expect(khoRefurbRequests, const [
    ('dung', 'Dựng đàn'),
    ('k2', 'Đóng kiện 2 đầu'),
    ('kall', 'Đóng kiện toàn bộ'),
  ]);
}

void _expectPianoTemplates() {
  expect(khoRefurbTpls, _oldTpls);
  expect(khoRefurbTpls.keys, ['acoustic', 'electric', 'none']);
  expect(
    [
      for (final t in [null, 'acoustic', 'electric', 'none', 'lạ'])
        khoTplShort(t),
    ],
    ['10 việc', '10 việc', '3 khâu', 'không tân trang', '10 việc'],
  );
  expect(khoTplOrDefault(null), 'acoustic');
  expect(khoTplOrDefault('electric'), 'electric');
  bool electric(String? tpl, [String? kind]) =>
      KhoUnit.fromJson({'id': 'u1', 'refurb_tpl': ?tpl}).isElectric(kind);
  expect(electric('electric'), isTrue);
  expect(electric('acoustic'), isFalse);
  expect(electric('none'), isFalse);
  expect(electric(null, 'Piano cơ'), isFalse);
  expect(electric(null, 'Piano điện cũ'), isTrue);
}

/// Phản hồi Phân bổ gói piano (số y như `work_reports_demo.dart`).
Map<String, dynamic> _pianoAlloc({bool withTemplates = false}) => {
  'month': '2026-11',
  'opt': {'co': 'pts', 'cats': <String>[]},
  'pool': {
    'labor': {'acoustic': 40000000, 'electric': 25000000},
    'mat': {'acoustic': 7300000, 'electric': 4300000},
    'exp': {'acoustic': 5000000, 'electric': 3000000},
    'people': {'acoustic': 4, 'electric': 2},
  },
  'total': 84600000,
  'acoustic': {'n': 3, 'pool': 52300000, 'avg': 17433333, 'items': <Object>[]},
  'electric': {'n': 2, 'pool': 32300000, 'avg': 16150000, 'items': <Object>[]},
  'warnings': [
    {'code': 'unassigned', 'kind': 'electric', 'amount': 1000},
  ],
  if (withTemplates)
    'templates': [
      {
        'key': 'acoustic',
        'label': 'Piano cơ · 10 việc',
        'short': 'Đàn cơ',
        'alloc': 'points',
      },
      {
        'key': 'electric',
        'label': 'Piano điện · 3 khâu',
        'short': 'Đàn điện',
        'alloc': 'equal',
      },
    ],
};

void _expectPianoAlloc(AllocView v) {
  expect([for (final t in v.templates) t.key], ['acoustic', 'electric']);
  expect(
    [for (final t in v.templates) workshopShort(t)],
    ['Đàn cơ', 'Đàn điện'],
  );
  expect([for (final t in v.templates) workshopByPoints(t)], [true, false]);
  expect([for (final t in v.templates) workshopIsBoard(t)], [true, false]);
  expect(v.side('acoustic').pool, 52300000);
  expect(v.side('electric').n, 2);
  expect(v.poolOf('acoustic'), 52300000);
  expect(v.poolOf('electric'), 32300000);
  expect(v.doneUnits, 5);
  expect(v.people.of('acoustic'), 4);
  expect(
    [
      for (final t in v.templates)
        '${v.people.of(t.key)} người đội ${workshopShortLower(t)}',
    ].join(' · '),
    '4 người đội đàn cơ · 2 người đội đàn điện',
  );
  expect(
    allocWarningText(v.warnings.single, v.month, templates: v.templates),
    startsWith('Đội đàn điện có chi phí '),
  );
  expect(
    allocWarningText(v.warnings.single, v.month),
    startsWith('Đội đàn điện có chi phí '),
  );
}

Map<String, dynamic> _pianoProductivity() => {
  'months': [
    {
      'month': '2026-11',
      'acoustic': {'done': 3, 'avg_days': 11.5, 'avg_cost': 17000000},
      'electric': {'done': 2, 'avg_days': 4},
    },
  ],
  'current': {
    'month': '2026-12',
    'acoustic': {'done': 1},
    'electric': {'done': 4},
  },
  'waiting': 6,
};

// ── Khung menu ──────────────────────────────────────────────────────────

AppManifest _workManifest(Object? catalogs, {String? epLabel}) => AppManifest(
  shell: true,
  vocabulary: IndustryVocabulary.fromJson({
    'pack': 'x',
    'vocabulary': const {},
    'catalogs': catalogs,
  }),
  apps: [
    ManifestApp(
      key: 'work',
      name: 'Công việc',
      order: 1,
      enabled: true,
      items: [
        // Bản khai báo còn `ap_refurb` (API trước 3b hoặc lỗi): app vẫn chặn.
        const ManifestItem('ap_refurb'),
        ManifestItem('ep_refurb', label: epLabel),
        const ManifestItem('loose_tasks'),
      ],
    ),
  ],
);

List<String> _workItems(AppManifest manifest) {
  const module = PlansModule();
  final entries = module.navEntries();
  final layout = buildAppShellLayout(
    manifest: manifest,
    declared: entries,
    visible: entries,
    routes: {for (final r in module.routes()) r.name: r},
    allowed: (_) => true,
    supports: (_) => true,
  );
  return [
    for (final i in layout.byKey('work')?.items ?? const <ShellItem>[]) i.key,
  ];
}

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));
  tearDown(Vocab.reset);

  group('IndustryCatalogs: workflows + templates', () {
    test('vắng / chưa có bản khai báo → danh mục piano đóng sẵn', () {
      for (final c in [
        IndustryCatalogs.piano,
        IndustryCatalogs.fromJson(null),
        IndustryCatalogs.fromJson(const {}),
      ]) {
        expect(c, IndustryCatalogs.fromJson(_pianoCatalogs));
        expect(c.checklistRequests, ['dung', 'k2', 'kall']);
        expect(c.checklistDefaultRequest, 'dung');
        for (final f in IndustryFlow.all) {
          expect(c.hasFlow(f), isTrue);
        }
      }
    });

    test('gói piano: đủ ba quy trình, mẫu, nhãn ngắn', () {
      final c = IndustryCatalogs.fromJson(_pianoCatalogs);
      expect(
        [for (final w in c.workflows) w.key],
        ['ap_refurb', 'ep_refurb', 'loose_tasks'],
      );
      final ep = c.workflowOf(IndustryFlow.checklist)!;
      expect(ep.name, 'Tân trang đàn điện');
      expect(ep.sections, ['Đang làm', 'Đã duyệt']);
      expect(
        ep.marks['ready'],
        const IndustryWorkflowMark(label: 'Chờ duyệt', choice: 'Đã xong'),
      );
      expect(c.checklistRequests, ['dung', 'k2', 'kall']);
      expect(c.checklistDefaultRequest, 'dung');
      expect(c.template('none')?.workflow, isNull);
      expect(c.template('acoustic')?.alloc, 'points');
      expect(c.workRequestShort('k2'), 'Kiện 2 đầu');
      // Không có `short` → `label`.
      expect(c.workRequestShort('dung'), 'Dựng đàn');
      expect(c.workRequests[1].short, 'Kiện 2 đầu');
      expect(c, IndustryCatalogs.fromJson(_pianoCatalogs));
    });

    test(
      'hỏng → bản piano; phần tử hỏng bị bỏ; mỗi bộ máy giữ quy trình đầu',
      () {
        final piano = IndustryCatalogs.piano;
        expect(
          IndustryCatalogs.fromJson(const {'workflows': 'x'}).workflows,
          piano.workflows,
        );
        expect(
          IndustryCatalogs.fromJson(const {
            'workflows': [
              {'key': 'a', 'flow': 'lạ'},
              {'flow': 'board'},
              1,
            ],
          }).workflows,
          piano.workflows,
        );
        expect(
          IndustryCatalogs.fromJson(const {
            'templates': [
              {'label': 'không mã'},
            ],
          }).templates,
          piano.templates,
        );
        final c = IndustryCatalogs.fromJson(const {
          'workflows': [
            {
              'key': 'a',
              'flow': 'checklist',
              'requests': ['x', 'y', 'x', 3, ''],
              'default_request': 'lạ',
            },
            {'key': 'b', 'flow': 'checklist'},
          ],
        });
        expect([for (final w in c.workflows) w.key], ['a']);
        expect(c.checklistRequests, ['x', 'y']);
        // `default_request` ngoài danh sách → mục đầu.
        expect(c.checklistDefaultRequest, 'x');
        expect(c.hasFlow(IndustryFlow.board), isFalse);
      },
    );
  });

  group('Checklist (Đàn điện)', () {
    test('chưa có bản khai báo → đúng chữ cũ', _expectPianoChecklist);

    test('gói piano từ API → y hệt chữ cũ', () {
      _use(_pianoCatalogs);
      _expectPianoChecklist();
    });

    test('quy trình hỏng → danh mục piano đóng sẵn', () {
      _use(const {'workflows': 'hỏng', 'work_requests': 'hỏng'});
      _expectPianoChecklist();
    });

    test('gói kiểu chung: yêu cầu, tình trạng, tên theo quy trình', () {
      _use(_chungCatalogs, pack: 'chung');
      expect(
        [for (final r in EpRequest.values) r.name],
        ['kiem_tra', 've_sinh', 'dong_goi'],
      );
      expect(
        [for (final r in EpRequest.values) r.label],
        ['Kiểm tra', 'Vệ sinh', 'Đóng gói'],
      );
      expect(
        [for (final r in EpRequest.values) r.short],
        ['Kiểm tra', 'Vệ sinh', 'Gói'],
      );
      expect(EpRequest.fallback, const EpRequest('ve_sinh'));
      expect(
        [for (final m in EpMark.values) m.label],
        ['Chưa xử lý', 'Chờ kiểm', 'Hỏng', 'Thất lạc'],
      );
      expect(
        [for (final m in EpMark.values) m.choice],
        ['Chưa xử lý', 'Xử lý xong', 'Hỏng', 'Thất lạc'],
      );
      expect(EpFilter.ready.label, 'Chờ kiểm');
      expect(EpFilter.check.label, 'Chờ admin kiểm tra');
      expect(epScreenTitle, 'Xử lý hàng');
      expect(epCreateTitle, 'Tạo việc xử lý hàng');
      // Mã của gói giữ nguyên; mã piano → mặc định của gói.
      expect(_row({'request': 'dong_goi'}).request.name, 'dong_goi');
      expect(_row({'request': 'dung'}).request.name, 've_sinh');
      expect(epColValue(_row({'request': 'dong_goi'}), EpCol.request), 'Gói');
      expect(khoRefurbRequests, const [
        ('kiem_tra', 'Kiểm tra'),
        ('ve_sinh', 'Vệ sinh'),
        ('dong_goi', 'Đóng gói'),
      ]);
    });
  });

  group('Mẫu xử lý (Loại hàng)', () {
    test('chưa có bản khai báo → ba mẫu piano y nguyên', _expectPianoTemplates);

    test('gói piano từ API → y nguyên', () {
      _use(_pianoCatalogs);
      _expectPianoTemplates();
    });

    test('gói kiểu chung: mẫu của gói, mẫu lạ = chưa đặt, không đoán tên', () {
      _use(_chungCatalogs, pack: 'chung');
      expect(khoRefurbTpls, {'xu_ly': 'Xử lý hàng', 'none': 'Không xử lý'});
      expect(khoTplOrDefault(null), 'none');
      expect(khoTplOrDefault('acoustic'), 'none');
      expect(khoTplOrDefault('xu_ly'), 'xu_ly');
      expect(khoTplShort('xu_ly'), 'xử lý');
      bool electric(String? tpl, [String? kind]) =>
          KhoUnit.fromJson({'id': 'u1', 'refurb_tpl': ?tpl}).isElectric(kind);
      expect(electric('xu_ly'), isTrue);
      expect(electric('none'), isFalse);
      expect(electric('electric'), isFalse);
      expect(electric(null, 'Piano điện cũ'), isFalse);
    });
  });

  group('Báo cáo xưởng theo mẫu', () {
    test('piano, phản hồi không templates → hai nhóm, số y nguyên', () {
      _expectPianoAlloc(AllocView.fromJson(_pianoAlloc()));
    });

    test('piano, phản hồi có templates → y nguyên', () {
      _use(_pianoCatalogs);
      _expectPianoAlloc(AllocView.fromJson(_pianoAlloc(withTemplates: true)));
    });

    test('Năng suất piano: hai nhóm, ô theo mã', () {
      final r = ProductivityReport.fromJson(_pianoProductivity());
      expect(
        [for (final t in r.templates) workshopShort(t)],
        ['Đàn cơ', 'Đàn điện'],
      );
      expect(r.months.single.cell('acoustic').done, 3);
      expect(r.months.single.cell('acoustic').avgCost, 17000000);
      expect(r.months.single.cell('electric').done, 2);
      expect(r.current.cell('electric').done, 4);
      expect(r.current.cell('lạ').done, 0);
    });

    test('gói kiểu chung: một nhóm xu_ly, đọc ở cấp gốc', () {
      _use(_chungCatalogs, pack: 'chung');
      final v = AllocView.fromJson({
        'month': '2026-11',
        'pool': {
          'labor': {'xu_ly': 9000000},
          'mat': {'xu_ly': 500000},
          'exp': {'xu_ly': 500000},
          'people': {'xu_ly': 3},
        },
        'total': 10000000,
        'xu_ly': {'n': 2, 'pool': 10000000, 'avg': 5000000, 'items': []},
        'warnings': [
          {'code': 'unassigned', 'kind': 'xu_ly', 'amount': 1},
        ],
        'templates': [
          {
            'key': 'xu_ly',
            'label': 'Xử lý hàng',
            'short': 'Xử lý',
            'alloc': 'equal',
          },
        ],
      });
      expect([for (final t in v.templates) t.key], ['xu_ly']);
      expect(v.side('xu_ly').n, 2);
      expect(v.poolOf('xu_ly'), 10000000);
      expect(v.people.of('xu_ly'), 3);
      expect(v.doneUnits, 2);
      expect(workshopByPoints(v.templates.single), isFalse);
      expect(workshopIsBoard(v.templates.single), isFalse);
      expect(
        allocWarningText(v.warnings.single, v.month, templates: v.templates),
        startsWith('Đội xử lý có chi phí '),
      );

      // Phản hồi chưa gửi templates → mẫu có quy trình của gói.
      final p = ProductivityReport.fromJson({
        'months': [
          {
            'month': '2026-11',
            'xu_ly': {'done': 5, 'avg_days': 2},
          },
        ],
        'current': {
          'month': '2026-12',
          'xu_ly': {'done': 1},
        },
      });
      expect([for (final t in p.templates) workshopShort(t)], ['Xử lý']);
      expect(p.months.single.cell('xu_ly').done, 5);
      expect(p.current.cell('xu_ly').done, 1);
    });
  });

  group('Menu Công việc theo bộ máy', () {
    test('chưa có danh mục và piano: đủ ba mục', () {
      expect(_workItems(_workManifest(null)), [
        'ap_refurb',
        'ep_refurb',
        'loose_tasks',
      ]);
      expect(_workItems(_workManifest(_pianoCatalogs)), [
        'ap_refurb',
        'ep_refurb',
        'loose_tasks',
      ]);
    });

    test('gói không có bảng việc: bỏ mục Đàn cơ, nhãn checklist theo gói', () {
      final manifest = _workManifest(_chungCatalogs, epLabel: 'Xử lý hàng');
      expect(_workItems(manifest), ['ep_refurb', 'loose_tasks']);
      const module = PlansModule();
      final layout = buildAppShellLayout(
        manifest: manifest,
        declared: module.navEntries(),
        visible: module.navEntries(),
        routes: {for (final r in module.routes()) r.name: r},
        allowed: (_) => true,
        supports: (_) => true,
      );
      final rail = railEntriesOf(layout.byKey('work')!);
      expect(rail.first.items.map((i) => i.key), ['ep_refurb', 'loose_tasks']);
      expect(rail.first.items.first.entry.label, 'Xử lý hàng');
    });
  });
}
