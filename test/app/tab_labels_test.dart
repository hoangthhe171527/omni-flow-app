import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/app/shell/tab_icons.dart';
import 'package:omni_app/bootstrap.dart';
import 'package:omni_app/modules/chat/chat.dart';
import 'package:omni_app/modules/chat/chat_module.dart';

/// Rà soát 12/11/2026: thanh menu Kho có ba cỡ chữ vì nhãn dài ("Nhà cung
/// cấp", "Hàng sắp về") bị FittedBox thu nhỏ. Thanh tab nay không thu nhỏ chữ
/// nữa — mọi nhãn tab phải vừa ô, tức ≤ [maxTabLabelLength] ký tự.
void main() {
  test('mọi mục điều hướng có nhãn tab ≤ $maxTabLabelLength ký tự', () {
    final tooLong = <String>[
      for (final module in appModules)
        for (final entry in module.navEntries())
          if (tabLabelOf(entry).length > maxTabLabelLength)
            '${entry.routeName}: "${tabLabelOf(entry)}"',
      // Mục chỉ có trên web không lên thanh tab: nhãn dài được.
      for (final spec in appItemSpecs.values)
        if (spec.webPath == null &&
            (tabLabels[spec.routeName] ?? spec.label ?? '').length >
                maxTabLabelLength)
          '${spec.routeName}: "${tabLabels[spec.routeName] ?? spec.label}"',
    ];
    expect(
      tooLong,
      isEmpty,
      reason: 'Thêm nhãn ngắn vào `tabLabels` (app_shell_layout.dart).',
    );
  });

  test('Kho dùng nhãn ngắn đã duyệt', () {
    expect(tabLabels['kho.lots'], 'Lô hàng');
    expect(tabLabels['kho.out'], 'Đã giao');
    expect(tabLabels['kho.suppliers'], 'NCC');
  });

  test('Nhắn tin: một tên "Nhắn tin" trên tab, icon Phosphor Chats', () {
    final entry = const ChatModule().navEntries().single;
    expect(tabLabelOf(entry), 'Nhắn tin');
    expect(appItemSpecs['chat']?.routeName, ChatRoutes.list);
    expect(appItemSpecs['chat']?.capabilities, ['chat']);
    expect(tabIcons[ChatRoutes.list], OmniFillIcons.chats);
    expect(tabIconsLine[ChatRoutes.list], OmniLineIcons.chats);
    expect(OmniFillIcons.chats.codePoint, 0xe17c);
  });
}
