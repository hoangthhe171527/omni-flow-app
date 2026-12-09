import '../demo_backend.dart';
import '../demo_seed.dart';

/// Id đề xuất mẫu — `inbox_demo` gắn vào dòng chuông "Claude đề xuất …".
abstract final class DemoMcpIds {
  static const expense = 'dx-demo-chi-van-chuyen';
  static const message = 'dx-demo-gui-tin';
  static const closePeriod = 'dx-demo-khoa-so';
  static const ownReceipt = 'dx-demo-ghi-thu';
  static const expired = 'dx-demo-het-han';
}

const _minhAnh = '01900000-0000-7000-8000-00000000a002';

/// Kết nối Claude (MCP Đợt 4, `03-KHOA-VA-DUYET.md` §4–§5) cho bản demo:
/// trạng thái công ty, khoá của tôi, đề xuất chờ duyệt (một đề xuất của chính
/// người dùng demo ở Tài chính — không tự duyệt được), duyệt / từ chối. Duyệt
/// "Khoá sổ" giả lập bản ghi đã đổi (409 `da_doi`).
void registerMcpDemo(DemoRoutes r) {
  final store = _McpStore();

  r.get(
    '/mcp/ket-noi',
    (_) => ok({
      'mcp_url': 'https://api.viomni.vn/api/v1/mcp/viomni',
      'mcp_url_bi_danh': 'https://api.viomni.vn/api/v1/mcp/lms',
      'client': const [],
      'ket_noi_claude': true,
      'tat_khan_cap_luc': null,
      'quyen': {'mcp_use': true, 'mcp_manage': true},
      'khoa': {
        'han_cho_phep_ngay': [30, 90, 365],
        'han_mac_dinh_ngay': 90,
        'nhac_truoc_ngay': 7,
        'toi_da': 20,
      },
      'de_xuat': {'het_han_gio': 72, 'nhac_truoc_gio': 12},
    }),
  );

  r.get('/mcp/khoa', (_) {
    final now = DateTime.now();
    return DemoResponse(200, {
      'success': true,
      'data': [
        _key('k-demo-1', 'Script nhập lô', now.copyWith(hour: 7, minute: 15)),
        _key(
          'k-demo-2',
          'Khách chờ trả lời',
          now.subtract(const Duration(days: 1)),
        ),
      ],
      'meta': {'total': 2, 'page': 1, 'per_page': 20, 'last_page': 1},
    });
  });

  r.get('/mcp/de-xuat', (req) {
    final status = req.q('trang_thai') ?? 'cho';
    final rows = [
      for (final p in store.all)
        if (status == 'tat_ca' || p['trang_thai'] == status) p,
    ];
    return DemoResponse(200, {
      'success': true,
      'data': rows,
      'meta': {
        'total': rows.length,
        'page': 1,
        'per_page': 100,
        'last_page': 1,
        'quan_ly': true,
      },
    });
  });

  r.get('/mcp/de-xuat/{id}', (req) {
    final p = store.find(req.params['id']);
    return p == null ? notFound('Không tìm thấy đề xuất.') : ok(p);
  });

  r.post('/mcp/de-xuat/{id}/duyet', (req) {
    final p = store.find(req.params['id']);
    if (p == null) return notFound('Không tìm thấy đề xuất.');
    if (p['trang_thai'] != 'cho') return _notPending(p);
    if (p['duyet_duoc'] != true) {
      return DemoResponse(403, {
        'success': false,
        'message':
            'Đề xuất ở miền `finance` phải do người khác duyệt (không tự '
            'duyệt đề xuất của khoá mình).',
        'ma_loi': 'thieu_quyen',
      });
    }
    if (p['id'] == DemoMcpIds.closePeriod) {
      store.decide(p, 'da_doi');
      return DemoResponse(409, {
        'success': false,
        'message':
            'Bản ghi đã bị sửa sau lúc Claude đề xuất — đề xuất chuyển "đã '
            'đổi, xem lại", không chạy.',
        'ma_loi': 'trung',
        'trang_thai': 'da_doi',
      });
    }
    store.decide(p, 'da_duyet', result: {'ma': 'ok', 'thong_bao': 'Đã chạy.'});
    return ok(p);
  });

  r.post('/mcp/de-xuat/{id}/tu-choi', (req) {
    final p = store.find(req.params['id']);
    if (p == null) return notFound('Không tìm thấy đề xuất.');
    if (p['trang_thai'] != 'cho') return _notPending(p);
    store.decide(p, 'tu_choi', reason: req.json['ly_do'] as String?);
    return ok(p);
  });
}

DemoResponse _notPending(Map<String, dynamic> p) => DemoResponse(409, {
  'success': false,
  'message': switch (p['trang_thai']) {
    'het_han' => 'Đề xuất đã hết hạn — Claude cần đề xuất lại.',
    'da_duyet' => 'Đề xuất đã được duyệt.',
    'tu_choi' => 'Đề xuất đã bị từ chối.',
    'da_doi' => 'Bản ghi đã đổi sau lúc đề xuất — đề xuất không chạy được nữa.',
    _ => 'Đề xuất không còn chờ duyệt.',
  },
  'ma_loi': 'trung',
  'trang_thai': p['trang_thai'],
});

Map<String, dynamic> _key(String id, String name, DateTime lastUsed) => {
  'id': id,
  'ten': name,
  'tien_to': 'vk_${id.hashCode.toRadixString(16).padLeft(8, '0')}',
  'user_id': demoMeId,
  'che_do': 'tu_dong',
  'bo_tool': null,
  'trang_thai': 'hoat_dong',
  'het_han': DateTime.now()
      .add(const Duration(days: 80))
      .toUtc()
      .toIso8601String(),
  'dung_cuoi_luc': lastUsed.toUtc().toIso8601String(),
  'tao_luc': DateTime.now()
      .subtract(const Duration(days: 10))
      .toUtc()
      .toIso8601String(),
};

class _McpStore {
  _McpStore() {
    final now = DateTime.now();
    String iso(DateTime t) => t.toUtc().toIso8601String();
    Map<String, dynamic> p({
      required String id,
      required String op,
      required String moTa,
      required String hang,
      required Map<String, dynamic> thamSo,
      required Duration left,
      required Duration age,
      String by = _minhAnh,
      String byName = 'Trần Minh Anh',
      String? lyDo,
      String? khoa,
      bool canApprove = true,
      String status = 'cho',
    }) => {
      'id': id,
      'trang_thai': status,
      'thao_tac': {
        'id': op,
        'mo_ta': moTa,
        'hang': hang,
        'mien': op.split('.').first,
      },
      'xem_truoc': {'thao_tac': op, 'mo_ta': moTa, 'tham_so': thamSo},
      'tham_so': thamSo,
      'if_match': null,
      'ly_do': lyDo,
      'nguoi_de_xuat': {'id': by, 'ten': byName},
      'khoa_id': khoa,
      'che_do': khoa == null ? 'chat' : 'tu_dong',
      'het_han': iso(now.add(left)),
      'tao_luc': iso(now.subtract(age)),
      'nguoi_duyet': null,
      'duyet_luc': null,
      'ly_do_tu_choi': null,
      'ket_qua': null,
      'duyet_duoc': canApprove,
      'link': 'https://omni.app.sunriseieco.vn/settings/claude/proposals/$id',
    };

    all.addAll([
      p(
        id: DemoMcpIds.expense,
        op: 'finance.expenses.create',
        moTa: 'Ghi chi phí vận chuyển',
        hang: 'ghi_quan_trong',
        thamSo: {
          'so_tien': 2450000,
          'lo': 'NK2612-04',
          'nha_cung_cap': 'Vận tải Hải Minh',
          'tai_khoan': 'VCB ••0011',
          'ngay_chi': '09/12/2026',
          'chung_tu': 'hd-van-chuyen.pdf',
        },
        lyDo:
            'Hoá đơn vận chuyển gửi qua email sáng 09/12, khớp lô '
            'NK2612-04.',
        khoa: 'k-demo-1',
        left: const Duration(hours: 68, minutes: 20),
        age: const Duration(minutes: 2),
      ),
      p(
        id: DemoMcpIds.message,
        op: 'inbox.messages.send',
        moTa: 'Gửi tin cho Lê Thu Hà',
        hang: 'ghi',
        thamSo: {
          'khach_hang': 'Lê Thu Hà',
          'noi_dung':
              'Dạ chị Hà, đàn đã về kho, bên em hẹn giao chiều thứ Sáu '
              '12/12 được không ạ?',
        },
        lyDo: 'Khách hỏi lịch giao từ hôm qua, chưa ai trả lời.',
        khoa: 'k-demo-2',
        left: const Duration(hours: 71, minutes: 5),
        age: const Duration(hours: 1),
      ),
      p(
        id: DemoMcpIds.closePeriod,
        op: 'finance.periods.close',
        moTa: 'Khoá sổ tháng 11/2026',
        hang: 'ghi_quan_trong',
        thamSo: {'ky': '2026-11'},
        lyDo: 'Đã đối chiếu đủ thu chi tháng 11.',
        left: const Duration(hours: 12, minutes: 10),
        age: const Duration(hours: 60),
      ),
      p(
        id: DemoMcpIds.ownReceipt,
        op: 'finance.receipts.create',
        moTa: 'Ghi thu đơn ĐH-2612-014',
        hang: 'ghi_quan_trong',
        thamSo: {
          'so_tien': 15000000,
          'don_hang': 'ĐH-2612-014',
          'tai_khoan': 'VCB ••0011',
        },
        by: demoMeId,
        byName: 'Người dùng Demo',
        khoa: 'k-demo-1',
        canApprove: false,
        left: const Duration(hours: 40),
        age: const Duration(hours: 32),
      ),
      p(
        id: DemoMcpIds.expired,
        op: 'inventory.lots.update',
        moTa: 'Sửa giá vốn lô NK2611-07',
        hang: 'ghi_quan_trong',
        thamSo: {'lo': 'NK2611-07', 'gia_von': 182000000},
        status: 'het_han',
        left: const Duration(hours: -3),
        age: const Duration(hours: 75),
      ),
    ]);
  }

  final all = <Map<String, dynamic>>[];

  Map<String, dynamic>? find(String? id) {
    for (final p in all) {
      if (p['id'] == id) return p;
    }
    return null;
  }

  void decide(
    Map<String, dynamic> p,
    String status, {
    Map<String, dynamic>? result,
    String? reason,
  }) {
    p['trang_thai'] = status;
    p['duyet_duoc'] = false;
    p['nguoi_duyet'] = {'id': demoMeId, 'ten': 'Người dùng Demo'};
    p['duyet_luc'] = DateTime.now().toUtc().toIso8601String();
    if (result != null) p['ket_qua'] = result;
    final text = reason?.trim() ?? '';
    if (text.isNotEmpty) p['ly_do_tu_choi'] = text;
  }
}
