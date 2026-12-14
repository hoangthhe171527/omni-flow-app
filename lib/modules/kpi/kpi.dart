/// Mặt công khai của KPI dùng chung cho module khác (Tổng quan, Dòng việc).
/// Không xuất lớp module (xem `module_public_surface_test.dart`).
library;

export 'application/kpi_providers.dart'
    show
        boardKpiOnProvider,
        boardKpiProvider,
        kpiAccessProvider,
        kpiMyProvider,
        kpiOverviewProvider,
        kpiThisMonthProvider;
export 'domain/board_kpi.dart' show BoardKpi, BoardUnit;
export 'domain/kpi_models.dart'
    show KpiGoal, KpiItem, KpiMy, KpiOverview, KpiOverviewRow, KpiSubject;
export 'domain/kpi_permissions.dart' show KpiAccess;
export 'presentation/widgets/board_kpi_ui.dart'
    show BoardKpiBar, BoardKpiSheet, BoardKpiStage, showBoardKpiSheet;
export 'presentation/widgets/kpi_home_card.dart' show KpiHomeCard;
export 'presentation/widgets/kpi_ui.dart' show KpiMonthBar;
export 'presentation/workshop_kpi_section.dart' show WorkshopKpiSection;
export 'routes.dart';
