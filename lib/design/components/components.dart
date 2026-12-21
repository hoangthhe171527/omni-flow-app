/// Barrel for the shared UI vocabulary. A module imports this one file and gets
/// every primitive it is allowed to use; anything it needs beyond this belongs
/// either in the module itself or, if a second module needs it too, here.
library;

export 'brand_anchor.dart';
export 'omni_act_row.dart';
export 'omni_anchored_menu.dart';
export 'omni_app_bar.dart';
export 'omni_avatar.dart';
export 'omni_backdrop.dart';
export 'omni_barcode_scanner.dart';
export 'omni_brand.dart';
export 'omni_card.dart';
export 'omni_check.dart';
export 'omni_choice_tiles.dart';
export 'omni_collapsible_card.dart';
export 'omni_conversation_row.dart';
export 'omni_dashed_box.dart';
export 'omni_dashed_circle.dart';
export 'omni_day_picker.dart';
export 'omni_feedback.dart';
export 'omni_filter_sheet.dart';
export 'omni_glass.dart';
export 'omni_glossary.dart';
export 'omni_glossary_data.dart';
export 'omni_group.dart';
export 'omni_image_viewer.dart';
export 'omni_liquid_fab.dart';
export 'omni_message_actions.dart';
export 'omni_inline_rename.dart';
export 'omni_inputs.dart';
export 'omni_money_keypad.dart';
export 'omni_motion_widgets.dart';
export 'omni_orbit.dart';
export 'omni_page_layers.dart';
export 'omni_page_tabs.dart';
export 'omni_paste_image.dart';
export 'omni_print_page.dart';
export 'omni_status_chip.dart';
export 'omni_summary.dart';
export 'omni_swipe_actions.dart';
export 'omni_period.dart';
export 'omni_pill_filter.dart';
export 'omni_pills.dart';
export 'omni_progress_ring.dart';
export 'omni_row_actions.dart';
export 'omni_search.dart';
export 'omni_segmented.dart';
export 'omni_sheet_draft.dart';
export 'omni_splash.dart';
export 'omni_stat_grid.dart';
export 'omni_states.dart';
export 'omni_stepper.dart';
export 'omni_tabs.dart';
export 'omni_tinted_buttons.dart';
export 'omni_task_chip.dart';
export 'omni_top_bar.dart';

/// Lớp nền tảng đi kèm barrel này: module gọi showOmniConfirm mà không phải
/// biết iOS hay Android, và cũng không được phép biết — xem
/// test/architecture/platform_boundary_test.dart.
export '../platform/omni_dialogs.dart';
export '../platform/omni_performance.dart';
export 'omni_sliver_group.dart';
export 'omni_load_more.dart';
