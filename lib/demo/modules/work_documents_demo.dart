import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;

import '../../core/sheet/sheet_file.dart';
import '../demo_backend.dart';
import '../demo_seed.dart';

/// Dữ liệu mẫu Tài liệu + Tệp (VIEC-7): năm tab `CRM_DOCUMENT_CATEGORY` (một
/// tab hệ thống đã ẩn), tài liệu đủ loại xem trực tiếp (PDF, ảnh, Excel, chữ,
/// Word không xem được) có nhóm "Đã ký", ghi chú, nhật ký `business_document`;
/// Tệp có thư mục lồng (Hợp đồng › 2026), thùng rác, dung lượng 2,4 GB / 10 GB.
/// Ghi chỉ sống trong RAM. Xoá thư mục còn nội dung → 409 như API.
///
/// Mở trên web demo: `?shell=1` → Công việc › Tài liệu (`/work/documents`,
/// `?tab=tep` mở thẳng Tệp). Đăng ký TRƯỚC Công việc / CRM để
/// `/customers/catalogs` không bị `/customers/{id}` bắt; `/system-options` và
/// `/audit/logs` của nhóm này do `work_demo` / `import_demo` chuyển sang đây.
void registerWorkDocumentsDemo(DemoRoutes r) =>
    (workDocumentsDemo = WorkDocumentsDemo()).register(r);

/// Bản của máy chủ demo dựng gần nhất (mỗi lần dựng một bản mới, dữ liệu như
/// lúc đầu) — để `work_demo` (`/system-options`) và `import_demo`
/// (`/audit/logs`) chuyển yêu cầu của Tài liệu sang.
WorkDocumentsDemo workDocumentsDemo = WorkDocumentsDemo();

DemoResponse _field(String field, String message) => DemoResponse(422, {
  'success': false,
  'message': message,
  'errors': {
    field: [message],
  },
});

String? _s(Object? v) {
  final t = v?.toString().trim() ?? '';
  return t.isEmpty || t == 'null' ? null : t;
}

const _a = demoMeId;
const _b = '01900000-0000-7000-8000-00000000a002';

class WorkDocumentsDemo {
  final _tabs = <Map<String, dynamic>>[
    _tab('dc-1', 'contract', 'Hợp đồng', 1, system: true),
    _tab('dc-2', 'quote', 'Báo giá', 2, system: true),
    _tab('dc-3', 'huong_dan', 'Hướng dẫn', 3),
    _tab('dc-4', 'bao_hanh', 'Bảo hành', 4),
    _tab('dc-5', 'ho_so_cu', 'Hồ sơ cũ', 5, system: true, active: false),
  ];

  late final _docs = <Map<String, dynamic>>[
    _doc(
      'bd-1',
      'contract',
      'Hợp đồng DH-2026-0156 Lê Thu Hà.pdf',
      296960,
      days: 2,
      note: 'Bản đã ký 2 bên, bản gốc lưu tủ hồ sơ số 3.',
    ),
    _doc(
      'bd-2',
      'contract',
      'Hợp đồng nguyên tắc Tanaka Gakki 2026.pdf',
      1258291,
      days: 6,
      by: _b,
    ),
    _doc(
      'bd-3',
      'contract',
      'Phụ lục giao lắp Trường Hoa Sen.jpg',
      860160,
      days: 10,
    ),
    _doc(
      'bd-4',
      'contract',
      'Hợp đồng DH-2026-0139 Phạm Minh Đức.pdf',
      312000,
      days: 12,
      folder: 'Đã ký',
    ),
    _doc(
      'bd-5',
      'contract',
      'Hợp đồng DH-2026-0121 Trường Hoa Sen.docx',
      84000,
      days: 20,
      folder: 'Đã ký',
      by: _b,
    ),
    _doc('bd-6', 'quote', 'Bảng giá đàn cơ tháng 12-2026.xlsx', 48000, days: 1),
    _doc('bd-7', 'quote', 'Báo giá KAWAI K-300 nhà khách.pdf', 156000, days: 4),
    _doc(
      'bd-8',
      'huong_dan',
      'Hướng dẫn bảo quản đàn sau giao.txt',
      2400,
      days: 30,
    ),
    _doc(
      'bd-9',
      'bao_hanh',
      'Phiếu bảo hành YAMAHA U1H 3301174.pdf',
      210000,
      days: 3,
    ),
  ];

  late final _audit = <Map<String, dynamic>>[
    for (final d in _docs)
      _log(
        'created',
        d,
        actor: d['uploaded_by'] as String,
        at: d['created_at'],
      ),
    {
      'id': 'au-bd-rm',
      'action': 'deleted',
      'actor_id': _b,
      'target_type': 'business_document',
      'target_id': 'bd-old',
      'payload': {'target_label': 'Báo giá cũ Tanaka Gakki.xlsx'},
      'created_at': demoAgo(days: 6, hours: 3),
    },
  ];

  final _folders = <Map<String, dynamic>>[
    {'id': 'df-1', 'name': 'Hợp đồng', 'parent_id': null},
    {'id': 'df-2', 'name': '2026', 'parent_id': 'df-1'},
    {'id': 'df-3', 'name': 'Nhà cung cấp Nhật', 'parent_id': 'df-1'},
    {'id': 'df-4', 'name': 'Ảnh kiện hàng', 'parent_id': null},
    {'id': 'df-5', 'name': 'Bản nháp', 'parent_id': 'df-1'},
  ];

  late final _files = <Map<String, dynamic>>[
    _file(
      'fl-1',
      'df-1',
      'Hợp đồng nguyên tắc Tanaka Gakki 2026.pdf',
      1258291,
      days: 6,
    ),
    _file('fl-2', 'df-1', 'Ảnh kiện NK43827.jpg', 3565158, days: 10),
    _file('fl-3', 'df-2', 'Hợp đồng DH-2026-0156.pdf', 296960, days: 2),
    _file('fl-4', 'df-3', 'Invoice Tanaka 11-2026.pdf', 402000, days: 15),
    _file('fl-5', 'df-4', 'Kiện NK43790 mặt trước.jpg', 2202009, days: 8),
    _file('fl-6', null, 'Sổ tay quy trình xưởng.pdf', 5400000, days: 40),
    _file(
      'fl-7',
      null,
      'Báo giá cũ Tanaka Gakki.xlsx',
      49152,
      days: 9,
      trashed: true,
    ),
    _file(
      'fl-8',
      'df-9',
      'Ảnh kiện NK43790 (mờ).jpg',
      2202009,
      days: 12,
      trashed: true,
    ),
  ];

  int _usedBytes = (2.4 * 1024 * 1024 * 1024).round();

  static Map<String, dynamic> _tab(
    String id,
    String code,
    String label,
    int order, {
    bool system = false,
    bool active = true,
  }) => {
    'id': id,
    'tenant_id': demoTenantId,
    'group_key': 'CRM_DOCUMENT_CATEGORY',
    'code': code,
    'label': label,
    'color': null,
    'icon': null,
    'sort_order': order,
    'is_default': false,
    'is_system': system,
    'is_active': active,
    'metadata': const <String, dynamic>{},
  };

  static String _mime(String name) {
    final ext = name.split('.').last.toLowerCase();
    return switch (ext) {
      'pdf' => 'application/pdf',
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'txt' => 'text/plain',
      'docx' =>
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      _ => 'application/octet-stream',
    };
  }

  static Map<String, dynamic> _doc(
    String id,
    String category,
    String name,
    int size, {
    int days = 0,
    String? folder,
    String? note,
    String by = _a,
  }) {
    final at = demoAgo(days: days, hours: 2);
    return {
      'id': id,
      'category': category,
      'folder': folder,
      'doc_type': null,
      'review_status': null,
      'title': name,
      'note': note,
      'file_name': name,
      'mime_type': _mime(name),
      'size': size,
      'uploaded_by': by,
      'created_at': at,
      'updated_at': at,
    };
  }

  static Map<String, dynamic> _file(
    String id,
    String? folder,
    String name,
    int size, {
    int days = 0,
    bool trashed = false,
  }) => {
    'id': id,
    'name': name,
    'folder_id': folder,
    'url': 'https://example.com/drive/$id',
    'type': _mime(name).startsWith('image/') ? 'image' : 'file',
    'mime': _mime(name),
    'size': size,
    'user_id': _a,
    'created_at': demoAgo(days: days, hours: 1),
    'trashed': trashed,
  };

  Map<String, dynamic> _log(
    String action,
    Map<String, dynamic> d, {
    required String actor,
    Object? at,
    Map<String, dynamic> fields = const {},
  }) => {
    'id': 'au-${demoNewId()}',
    'action': action,
    'actor_id': actor,
    'target_type': 'business_document',
    'target_id': d['id'],
    'payload': {
      'target_label': d['file_name'],
      'fields': action == 'created'
          ? {
              'category': {'from': null, 'to': d['category']},
              'folder': {'from': null, 'to': d['folder']},
              'file_name': {'from': null, 'to': d['file_name']},
            }
          : fields,
    },
    'created_at': at ?? DateTime.now().toUtc().toIso8601String(),
  };

  Map<String, dynamic> _public(Map<String, dynamic> f) =>
      Map.of(f)..remove('trashed');

  // ---------------------------------------------------------- System Option

  bool ownsOption(String? id) => _tabs.any((t) => t['id'] == id);

  DemoResponse listOptions(DemoRequest req) {
    final activeOnly = req.q('active_only') == 'true';
    return ok([
      for (final t in _tabs)
        if (!activeOnly || t['is_active'] == true) t,
    ]);
  }

  DemoResponse createOption(DemoRequest req) {
    final b = req.json;
    final code = _s(b['code']);
    if (code == null || !RegExp(r'^[a-z0-9_]+$').hasMatch(code)) {
      return _field('code', 'Mã chỉ gồm chữ thường, số, gạch dưới.');
    }
    if (_tabs.any((t) => t['code'] == code)) {
      return _field('code', 'Mã này đã có trong danh mục.');
    }
    final label = _s(b['label']);
    if (label == null) return _field('label', 'Tên hiển thị không được trống.');
    final row = _tab(
      demoNewId(),
      code,
      label,
      int.tryParse('${b['sort_order']}') ?? _tabs.length + 1,
    );
    _tabs.add(row);
    return created(row);
  }

  DemoResponse updateOption(DemoRequest req) {
    final row = _tabs.where((t) => t['id'] == req.params['id']).firstOrNull;
    if (row == null) return notFound();
    final b = req.json;
    if (b.containsKey('label')) {
      final label = _s(b['label']);
      if (label == null) {
        return _field('label', 'Tên hiển thị không được trống.');
      }
      row['label'] = label;
    }
    if (b['sort_order'] != null) {
      row['sort_order'] = int.tryParse('${b['sort_order']}') ?? 0;
    }
    if (b.containsKey('is_active')) row['is_active'] = b['is_active'] == true;
    return ok(row);
  }

  DemoResponse deleteOption(DemoRequest req) {
    final row = _tabs.where((t) => t['id'] == req.params['id']).firstOrNull;
    if (row == null) return notFound();
    if (row['is_system'] == true) {
      return DemoResponse(422, {
        'success': false,
        'message': 'Giá trị hệ thống không xoá được — hãy ẩn.',
        'reason': 'system_level',
        'errors': {
          'code': ['Giá trị hệ thống không xoá được — hãy ẩn.'],
        },
      });
    }
    _tabs.remove(row);
    return ok(null);
  }

  // ---------------------------------------------------------- Nhật ký

  List<Map<String, dynamic>> audit(String? id) {
    final rows = [
      for (final a in _audit)
        if (id == null || a['target_id'] == id) a,
    ]..sort((x, y) => '${y['created_at']}'.compareTo('${x['created_at']}'));
    return rows;
  }

  // ---------------------------------------------------------- Nội dung tệp

  Future<Uint8List> _content(Map<String, dynamic> d) async {
    final name = '${d['file_name']}';
    final ext = name.split('.').last.toLowerCase();
    switch (ext) {
      case 'pdf':
        final doc = pw.Document();
        for (var p = 1; p <= 3; p++) {
          doc.addPage(
            pw.Page(
              build: (_) => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('VIOMNI - ban demo', style: const pw.TextStyle()),
                  pw.SizedBox(height: 12),
                  pw.Text('Tai lieu ${d['id']} - trang $p / 3'),
                  pw.SizedBox(height: 8),
                  for (var i = 0; i < 12; i++)
                    pw.Text(
                      'Dieu $i. Noi dung mau cua tai lieu de xem truc tiep.',
                    ),
                ],
              ),
            ),
          );
        }
        return doc.save();
      case 'jpg' || 'jpeg' || 'png':
        final image = img.Image(width: 480, height: 320);
        img.fill(image, color: img.ColorRgb8(29, 95, 209));
        return Uint8List.fromList(img.encodePng(image));
      case 'xlsx':
        return buildXlsxTable('Bang gia', [
          ['Mẫu đàn', 'Serial', 'Giá bán'],
          ['YAMAHA U1H', '3301174', 48500000],
          ['KAWAI K-300', '2814402', 126000000],
          ['YAMAHA UX3', '3561208', 62000000],
        ]);
      default:
        return Uint8List.fromList(
          utf8.encode(
            'Hướng dẫn bảo quản đàn sau giao\n\n'
            '1. Đặt đàn cách tường 10 cm, tránh nắng trực tiếp.\n'
            '2. Giữ độ ẩm phòng 45–60%.\n'
            '3. Lên dây lại sau 3 tháng đầu.\n',
          ),
        );
    }
  }

  // ---------------------------------------------------------- Đăng ký

  void register(DemoRoutes r) {
    r.get(
      '/customers/catalogs',
      (req) => req.q('group') == 'CRM_DOCUMENT_CATEGORY'
          ? ok([
              for (final t in _tabs)
                if (t['is_active'] == true) t,
            ])
          : ok(const <Object>[]),
    );

    r.delete('/system-options/{id}', (req) {
      if (!ownsOption(req.params['id'])) return ok(null);
      return deleteOption(req);
    });

    r.post('/business-documents/counts', (req) {
      final cats = req.json['categories'];
      return ok({
        if (cats is List)
          for (final c in cats)
            '$c': {
              'CONTRACT': 0,
              'INVOICE': 0,
              'OTHER': _docs.where((d) => d['category'] == '$c').length,
              'total': _docs.where((d) => d['category'] == '$c').length,
            },
      });
    });

    r.get('/business-documents', (req) {
      final cat = req.q('category');
      final rows = [
        for (final d in _docs)
          if (cat == null || d['category'] == cat) d,
      ]..sort((x, y) => '${y['created_at']}'.compareTo('${x['created_at']}'));
      return ok(rows);
    });

    r.get('/business-documents/{id}/download', (req) async {
      final d = _docs.where((x) => x['id'] == req.params['id']).firstOrNull;
      if (d == null) return notFound();
      return DemoResponse(200, await _content(d));
    });

    r.post('/business-documents', (req) {
      final b = req.json;
      final cat = _s(b['category']);
      if (cat == null) return _field('category', 'Thiếu tab tài liệu.');
      final name = _s(b['file']) ?? _s(b['title']) ?? 'tep';
      final d = _doc(demoNewId(), cat, name, 240000, folder: _s(b['folder']));
      d['created_at'] = DateTime.now().toUtc().toIso8601String();
      d['updated_at'] = d['created_at'];
      _docs.insert(0, d);
      _audit.add(_log('created', d, actor: _a));
      return created(d);
    });

    r.post('/business-documents/{id}/file', (req) {
      final d = _docs.where((x) => x['id'] == req.params['id']).firstOrNull;
      if (d == null) return notFound();
      final name = _s(req.json['file']) ?? '${d['file_name']}';
      final before = d['file_name'];
      d['file_name'] = name;
      d['mime_type'] = _mime(name);
      d['updated_at'] = DateTime.now().toUtc().toIso8601String();
      _audit.add(
        _log(
          'updated',
          d,
          actor: _a,
          fields: {
            'file_name': {'from': before, 'to': name},
          },
        ),
      );
      return ok(d);
    });

    r.put('/business-documents/{id}', (req) {
      final d = _docs.where((x) => x['id'] == req.params['id']).firstOrNull;
      if (d == null) return notFound();
      final b = req.json;
      final fields = <String, dynamic>{};
      if (b.containsKey('folder')) {
        final f = _s(b['folder']);
        if (f != null && f.length > 120) {
          return _field('folder', 'Tên nhóm tối đa 120 ký tự.');
        }
        fields['folder'] = {'from': d['folder'], 'to': f};
        d['folder'] = f;
      }
      if (b.containsKey('note')) {
        final n = _s(b['note']);
        if (n != null && n.length > 1000) {
          return _field('note', 'Ghi chú tối đa 1000 ký tự.');
        }
        fields['note'] = {'from': d['note'], 'to': n};
        d['note'] = n;
      }
      d['updated_at'] = DateTime.now().toUtc().toIso8601String();
      if (fields.isNotEmpty) {
        _audit.add(_log('updated', d, actor: _a, fields: fields));
      }
      return ok(d);
    });

    r.delete('/business-documents/{id}', (req) {
      final d = _docs.where((x) => x['id'] == req.params['id']).firstOrNull;
      if (d == null) return notFound();
      _docs.remove(d);
      _audit.add(_log('deleted', d, actor: _a));
      return ok(null);
    });

    // ------------------------------------------------------------ Tệp

    r.get('/drive/folders', (_) => ok(_folders));

    r.post('/drive/folders', (req) {
      final name = _s(req.json['name']);
      if (name == null) return _field('name', 'Tên thư mục không được trống.');
      if (name.length > 128) {
        return _field('name', 'Tên thư mục tối đa 128 ký tự.');
      }
      final row = {
        'id': demoNewId(),
        'name': name,
        'parent_id': _s(req.json['parent_id']),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      };
      _folders.add(row);
      return created(row);
    });

    r.put('/drive/folders/{id}', (req) {
      final f = _folders.where((x) => x['id'] == req.params['id']).firstOrNull;
      if (f == null) return notFound('Not found.');
      final name = _s(req.json['name']);
      if (name == null) return _field('name', 'Tên thư mục không được trống.');
      f['name'] = name;
      return ok(f);
    });

    r.delete('/drive/folders/{id}', (req) {
      final id = req.params['id'];
      final f = _folders.where((x) => x['id'] == id).firstOrNull;
      if (f == null) return notFound('Not found.');
      final busy =
          _folders.any((x) => x['parent_id'] == id) ||
          _files.any((x) => x['folder_id'] == id && x['trashed'] != true);
      if (busy) {
        return const DemoResponse(409, {
          'success': false,
          'message': 'Thư mục không rỗng — hãy xoá/di chuyển nội dung trước.',
        });
      }
      _folders.remove(f);
      return ok(null);
    });

    r.get('/drive/files/trashed', (req) {
      return paged(req, [
        for (final f in _files)
          if (f['trashed'] == true) _public(f),
      ], defaultPerPage: 100);
    });

    r.get('/drive/files', (req) {
      final folder = req.q('folder_id');
      final q = req.q('search')?.toLowerCase();
      return paged(req, [
        for (final f in _files)
          if (f['trashed'] != true &&
              f['folder_id'] == folder &&
              (q == null || '${f['name']}'.toLowerCase().contains(q)))
            _public(f),
      ], defaultPerPage: 100);
    });

    r.post('/drive/files', (req) {
      final folder = _s(req.json['folder_id']);
      if (folder != null && !_folders.any((x) => x['id'] == folder)) {
        return _field('folder_id', 'Thư mục không tồn tại.');
      }
      final f = _file(
        demoNewId(),
        folder,
        _s(req.json['file']) ?? 'tep',
        180000,
      );
      f['created_at'] = DateTime.now().toUtc().toIso8601String();
      _files.insert(0, f);
      _usedBytes += 180000;
      return created(_public(f));
    });

    r.delete('/drive/files/{id}', (req) {
      final f = _files.where((x) => x['id'] == req.params['id']).firstOrNull;
      if (f == null) return notFound('Not found.');
      f['trashed'] = true;
      return ok(null);
    });

    r.post('/drive/files/{id}/restore', (req) {
      final f = _files.where((x) => x['id'] == req.params['id']).firstOrNull;
      if (f == null) return notFound('Not found.');
      f['trashed'] = false;
      var toRoot = false;
      if (f['folder_id'] != null &&
          !_folders.any((x) => x['id'] == f['folder_id'])) {
        f['folder_id'] = null;
        toRoot = true;
      }
      return ok({..._public(f), 'restored_to_root': toRoot});
    });

    r.get(
      '/drive/storage',
      (_) => ok({
        'used_bytes': _usedBytes,
        'quota_bytes': 10 * 1024 * 1024 * 1024,
      }),
    );
  }
}
