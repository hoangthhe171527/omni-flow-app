/// Tên và đường dẫn màn Nhập khẩu. Tên route là khoá branch trong router và
/// được chép chuỗi ở `appItemSpecs` (app_shell_layout.dart).
abstract final class ImportRoutes {
  /// Theo dõi lô (docs/nhap-khau NK-2b). `?lot=` mở sẵn chi tiết lô đó.
  static const track = 'import.track';
  static const trackPath = '/import/track';

  /// Chi tiết lô (màn đẩy, artifact NK 05/12/2026) — con của Theo dõi lô.
  static const lot = 'import.lot';
  static const lotPath = ':lotId';

  /// Thanh toán lô (NK-B): danh sách khoản + khay sửa — con của Chi tiết lô.
  static const pay = 'import.lot.pay';
  static const payPath = 'pay';

  /// Sửa / thêm một khoản (artifact nk-pay-line: màn đẩy) — con của Thanh
  /// toán lô. `:cid` = `new` cho khoản mới; query `name`, `yen=1`, `cat`,
  /// `refund=1` điền sẵn (dòng mẫu, "Thanh toán ngoài · lần N").
  static const payLine = 'import.lot.pay.line';
  static const payLinePath = 'cost/:cid';
  static const newCost = 'new';

  /// Lịch sử lô (artifact nk-history) — con của Chi tiết lô.
  static const history = 'import.lot.history';
  static const historyPath = 'history';

  /// Nhập kho (artifact nk-receive, NK-3) — con của Chi tiết lô.
  static const receive = 'import.lot.receive';
  static const receivePath = 'receive';

  /// Tệp đính kèm của lô (artifact nk-lot-files) — con của Chi tiết lô.
  static const lotFiles = 'import.lot.files';
  static const lotFilesPath = 'files';

  /// Biên bản kiểm đếm / Danh sách gốc (artifact nk-print) — con của Chi tiết
  /// lô. `?mode=list` mở Danh sách gốc.
  static const lotPrint = 'import.lot.print';
  static const lotPrintPath = 'print';

  /// Tờ khai hải quan của lô (artifact nk-customs-form, NK-7) — con của Chi
  /// tiết lô (dòng "Tờ khai hải quan").
  static const lotCustoms = 'import.lot.customs';
  static const lotCustomsPath = 'customs';

  /// Cây con Chi tiết lô dưới Lô hàng (`/import/lots/:lotId/…`): cùng màn,
  /// cùng đường dẫn con với nhánh Theo dõi; tên khác để không trùng. Màn đẩy
  /// màn con theo ĐƯỜNG DẪN TƯƠNG ĐỐI (`nkPushSub`) nên đứng ở tab nào thì
  /// giữ tab đó (bản sao tab `/a/import/lots` cũng vậy).
  static const lotsBranch = 'import.lots.';

  /// Lô hàng của Nhập khẩu (artifact nk-lots · nk-filter): cùng màn danh sách
  /// với Lô hàng của Kho (`KhoLotsView`), chạm lô mở Chi tiết lô.
  static const lots = 'import.lots';
  static const lotsPath = '/import/lots';

  /// Lô hàng mới / Sửa chi tiết lô (artifact nk-lot-new · nk-lot-del): route
  /// RIÊNG ở gốc (không lồng dưới [lotsPath]) — đẩy lên trên khung tab.
  static const lotNew = 'import.lot.new';
  static const lotNewPath = '/import/lots/new';

  /// Query của [lotNewPath]: id NCC điền sẵn ("Tạo đơn mua từ …", NK-4).
  static const lotNewSupplier = 'supplier';

  static const lotEdit = 'import.lot.edit';
  static const lotEditPath = '/import/lots/:lotId/edit';

  /// Hàng của lô (artifact nk-lot-items): sửa cây + hàng mới, lưu
  /// `PUT /kho/lots/{id}` với `items` + `news`.
  static const lotItems = 'import.lot.items';
  static const lotItemsPath = '/import/lots/:lotId/items';

  /// Nhà cung cấp của Nhập khẩu (artifact nk-suppliers, NK-4): cùng màn với
  /// Nhà cung cấp của Kho (`SuppliersPage`); hồ sơ NCC và Chi tiết lô mở NGAY
  /// dưới nhánh này nên thanh tab giữ "NCC".
  static const suppliers = 'import.suppliers';
  static const suppliersPath = '/import/suppliers';

  static const supplier = 'import.supplier';
  static const supplierPath = ':supplierId';

  /// Tiền tố tên cây Chi tiết lô dưới hồ sơ NCC (`import.suppliers.lot…`).
  static const suppliersBranch = 'import.suppliers.';

  /// Chi phí nhập hàng (artifact nk-costs, NK-5): một màn cho Nhập khẩu
  /// (`nk_costs`) và Kho (`kho_costs`) như web. Chi tiết lô / Thanh toán lô
  /// mở NGAY dưới nhánh này (`:lotId`, `:lotId/pay`) nên thanh tab giữ mục.
  static const costs = 'import.costs';
  static const costsPath = '/import/costs';

  /// Tiền tố tên cây Chi tiết lô dưới Chi phí nhập hàng.
  static const costsBranch = 'import.costs.';

  /// Khoản chia nhiều lô (artifact nk-splits) — con của Chi phí nhập hàng,
  /// khai TRƯỚC `:lotId` để `splits` không bị bắt làm mã lô.
  static const splits = 'import.costs.splits';
  static const splitsPath = 'splits';

  /// Chia / sửa một khoản chia nhiều lô (artifact nk-split): `:sid` = `new`
  /// cho khoản mới.
  static const split = 'import.costs.split';
  static const splitPath = ':sid';
  static const newSplit = 'new';

  /// Đại lý hải quan (artifact nk-fwd, NK-6): danh bạ, chạm mở hồ sơ NGAY
  /// dưới nhánh này (`:fwdId`) — thanh tab giữ "Đại lý". Chi tiết lô của
  /// đại lý mở dưới hồ sơ (`:fwdId/:lotId`).
  static const forwarders = 'import.forwarders';
  static const forwardersPath = '/import/forwarders';

  /// Hồ sơ đại lý (nk-fwd-info · nk-fwd-quotes · nk-fwd-detail): query
  /// [forwarderTab] chọn phân đoạn mở sẵn (`bills` = Bảng kê).
  static const forwarder = 'import.forwarder';
  static const forwarderPath = ':fwdId';
  static const forwarderTab = 'tab';

  /// Tiền tố tên cây Chi tiết lô dưới hồ sơ đại lý.
  static const forwardersBranch = 'import.forwarders.';

  /// Hải quan (artifact nk-customs, NK-7): tờ khai của từng lô từ chặng "Đã
  /// xuất cảng". Chạm lô mở Tờ khai NGAY dưới nhánh này (`:lotId`) — thanh
  /// tab giữ mục.
  static const customs = 'import.customs';
  static const customsPath = '/import/customs';

  static const customsForm = 'import.customs.form';
  static const customsFormPath = ':lotId';

  /// Quy trình nhập khẩu (artifact nk-process · nk-process-steps, NK-8):
  /// tiến độ từng lô + các bước. Chạm lô mở Chi tiết lô NGAY dưới nhánh này
  /// (`:lotId`) — thanh tab giữ mục.
  static const process = 'import.process';
  static const processPath = '/import/process';

  /// Tiền tố tên cây Chi tiết lô dưới Quy trình.
  static const processBranch = 'import.process.';

  /// Sửa quy trình (artifact nk-process-edit · nk-step-edit · nk-proc-reset,
  /// `nk.settings`): route RIÊNG ở gốc, khai TRƯỚC [processPath] để `edit`
  /// không bị bắt làm mã lô — đẩy lên trên khung tab.
  static const processEdit = 'import.process.edit';
  static const processEditPath = '/import/process/edit';

  /// Vận chuyển (artifact nk-shipping · nk-ship-lots, NK-9): so sánh công ty
  /// + chi phí từng lô (chạm lô xem 5 nhóm phí ngay trên màn).
  static const shipping = 'import.shipping';
  static const shippingPath = '/import/shipping';

  /// Tiền tố tên cây Chi tiết lô dưới Vận chuyển (sheet nhóm phí › "Chi tiết
  /// lô").
  static const shippingBranch = 'import.shipping.';

  /// Tỉ giá yên (artifact nk-fx · nk-fx-pays, NK-9). Chạm một lần trả mở Chi
  /// tiết lô NGAY dưới nhánh này (`:lotId`) — thanh tab giữ mục.
  static const fx = 'import.fx';
  static const fxPath = '/import/fx';

  /// Tiền tố tên cây Chi tiết lô dưới Tỉ giá yên.
  static const fxBranch = 'import.fx.';

  /// Phân tích nhà cung cấp (artifact nk-supplier-report, NK-9). Chạm NCC mở
  /// hồ sơ NCC (NK-4) NGAY dưới nhánh này (`:supplierId`); lô của NCC mở dưới
  /// hồ sơ — thanh tab giữ mục.
  static const supplierReport = 'import.supplierReport';
  static const supplierReportPath = '/import/supplier-report';

  static const supplierReportSupplier = 'import.supplierReport.supplier';

  /// Tiền tố tên cây Chi tiết lô dưới hồ sơ NCC của Phân tích NCC.
  static const supplierReportBranch = 'import.supplierReport.';

  /// Đối tác (Bản Chính 14/12/2026): Nhà cung cấp · Đại lý hải quan. Hồ sơ
  /// NCC ở `:supplierId`, hồ sơ đại lý ở `fwd/:fwdId`.
  static const partners = 'import.partners';
  static const partnersPath = '/import/partners';
  static const partnerSupplier = 'import.partners.supplier';
  static const partnerFwdPath = 'fwd/:fwdId';
  static const partnerFwd = 'import.partners.fwd';
  static const partnersBranch = 'import.partners.';
  static const partnerFwdBranch = 'import.partners.fwd.';

  /// Báo cáo (Bản Chính): Phân tích NCC · Tỉ giá yên. Lô của một lần trả mở
  /// dưới `lots/:lotId`, hồ sơ NCC của Phân tích ở `:supplierId`.
  static const reports = 'import.reports';
  static const reportsPath = '/import/reports';
  static const reportsLotsPath = 'lots';
  static const reportsLots = 'import.reports.lots';
  static const reportsFxBranch = 'import.reports.fx.';
  static const reportSupplier = 'import.reports.supplier';
  static const reportsBranch = 'import.reports.';

  /// Đường hồ sơ đại lý [fid] (mở Bảng kê khi [bills]).
  static String forwarderLocation(String fid, {bool bills = false}) => Uri(
    path: '$forwardersPath/${Uri.encodeComponent(fid)}',
    queryParameters: bills ? const {forwarderTab: 'bills'} : null,
  ).toString();
}
