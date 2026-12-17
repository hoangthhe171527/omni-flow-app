/// Bề mặt công khai của module Kho hàng.
///
/// Module khác chỉ import file này: tên route, quyền, và phần Đơn hàng mượn của
/// Kho (cây, chọn cây, bán từ cây, khung giao diện Kho). KHÔNG xuất lớp module
/// (xem `customers.dart`).
library;

export 'domain/inventory_permissions.dart';
export 'routes.dart';
// Phần Đơn hàng mượn của Kho (tách 29/11/2026). Kho phải giữ đủ các tên này
// hoặc sửa Đơn hàng cùng lúc.
export 'application/inventory_providers.dart'
    show
        inventoryPermsProvider,
        inventoryRevisionProvider,
        orderMoneyAccountsProvider,
        inventoryTodayProvider,
        watchInventoryUnits;
export 'domain/inventory_format.dart' show InventoryFormat;
export 'domain/inventory_models.dart' show MoneyAccount, UnitCondition;
// Lô, NCC, tệp và quyền Kho mà Nhập khẩu dùng (lô nằm ở `/kho/lots`) — đi
// qua đây thay vì import thẳng domain/ application/ của Kho.
export 'application/kho_providers.dart'
    show khoMoneyAccounts, khoMoneyAccountsProvider;
export 'domain/kho_files.dart' show KhoFile, KhoLotFileType, khoFilesOf;
export 'domain/kho_models.dart' show KhoMeta;
export 'presentation/widgets/inventory_ui.dart'
    show InvSkeleton, InvStepper, InvUi, showInvOptions;
// Đơn đặt trước (Bán hàng, Đợt 5): chặng lô + chữ số Kho.
export 'domain/kho_lot_models.dart'
    show
        KhoLot,
        KhoLotCost,
        KhoLotItem,
        KhoLotItemStatus,
        KhoLotStage,
        KhoLotTotals,
        KhoSupplier;
export 'presentation/widgets/kho_ui.dart' show KhoUi;
export 'presentation/widgets/money_keypad_sheet.dart' show showMoneyKeypad;
// Dòng khác (Tạo đơn 9): tấm Bán và trang đơn dùng chung sheet nhập.
export 'domain/sell_money.dart' show SellExtra;
export 'presentation/widgets/extra_line_sheet.dart'
    show showExtraLineSheet, SellExtraRemoved, extraLineSubtitle;
// Tệp kèm khoản lô của Nhập khẩu (NK-B): chọn, tải, mở, dòng tệp.
export 'presentation/widgets/kho_files_ui.dart'
    show KhoFileRow, openKhoFile, pickAndUploadKhoFile, showKhoFileSource;
export 'presentation/widgets/remove_from_order.dart'
    show confirmRemoveFromOrder;
// Đơn đang soạn (Bản Chính đợt 4): giỏ, chọn hàng, đặt trước theo lô.
export 'application/order_draft_sync.dart'
    show
        addToOpenOrder,
        buyerOf,
        draftBuyerProvider,
        draftInUse,
        orderDraftProvider;
export 'domain/presale.dart' show PresaleEntry, PresaleLot;
export 'domain/sell_item.dart' show quoteLineOf;
export 'presentation/create_order/open_create_order.dart' show openCreateOrder;
export 'presentation/create_order/pick_presale_sheet.dart'
    show showPickPresaleSheet;
export 'presentation/create_order/pick_stock_sheet.dart'
    show showPickStockSheet;
// Thu đàn cũ đổi mới ở trang đơn (KHO-4, web `TradeIn`): quyền + form.
export 'application/kho_inbound_providers.dart'
    show khoInboundPermsProvider, KhoInboundPerms;
export 'presentation/kho_purchase_forms.dart' show openKhoTradeIn;
// Lô hàng của Nhập khẩu (NK-2) = màn danh sách Lô hàng của Kho.
export 'presentation/kho_lots_page.dart' show KhoLotsView, KhoLotsAccess;
// Nhà cung cấp dùng chung Kho + Nhập khẩu (NK-4, web `suppliers-page.tsx`).
export 'presentation/suppliers_page.dart'
    show SuppliersPage, SupplierDetailPage, KhoSupplierOpenLot;
export 'domain/kho_suppliers.dart' show KhoAcctDraft, khoIncoterms;
