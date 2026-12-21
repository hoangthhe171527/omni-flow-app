import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:omni_app/design/components/components.dart';

void main() {
  test('omniGlossaryTerms has 5 categories and 37 unique terms', () {
    expect(omniGlossaryCategories, hasLength(5));
    expect(omniGlossaryTerms, hasLength(37));
    expect({for (final t in omniGlossaryTerms) t.id}, hasLength(37));
  });

  test('searchOmniGlossary supports accent-insensitive token search', () {
    expect(searchOmniGlossary('ky gui').any((t) => t.id == 'KG'), isTrue);
    expect(searchOmniGlossary('tra ncc').any((t) => t.id == 'RTV'), isTrue);
    expect(
      searchOmniGlossary('khoa so').any((t) => t.id == 'LOCK_MODE'),
      isTrue,
    );
    expect(searchOmniGlossary('cbm').any((t) => t.id == 'CBM'), isTrue);
    expect(searchOmniGlossary('ky gui', category: 'ban_hang'), isEmpty);
    expect(omniGlossaryByCode('kg')?.title, contains('Ký gửi'));
    expect(omniGlossaryByCode('UNKNOWN_XYZ'), isNull);
  });

  testWidgets('OmniTermTip opens term sheet and navigates to glossary sheet', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: const Scaffold(
          body: Center(child: OmniTermTip(code: 'KG')),
        ),
      ),
    );

    await tester.tap(find.byType(OmniTermTip));
    await tester.pumpAndSettle();

    expect(find.text('Ký gửi / Cho mượn'), findsOneWidget);
    expect(find.text('Mã: KG'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('glossary-open-all')));
    await tester.pumpAndSettle();

    expect(find.text('Từ điển thuật ngữ'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('glossary-search')),
      'tra ncc',
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('glossary-item-RTV')), findsOneWidget);
    expect(find.byKey(const ValueKey('glossary-item-KG')), findsNothing);
  });
}
