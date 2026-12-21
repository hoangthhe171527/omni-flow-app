/// Tên và đường dẫn route của Kho hàng — file hằng số, không import gì, để
/// module khác (và shell) lấy tên route mà không kéo theo cả module.
abstract final class InventoryRoutes {
  // Kho mới (`/kho/*` — rà soát Kho/NK/Bán hàng 01/12/2026). Kho cũ
  // (`/inventory/*`) gỡ ngày 03/12/2026: mọi màn Kho là các màn này.
  static const khoStock = 'kho.stock';
  static const khoStockPath = '/kho/stock';

  /// Tra cứu tồn kho từ Bán hàng (chế độ chỉ xem + Thêm vào đơn, ẩn giá vốn / sửa Kho).
  static const salesStock = 'sales.stock';
  static const salesStockPath = '/sales/stock';

  /// Tồn kho chỉ cây của một lô (lối "Xem cây của lô trong Tồn kho" của Nhập
  /// khẩu) — màn đẩy lên trên, cùng màn Tồn kho với `?lot=` sẵn. Đường
  /// `/kho/stock?lot=<id>` của tab Tồn kho cũng nhận.
  static const khoStockLot = 'kho.stock.lot';
  static const khoStockLotPath = '/kho/stock/lot/:lotId';

  /// Quét / gõ serial tìm cây (artifact kho-scan).
  static const khoStockScan = 'kho.stock.scan';
  static const khoStockScanPath = '/kho/stock/scan';

  /// Hàng mới (web `/kho/new-goods`): danh sách mã theo số lượng.
  static const khoNewGoods = 'kho.newGoods';
  static const khoNewGoodsPath = '/kho/new-goods';

  /// Một model hàng mới (KHO-3, artifact kho-ng-item) — con của
  /// [khoNewGoodsPath], mở theo đường dẫn tương đối nên thanh tab giữ mục.
  static const khoNewGoodsItem = 'kho.newGoods.item';
  static const khoNewGoodsItemPath = ':itemId';

  /// Thẻ kho của một model hàng mới (artifact kho-card-ledger) — con của
  /// [khoNewGoodsItemPath].
  static const khoNewGoodsCard = 'kho.newGoods.card';
  static const khoNewGoodsCardPath = 'card';

  /// Danh mục hàng (KHO-3, web `/kho/catalog`).
  static const khoCatalog = 'kho.catalog';
  static const khoCatalogPath = '/kho/catalog';

  /// Loại hàng (artifact kho-catalog-kinds) — con của [khoCatalogPath].
  static const khoCatalogKinds = 'kho.catalog.kinds';
  static const khoCatalogKindsPath = 'kinds';

  /// Nhập tồn từ Excel (KHO-4, artifact kho-import*; web `/kho/stock/import`)
  /// — lối từ ⋯ của Tồn kho, màn đẩy toàn màn.
  static const khoStockImport = 'kho.stock.import';
  static const khoStockImportPath = '/kho/stock/import';

  /// Nhập kho (KHO-4, web `/kho/in`): sổ mọi lần nhập + khay "Nhập hàng".
  static const khoIn = 'kho.in';
  static const khoInPath = '/kho/in';

  /// Chi tiết phiếu mua mở từ sổ Nhập kho — con của [khoInPath] (giữ tab).
  static const khoInPurchase = 'kho.in.purchase';
  static const khoInPurchasePath = 'p/:purchaseId';

  /// Mua trong nước (KHO-4, web `/kho/purchases`).
  static const khoPurchases = 'kho.purchases';
  static const khoPurchasesPath = '/kho/purchases';

  /// Chi tiết phiếu mua — con của [khoPurchasesPath] (giữ tab).
  static const khoPurchase = 'kho.purchase';
  static const khoPurchasePath = ':purchaseId';

  /// Giấy mua bán của phiếu thu mua — con của chi tiết phiếu.
  static const khoPurchasePaperPath = 'paper';

  static const khoUnit = 'kho.unit';
  static const khoUnitPath = '/kho/units/:unitId';

  static const khoCounts = 'kho.counts';
  static const khoCountsPath = '/kho/counts';

  /// Một phiếu kiểm kê (KHO-5) — con của [khoCountsPath], mở tương đối nên
  /// thanh tab giữ mục Kiểm kê.
  static const khoCount = 'kho.count';
  static const khoCountPath = ':countId';

  /// Phiếu kho (Bản Chính 6E, web `/kho/docs`): mọi phiếu trừ kiểm kê; sáu sổ
  /// (Nhập, Mua, Chuyển, Điều chỉnh, Đã giao, Khách trả) là thẻ của nó.
  static const khoDocs = 'kho.docs';
  static const khoDocsPath = '/kho/docs';

  /// Chuyển kho (KHO-5, web `/kho/moves`): danh sách phiếu CK + lập phiếu.
  static const khoMoves = 'kho.moves';
  static const khoMovesPath = '/kho/moves';

  // Lô hàng (Nhập khẩu trên app — câu 25): thay Hàng sắp về.
  static const khoLots = 'kho.lots';
  static const khoLotsPath = '/kho/lots';

  static const khoLot = 'kho.lot';
  static const khoLotPath = '/kho/lots/:lotId';

  /// Trang con của mục lục lô: `info` · `units` · `news` · `costs` · `presale`.
  static const khoLotPart = 'kho.lot.part';
  static const khoLotPartPath = '/kho/lots/:lotId/:part';

  /// Tạo đơn (Bản Chính đợt 4): đơn đang soạn, web và app dùng chung.
  /// `?customer=` chọn sẵn khách, `?opportunity=` gắn cơ hội.
  static const createOrder = 'orders.create';
  static const createOrderPath = '/orders/create';

  /// Quyền phải có đủ để mở Tạo đơn (giữ hàng + ghi đơn).
  static const createOrderNeeds = ['inventory.reserve', 'orders.write'];

  // Báo cáo trên app: Tồn lâu + Thẻ kho đủ của một cây (Đợt 5); KHO-7 thêm
  // Nhập–xuất–tồn, Thẻ kho (báo cáo), Luồng hàng như web.
  static const khoAged = 'kho.aged';
  static const khoAgedPath = '/kho/aged';

  static const khoUnitCard = 'kho.unit.card';
  static const khoUnitCardPath = '/kho/units/:unitId/card';

  /// Nhập–xuất–tồn (KHO-7, web `/kho/reports/nxt`).
  static const khoNxt = 'kho.nxt';
  static const khoNxtPath = '/kho/reports/nxt';

  /// Phiếu của một ô NXT (artifact kho-nxt-docs) — con của [khoNxtPath], mở
  /// tương đối nên thanh tab giữ mục. Tham số ô nằm trong `?…`.
  static const khoNxtDocs = 'kho.nxt.docs';
  static const khoNxtDocsPath = 'docs';

  /// Thẻ kho (KHO-7, web `/kho/reports/card`): `?unit=<id>` hoặc
  /// `?item=<id>` mở sẵn một cây / mã; trống thì hỏi chọn.
  static const khoCard = 'kho.card';
  static const khoCardPath = '/kho/reports/card';

  /// Luồng hàng (KHO-7, web `/kho/reports/flow`).
  static const khoFlow = 'kho.flow';
  static const khoFlowPath = '/kho/reports/flow';

  /// Danh sách kho (KHO-7, web `/kho/warehouses`); ghi cần `kho.settings`.
  static const khoWarehouses = 'kho.warehouses';
  static const khoWarehousesPath = '/kho/warehouses';

  /// Cài đặt Kho (web `/kho/settings`, quyền `kho.settings`).
  static const khoSettings = 'kho.settings';
  static const khoSettingsPath = '/kho/settings';

  /// Hàng đã giao (phiếu xuất XK — web `/kho/out`).
  static const khoOut = 'kho.out';
  static const khoOutPath = '/kho/out';

  /// Khách trả hàng (KHO-6, web `/kho/returns`): phiếu TH + nhận hàng trả.
  static const khoReturns = 'kho.returns';
  static const khoReturnsPath = '/kho/returns';

  /// Xuất hóa đơn VAT (KHO-6, web `/kho/vat`): `kho.cost` + `kho.invoices`.
  static const khoVat = 'kho.vat';
  static const khoVatPath = '/kho/vat';

  /// Phiếu điều chỉnh (Đợt 3a KH-16): danh sách + chi tiết (Duyệt / Từ chối).
  static const khoAdjust = 'kho.adjust';
  static const khoAdjustPath = '/kho/adjustments';

  /// Một phiếu điều chỉnh — con của [khoAdjustPath] (KHO-5: giữ tab).
  static const khoAdjustDoc = 'kho.adjust.doc';
  static const khoAdjustDocPath = ':docId';

  /// Nhà cung cấp (`/kho/suppliers`) — thay sổ cũ `/inventory/suppliers`.
  static const khoSuppliers = 'kho.suppliers';
  static const khoSuppliersPath = '/kho/suppliers';

  /// Hồ sơ NCC — con của [khoSuppliersPath] (`/kho/suppliers/:supplierId`,
  /// bản sao tab `/a/kho/suppliers/:supplierId`): mở theo đường dẫn tương đối
  /// nên thanh tab giữ mục. `?newLot=1` mở ngay form lô của NCC.
  static const khoSupplier = 'kho.supplier';
  static const khoSupplierPath = ':supplierId';

  /// Đường dẫn màn Kho cũ (gỡ 03/12/2026) → màn Kho mới tương ứng: liên kết
  /// cũ không chết. Id lô / NCC của sổ cũ không có ở Kho mới nên màn chi tiết
  /// cũ về danh sách. Kiểm kê cũ về Kiểm kê, Đang giữ về Tồn kho (phân đoạn
  /// Đã giữ), Danh mục hàng về Danh mục hàng (KHO-3).
  static const legacyRedirects = <String, String>{
    '/inventory/stock': khoStockPath,
    '/inventory/lots': khoLotsPath,
    '/inventory/lots/:lotId': khoLotsPath,
    '/inventory/lots/:lotId/receive': khoLotsPath,
    '/inventory/suppliers': khoSuppliersPath,
    '/inventory/suppliers/:supplierId': khoSuppliersPath,
    '/inventory/catalog': khoCatalogPath,
    '/inventory/reservations': khoStockPath,
    '/inventory/counts': khoCountsPath,
    '/inventory/delivered': khoOutPath,
  };
}
