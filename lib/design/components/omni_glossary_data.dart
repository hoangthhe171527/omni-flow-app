import '../../core/search/omni_fold.dart';

/// Danh mục nhóm thuật ngữ dùng chung trên toàn app Mobile.
class OmniGlossaryCategory {
  const OmniGlossaryCategory({required this.id, required this.label});

  final String id;
  final String label;
}

/// Một mục giải thích thuật ngữ (đồng bộ 1:1 với `glossary-terms.ts` trên Web).
class OmniGlossaryTerm {
  const OmniGlossaryTerm({
    required this.id,
    required this.code,
    required this.cat,
    required this.title,
    required this.short,
    required this.detail,
    this.example,
    this.aliases = const [],
  });

  final String id;
  final String code;
  final String cat;
  final String title;
  final String short;
  final String detail;
  final String? example;
  final List<String> aliases;
}

const omniGlossaryCategories = <OmniGlossaryCategory>[
  OmniGlossaryCategory(id: 'phieu_kho', label: 'Phiếu kho (14 mã)'),
  OmniGlossaryCategory(id: 'van_hanh', label: 'Vận hành & Báo cáo kho'),
  OmniGlossaryCategory(id: 'nhap_khau', label: 'Nhập khẩu & Vận chuyển'),
  OmniGlossaryCategory(id: 'ban_hang', label: 'Bán hàng & Bảo hành'),
  OmniGlossaryCategory(id: 'nhan_su', label: 'Nhân sự & Tài chính'),
];

const omniGlossaryTerms = <OmniGlossaryTerm>[
  // Phiếu kho (14 mã)
  OmniGlossaryTerm(
    id: 'LO',
    code: 'LO',
    cat: 'phieu_kho',
    title: 'Nhận lô',
    short: 'Nhập cả lô hàng từ nhà cung cấp nước ngoài.',
    detail:
        'Phiếu nhập cả lô hàng từ nhà cung cấp nước ngoài vào kho, kèm chi phí lô và giá vốn từng món.',
    example: 'VD: Lô EP-261113 về kho tạo phiếu LO-2612-065.',
    aliases: ['nhan lo', 'import lot', 'lo hang'],
  ),
  OmniGlossaryTerm(
    id: 'NK',
    code: 'NK',
    cat: 'phieu_kho',
    title: 'Nhập hàng mới',
    short: 'Nhập hàng quản lý theo số lượng vào tồn kho.',
    detail:
        'Phiếu nhập hàng quản lý theo số lượng (phụ kiện, hàng mới nguyên hộp) vào tồn kho.',
    example: 'VD: Nhập 20 ghế piano BC-1 từ nhà phân phối.',
    aliases: ['nhap hang moi', 'nhap kho', 'goods receipt'],
  ),
  OmniGlossaryTerm(
    id: 'NL',
    code: 'NL',
    cat: 'phieu_kho',
    title: 'Nhập lẻ',
    short: 'Nhập từng món có số serial riêng ngoài lô.',
    detail:
        'Phiếu nhập từng món hàng có số serial riêng không đi qua lô nhập khẩu.',
    example: 'VD: Mua lại 1 cây lẻ từ khách và nhập kho.',
    aliases: ['nhap le', 'single receipt', 'serial'],
  ),
  OmniGlossaryTerm(
    id: 'PM',
    code: 'PM',
    cat: 'phieu_kho',
    title: 'Mua trong nước',
    short: 'Thu mua nội địa kèm giấy mua bán và công nợ.',
    detail:
        'Phiếu thu mua trong nước kèm thông tin người bán, hợp đồng/giấy mua bán và công nợ.',
    example: 'VD: Thu mua cây đã qua sử dụng trong nước.',
    aliases: ['mua trong nuoc', 'thu mua', 'purchase'],
  ),
  OmniGlossaryTerm(
    id: 'TD',
    code: 'TD',
    cat: 'phieu_kho',
    title: 'Nhập tồn đầu',
    short: 'Khai báo số dư tồn ban đầu khi lên hệ thống.',
    detail:
        'Phiếu khai báo số dư hàng tồn ban đầu khi mới đưa kho lên hệ thống (thường từ Excel).',
    example: 'VD: Chuyển tồn kho cũ sang Viomni ngày đầu vận hành.',
    aliases: ['ton dau', 'opening balance', 'excel'],
  ),
  OmniGlossaryTerm(
    id: 'CK',
    code: 'CK',
    cat: 'phieu_kho',
    title: 'Chuyển kho',
    short: 'Điều chuyển hàng giữa hai kho nội bộ.',
    detail:
        'Phiếu điều chuyển hàng giữa hai kho nội bộ. Nếu bật xác nhận, kho đến phải bấm Nhận hàng.',
    example: 'VD: Chuyển từ Kho Tổng sang Showroom Q7.',
    aliases: ['chuyen kho', 'dieu chuyen', 'transfer'],
  ),
  OmniGlossaryTerm(
    id: 'KK',
    code: 'KK',
    cat: 'phieu_kho',
    title: 'Kiểm kê',
    short: 'Đếm thực tế để đối chiếu với tồn sổ sách.',
    detail:
        'Phiếu đếm thực tế tại kho để đối chiếu với sổ sách. Lệch số lượng sẽ sinh phiếu điều chỉnh (DC).',
    example: 'VD: Kiểm kê định kỳ cuối quý.',
    aliases: ['kiem ke', 'stocktake', 'count'],
  ),
  OmniGlossaryTerm(
    id: 'DC',
    code: 'DC',
    cat: 'phieu_kho',
    title: 'Điều chỉnh',
    short: 'Tăng/giảm tồn do chênh lệch, hư hỏng, mất mát.',
    detail:
        'Phiếu tăng/giảm tồn kho do chênh lệch kiểm kê, hư hỏng, sai serial hoặc mất mát (cần duyệt nếu thiếu quyền).',
    example: 'VD: Giảm 2 phụ kiện bị hỏng khi vận chuyển.',
    aliases: ['dieu chinh', 'adjustment', 'sai lech'],
  ),
  OmniGlossaryTerm(
    id: 'XK',
    code: 'XK',
    cat: 'phieu_kho',
    title: 'Xuất bán',
    short: 'Xuất giao hàng theo đơn và ghi nhận giá vốn.',
    detail:
        'Phiếu xuất kho giao hàng cho khách theo đơn bán, đồng thời ghi nhận giá vốn hàng bán.',
    example: 'VD: Giao đơn DH-2026-0148 sinh phiếu XK.',
    aliases: ['xuat ban', 'xuat kho', 'giao hang', 'cogs'],
  ),
  OmniGlossaryTerm(
    id: 'TH',
    code: 'TH',
    cat: 'phieu_kho',
    title: 'Khách trả',
    short: 'Nhận lại hàng khách mua và xử lý hoàn tiền.',
    detail:
        'Phiếu nhận lại hàng khách đã mua (trả hàng / đổi hàng) và xử lý hoàn tiền nếu có.',
    example: 'VD: Khách trả lại trong thời hạn đổi trả.',
    aliases: ['khach tra', 'tra hang', 'doi tra', 'return'],
  ),
  OmniGlossaryTerm(
    id: 'KG',
    code: 'KG',
    cat: 'phieu_kho',
    title: 'Ký gửi / Cho mượn',
    short: 'Xuất sang kho ký gửi/đối tác, hàng vẫn thuộc công ty.',
    detail:
        'Xuất hàng sang kho ký gửi, showroom đối tác hoặc cho mượn biểu diễn (hàng vẫn thuộc sở hữu công ty) và nhận lại khi hết hạn đối soát.',
    example: 'VD: Gửi 1 cây sang sự kiện / đại lý trưng bày.',
    aliases: ['ky gui', 'cho muon', 'consignment', 'loan'],
  ),
  OmniGlossaryTerm(
    id: 'RTV',
    code: 'RTV',
    cat: 'phieu_kho',
    title: 'Trả hàng NCC (Return to Vendor)',
    short: 'Xuất trả hàng lỗi hoặc sai quy cách về nhà cung cấp.',
    detail:
        'Phiếu xuất trả hàng lỗi, sai quy cách hoặc thoả thuận hoàn lại cho nhà cung cấp. Giảm tồn kho và ghi nhận tiền hoàn nếu có.',
    example: 'VD: Trả 1 cây lỗi kỹ thuật về Epco.',
    aliases: [
      'tra hang ncc',
      'tra ncc',
      'return to vendor',
      'tra nha cung cap',
    ],
  ),
  OmniGlossaryTerm(
    id: 'GV',
    code: 'GV',
    cat: 'phieu_kho',
    title: 'Chốt giá vốn',
    short: 'Phân bổ chi phí lô để chốt giá vốn chính thức.',
    detail:
        'Phiếu phân bổ toàn bộ chi phí lô nhập khẩu (cước, thuế, phí…) để chốt giá vốn chính thức cho từng món hàng.',
    example: 'VD: Chốt lô sau khi đã trả đủ hoá đơn chi phí.',
    aliases: ['chot gia von', 'gia von', 'landed cost'],
  ),
  OmniGlossaryTerm(
    id: 'SV',
    code: 'SV',
    cat: 'phieu_kho',
    title: 'Sửa giá vốn',
    short: 'Điều chỉnh lại giá vốn đã chốt khi phát sinh chi phí.',
    detail:
        'Phiếu điều chỉnh lại giá vốn đã chốt khi phát sinh chênh lệch hoặc chi phí bổ sung.',
    example: 'VD: Bổ sung phí lưu kho phát sinh muộn.',
    aliases: ['sua gia von', 'revalue', 'dieu chinh gia von'],
  ),

  // Vận hành & Báo cáo kho (8)
  OmniGlossaryTerm(
    id: 'QC',
    code: 'QC',
    cat: 'van_hanh',
    title: 'Kiểm tra chất lượng (Quality Control)',
    short: 'Cổng kiểm tra trước khi xuất giao hàng.',
    detail:
        'Cổng kiểm tra trước khi xuất giao. Hệ thống cảnh báo hoặc chặn xuất nếu hàng còn lỗi ghi chú hay phiếu xử lý/tân trang chưa hoàn tất.',
    example: 'Ba mức cài đặt: Tắt · Cảnh báo · Chặn xuất.',
    aliases: ['kiem tra chat luong', 'quality control', 'chan xuat'],
  ),
  OmniGlossaryTerm(
    id: 'NXT',
    code: 'NXT',
    cat: 'van_hanh',
    title: 'Báo cáo Nhập – Xuất – Tồn',
    short: 'Tổng hợp Tồn đầu + Nhập − Xuất = Tồn cuối theo kỳ.',
    detail:
        'Tổng hợp theo kỳ: Tồn đầu kỳ + Nhập trong kỳ − Xuất trong kỳ = Tồn cuối kỳ (cả số lượng và giá trị vốn).',
    example: 'Bấm vào từng ô số để mở danh sách phiếu gốc.',
    aliases: ['nhap xuat ton', 'bao cao kho'],
  ),
  OmniGlossaryTerm(
    id: 'TON_LAU',
    code: 'Tồn lâu',
    cat: 'van_hanh',
    title: 'Hàng tồn lâu ngày',
    short: 'Hàng vượt ngưỡng số ngày tồn kho quy định.',
    detail:
        'Hàng còn trong kho vượt ngưỡng số ngày quy định của loại hàng (mặc định 90 ngày nếu không cấu hình riêng).',
    example: 'Dùng để ưu tiên đẩy bán hoặc khuyến mãi.',
    aliases: ['ton lau', 'aged', 'luu kho'],
  ),
  OmniGlossaryTerm(
    id: 'MIN_QTY',
    code: 'Định mức',
    cat: 'van_hanh',
    title: 'Định mức tối thiểu',
    short: 'Ngưỡng tồn tối thiểu kích hoạt nhãn Sắp hết.',
    detail:
        'Ngưỡng tồn còn bán thấp nhất của hàng theo số lượng. Chạm/dưới ngưỡng hệ thống gắn nhãn Sắp hết.',
    example: 'Nhập 0 nếu không muốn cảnh báo.',
    aliases: ['dinh muc', 'toi thieu', 'min_qty', 'sap het'],
  ),
  OmniGlossaryTerm(
    id: 'LOCK_MODE',
    code: 'Khoá sổ',
    cat: 'van_hanh',
    title: 'Chế độ khoá sổ Kho',
    short: 'Chặn sửa phiếu lùi ngày vào kỳ đã chốt.',
    detail:
        'Tiêu chuẩn: chặn sửa phiếu ảnh hưởng tiền kỳ đã khoá. Chặt toàn bộ: chặn luôn cả phiếu nhập / chuyển kho lùi ngày vào kỳ đã khoá.',
    example: 'Bảo vệ số liệu báo cáo tháng đã chốt.',
    aliases: ['khoa so', 'period lock', 'strict_all_stock'],
  ),
  OmniGlossaryTerm(
    id: 'HOLD_EXP',
    code: 'Giữ hàng',
    cat: 'van_hanh',
    title: 'Tự nhả hàng giữ',
    short: 'Số ngày tối đa giữ hàng trước khi tự trả về tồn bán.',
    detail:
        'Số ngày tối đa giữ hàng cho đơn chưa xác nhận / quá hạn. Hệ thống tự quét hằng ngày (00:30) để trả lại tồn còn bán.',
    example: 'Đặt 0 ngày để tắt tự động nhả.',
    aliases: ['giu hang', 'tu nha', 'hold expiry'],
  ),
  OmniGlossaryTerm(
    id: 'AVG_COST',
    code: 'Giá vốn BQ',
    cat: 'van_hanh',
    title: 'Giá vốn bình quân',
    short: 'Giá vốn đơn vị tính lại sau mỗi lần nhập.',
    detail:
        'Giá vốn đơn vị của hàng quản lý theo số lượng, tự tính lại theo bình quân gia quyền sau mỗi lần nhập hàng.',
    example: 'Áp dụng cho Hàng mới & Vật tư xưởng.',
    aliases: ['gia von bq', 'binh quan', 'weighted average'],
  ),
  OmniGlossaryTerm(
    id: 'WH_TYPES',
    code: 'Loại kho',
    cat: 'van_hanh',
    title: 'Phân loại kho',
    short: 'Kho thường · Showroom · Xưởng · Ký gửi.',
    detail:
        'Kho thường (lưu trữ), Showroom (trưng bày/bán lẻ), Xưởng (xử lý/tân trang), Ký gửi (gửi đối tác bên ngoài).',
    example: 'Giúp lọc đúng kho khi chuyển hàng hoặc ký gửi.',
    aliases: ['loai kho', 'physical', 'showroom', 'workshop', 'consignment'],
  ),

  // Nhập khẩu & Vận chuyển (7)
  OmniGlossaryTerm(
    id: 'CBM',
    code: 'CBM',
    cat: 'nhap_khau',
    title: 'CBM (Cubic Meter — m³)',
    short: 'Thể tích hàng trong container (m³) để chia cước.',
    detail:
        'Thể tích chiếm chỗ trong container (mét khối). Dùng để phân bổ cước biển / chi phí vận chuyển theo đúng kích thước hàng.',
    example:
        'Ba cách chia chi phí lô: Theo giá ngoại tệ · Chia đều · Theo CBM.',
    aliases: ['cbm', 'the tich', 'met khoi', 'm3'],
  ),
  OmniGlossaryTerm(
    id: 'ETD_ETA_ATA',
    code: 'ETD / ETA / ATA',
    cat: 'nhap_khau',
    title: 'Mốc thời gian vận chuyển',
    short: 'Ngày dự kiến đi (ETD), dự kiến đến (ETA), thực tế đến (ATA).',
    detail:
        'ETD: ngày tàu dự kiến rời cảng. ETA: ngày dự kiến cập cảng. ATA: ngày tàu thực tế đã tới cảng.',
    example: 'Dùng để cảnh báo lô trễ lịch.',
    aliases: ['etd', 'eta', 'ata', 'lich tau'],
  ),
  OmniGlossaryTerm(
    id: 'BL',
    code: 'B/L',
    cat: 'nhap_khau',
    title: 'Vận đơn (Bill of Lading)',
    short: 'Chứng từ vận tải biển xác nhận quyền nhận hàng.',
    detail:
        'Chứng từ vận chuyển đường biển do hãng tàu phát hành, xác nhận lô hàng đã nhận lên tàu và quyền nhận hàng ở cảng đích.',
    example: 'Bắt buộc khi theo dõi chứng từ thông quan.',
    aliases: ['bl', 'b/l', 'van don', 'bill of lading'],
  ),
  OmniGlossaryTerm(
    id: 'INCOTERMS',
    code: 'Incoterms',
    cat: 'nhap_khau',
    title: 'Điều kiện giao hàng quốc tế',
    short: 'Quy định bên nào trả cước, bảo hiểm và chịu rủi ro.',
    detail:
        'Quy định bên mua hay bên bán chịu cước, bảo hiểm và rủi ro: EXW / FCA / FOB / CFR (người mua trả cước) · CIF / DAP / DDP (trị giá đã gồm cước).',
    example: 'Hệ thống gợi ý cộng cước khi kiểm tờ khai.',
    aliases: ['incoterms', 'fob', 'cif', 'exw', 'dap', 'ddp'],
  ),
  OmniGlossaryTerm(
    id: 'VAT_IMPORT',
    code: 'VAT NK',
    cat: 'nhap_khau',
    title: 'VAT vào giá vốn vs Khấu trừ riêng',
    short: 'Cộng thẳng vào giá vốn hay tách ra chờ khấu trừ.',
    detail:
        'Tính vào giá vốn: cộng thẳng VAT nhập khẩu vào giá vốn hàng. Khấu trừ riêng: tách ra dòng VAT chờ khấu trừ để báo cáo Tài chính riêng.',
    example: 'Cấu hình mặc định toàn công ty, có thể ghi đè từng lô.',
    aliases: ['vat nk', 'vat nhap khau', 'khau tru', 'vat_into_cost'],
  ),
  OmniGlossaryTerm(
    id: 'NET_DUE',
    code: 'Nợ ròng',
    cat: 'nhap_khau',
    title: 'Công nợ ròng sau hàng thiếu',
    short: 'Ngoại tệ còn phải trả sau khi trừ hàng báo thiếu.',
    detail:
        'Số ngoại tệ còn phải trả nhà cung cấp sau khi đã tạm trừ giá trị các món hàng báo thiếu khi kiểm nhận lô.',
    example: 'Hiển thị thêm khi lô có hàng báo thiếu.',
    aliases: ['no rong', 'hang thieu', 'missing_yen', 'net_due'],
  ),
  OmniGlossaryTerm(
    id: 'PRESALE',
    code: 'Bán trước',
    cat: 'nhap_khau',
    title: 'Mở bán trước khi hàng về',
    short: 'Cho phép đặt trước các món trong lô đang về.',
    detail:
        'Cho phép lên đơn đặt trước cho các món chưa về kho theo 3 mức: Không mở · Chỉ admin · Admin và sale.',
    example: 'Giúp giữ khách sớm khi lô đang trên tàu.',
    aliases: ['ban truoc', 'dat truoc', 'preorder', 'hang sap ve'],
  ),

  // Bán hàng & Bảo hành (5)
  OmniGlossaryTerm(
    id: 'QUOTE_ORDER',
    code: 'BG / ĐH',
    cat: 'ban_hang',
    title: 'Báo giá vs Đơn nháp vs Đơn đã xác nhận',
    short: 'Phân biệt chứng từ chưa giữ hàng, giữ tạm và đã chốt nợ.',
    detail:
        'Báo giá: chưa giữ hàng, chưa tính nợ. Đơn nháp: đang soạn, giữ tạm hàng. Đã xác nhận: chốt bán, ghi nhận công nợ.',
    example: 'Tách bạch tránh hiểu nhầm doanh thu và công nợ.',
    aliases: ['bao gia', 'don hang', 'don nhap', 'quote', 'order'],
  ),
  OmniGlossaryTerm(
    id: 'CREDIT_LIMIT',
    code: 'Hạn mức nợ',
    cat: 'ban_hang',
    title: 'Hạn mức công nợ khách',
    short: 'Số nợ tối đa cho phép đối với một khách hàng.',
    detail:
        'Số tiền nợ tối đa cho phép với một khách hàng (thường áp dụng cho đại lý). Vượt mức hệ thống sẽ cảnh báo.',
    example: 'Theo dõi tại danh sách & hồ sơ khách.',
    aliases: ['han muc no', 'cong no', 'credit limit'],
  ),
  OmniGlossaryTerm(
    id: 'VAT_SALES',
    code: 'VAT',
    cat: 'ban_hang',
    title: 'Thuế GTGT bán hàng',
    short: 'Hỗ trợ không thuế, 0–20%, hoặc giá đã gồm VAT.',
    detail:
        'Hỗ trợ không tính thuế, mức 0–20%, hoặc giá bán đã gồm VAT (hệ thống tự tách ngược tiền hàng và thuế).',
    example: 'Hiển thị đủ cả tiền hàng, VAT và tổng thanh toán.',
    aliases: ['vat', 'thue gtgt', 'hoa don'],
  ),
  OmniGlossaryTerm(
    id: 'OUT_OF_SCOPE',
    code: 'BH ngoài PV',
    cat: 'ban_hang',
    title: 'Ngoài phạm vi bảo hành',
    short: 'Lý do bắt buộc khi thu phí yêu cầu còn hạn BH.',
    detail:
        'Lý do bắt buộc nhập khi thu phí khách trên yêu cầu vẫn còn hạn bảo hành (ví dụ: rơi vỡ, vào nước, tác động ngoại lực).',
    example: 'Minh bạch lịch sử tính phí với khách.',
    aliases: ['bao hanh', 'ngoai pham vi', 'out of scope'],
  ),
  OmniGlossaryTerm(
    id: 'MERGE_CRM',
    code: 'Gộp khách',
    cat: 'ban_hang',
    title: 'Gộp khách trùng',
    short: 'Chuyển toàn bộ đơn, cơ hội, lịch sử sang hồ sơ chính.',
    detail:
        'Chuyển toàn bộ đơn hàng, cơ hội và lịch sử từ hồ sơ trùng sang hồ sơ chính. Thao tác không thể hoàn tác.',
    example: 'Chỉ người có quyền xoá khách mới thao tác được.',
    aliases: ['gop khach', 'khach trung', 'merge'],
  ),

  // Nhân sự & Tài chính (3)
  OmniGlossaryTerm(
    id: 'NET_GROSS',
    code: 'Net / Gross',
    cat: 'nhan_su',
    title: 'Thực lĩnh (Net) vs Tổng thu nhập (Gross)',
    short: 'Gross (AC) trước khấu trừ · Net (AE) thực trả.',
    detail:
        'Gross (AC): tổng lương + phụ cấp + thưởng trước khấu trừ. Net (AE): số tiền thực trả cho nhân viên sau khi trừ tạm ứng, phạt, BHXH…',
    example: 'Chọn cơ sở ghi chi phí khi khoá kỳ lương.',
    aliases: ['net', 'gross', 'thuc linh', 'bang luong'],
  ),
  OmniGlossaryTerm(
    id: 'KPI_TEAM',
    code: 'KPI đội',
    cat: 'nhan_su',
    title: 'Thưởng KPI theo đội',
    short: 'Chốt mốc thưởng chung của bộ phận trước khi khoá lương.',
    detail:
        'Chốt mốc thưởng theo kết quả chung của bộ phận rồi chia cho thành viên. Cần chốt trước khi khoá bảng lương.',
    example: 'Tránh nhân viên bị tính thưởng KPI = 0.',
    aliases: ['kpi doi', 'thuong doi', 'kpi'],
  ),
  OmniGlossaryTerm(
    id: 'FIN_LOCK',
    code: 'Khoá sổ TC',
    cat: 'nhan_su',
    title: 'Khoá sổ kỳ Tài chính',
    short: 'Chốt thu/chi của tháng đã đối soát.',
    detail:
        'Chốt thu/chi của tháng đã đối soát. Không được ghi mới, sửa hoặc huỷ chứng từ tiền có ngày nằm trong tháng đã khoá.',
    example: 'Liên kết trực tiếp với bảng lương và phiếu kho.',
    aliases: ['khoa so tc', 'tai chinh', 'chot thang'],
  ),
];

/// Tra thuật ngữ theo id hoặc mã ngắn (không phân biệt hoa thường).
OmniGlossaryTerm? omniGlossaryByCode(String code) {
  final needle = code.trim().toUpperCase();
  if (needle.isEmpty) return null;
  for (final t in omniGlossaryTerms) {
    if (t.id.toUpperCase() == needle || t.code.toUpperCase() == needle) {
      return t;
    }
  }
  return null;
}

/// Tìm kiếm thuật ngữ không phân biệt dấu tiếng Việt.
List<OmniGlossaryTerm> searchOmniGlossary(String query, {String? category}) {
  final hasCat = category != null && category.isNotEmpty && category != 'all';
  final folded = omniFoldQuery(query);
  final tokens = folded.isEmpty ? const <String>[] : folded.split(' ');
  return [
    for (final term in omniGlossaryTerms)
      if ((!hasCat || term.cat == category) &&
          tokens.every(
            (tok) => omniMatchesAny([
              term.id,
              term.code,
              term.title,
              term.short,
              term.detail,
              ...term.aliases,
            ], tok),
          ))
        term,
  ];
}

int omniGlossaryCountIn(String categoryId) =>
    omniGlossaryTerms.where((t) => t.cat == categoryId).length;
