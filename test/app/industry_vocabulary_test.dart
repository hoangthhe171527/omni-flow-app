import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/apps/app_manifest.dart';
import 'package:omni_app/core/domain/industry_vocabulary.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Gói ngành Đợt 1 (`omni-flow-docs/api/da-nganh/00-KE-HOACH.md`): chữ "cây",
/// "tân trang" đến từ `GET /apps` theo công ty; API cũ / thiếu khoá → chữ của
/// gói `piano`, tức y như trước. Đổi công ty / đăng xuất → về `piano` ngay,
/// không mang từ của công ty này sang công ty khác.
void main() {
  tearDown(Vocab.reset);

  const chung = {
    'pack': 'chung',
    'vocabulary': {
      'unit': 'chiếc',
      'unit_cap': 'Chiếc',
      'refurb': 'xử lý',
      'refurb_cap': 'Xử lý',
      'warehouse': 'kho hàng',
    },
    'future_key': 1,
  };

  group('đọc khối industry của bản khai báo', () {
    test('không có industry (API cũ) → chữ piano, y như trước', () {
      final m = AppManifest.fromJson({'shell': true, 'apps': []});
      expect(m.vocabulary, IndustryVocabulary.piano);
      expect(m.vocabulary.pack, 'piano');
      expect(
        [
          m.vocabulary.unit,
          m.vocabulary.unitCap,
          m.vocabulary.refurb,
          m.vocabulary.refurbCap,
        ],
        ['cây', 'Cây', 'tân trang', 'Tân trang'],
      );
      expect(
        AppManifest.fromJson({'shell': true, 'industry': null}).vocabulary,
        IndustryVocabulary.piano,
      );
    });

    test('industry piano của API → bằng gói piano mặc định', () {
      final m = AppManifest.fromJson({
        'shell': true,
        'industry': {
          'pack': 'piano',
          'vocabulary': {
            'unit': 'cây',
            'unit_cap': 'Cây',
            'refurb': 'tân trang',
            'refurb_cap': 'Tân trang',
          },
        },
      });
      expect(m.vocabulary, IndustryVocabulary.piano);
    });

    test('gói chung: đọc đủ từ, giữ khoá lạ', () {
      final v = AppManifest.fromJson({
        'shell': true,
        'industry': chung,
      }).vocabulary;
      expect(v.pack, 'chung');
      expect(v.unit, 'chiếc');
      expect(v.unitCap, 'Chiếc');
      expect(v.refurb, 'xử lý');
      expect(v.refurbCap, 'Xử lý');
      expect(v['warehouse'], 'kho hàng');
      expect(v['chưa_có'], isNull);
      expect(v.raw['future_key'], 1);
    });

    test('thiếu khoá hoặc chuỗi rỗng → từ piano của khoá đó', () {
      final v = IndustryVocabulary.fromJson({
        'pack': 'x',
        'vocabulary': {'unit': 'chiếc', 'unit_cap': '  ', 'refurb': 3},
      });
      expect(v.unit, 'chiếc');
      expect(v.unitCap, 'Cây');
      expect(v.refurb, 'tân trang');
      expect(v.refurbCap, 'Tân trang');
    });
  });

  group('Vocab theo công ty đang chọn', () {
    final sessionState = StateProvider<Session>((_) => _session('t1'));
    final manifests = <String, AppManifest>{
      't1': AppManifest.fromJson({
        'shell': true,
        'industry': chung,
      }, tenantId: 't1'),
      't2': AppManifest.fromJson({'shell': true}, tenantId: 't2'),
    };

    ProviderContainer container() => ProviderContainer(
      overrides: [
        sessionProvider.overrideWith((ref) => ref.watch(sessionState)),
        appManifestProvider.overrideWith((ref) async {
          final id = ref.watch(sessionProvider).tenant?.id;
          return id == null ? null : manifests[id];
        }),
      ],
    );

    testWidgets('gói chung → chiếc; đổi công ty / đăng xuất → về piano', (
      tester,
    ) async {
      final c = container();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const _Host()),
      );
      await c.read(appManifestProvider.future);
      await tester.pump();
      await tester.pump();

      expect(Vocab.unit, 'chiếc');
      expect(Vocab.refurbCap, 'Xử lý');
      // Màn đang mở dựng lại theo từ mới.
      expect(find.text('Thêm chiếc · Xử lý'), findsOneWidget);

      // Đổi sang công ty không gửi industry → piano.
      c.read(sessionState.notifier).state = _session('t2');
      await tester.pump();
      expect(Vocab.unit, 'cây');
      await c.read(appManifestProvider.future);
      await tester.pump();
      await tester.pump();
      expect(Vocab.unit, 'cây');
      expect(find.text('Thêm cây · Tân trang'), findsOneWidget);

      // Về công ty gói chung rồi đăng xuất → piano.
      c.read(sessionState.notifier).state = _session('t1');
      await c.read(appManifestProvider.future);
      await tester.pump();
      await tester.pump();
      expect(Vocab.unit, 'chiếc');
      c.read(sessionState.notifier).state = const Session.unauthenticated();
      await tester.pump();
      await tester.pump();
      expect(Vocab.unit, 'cây');
      expect(find.text('Thêm cây · Tân trang'), findsOneWidget);
    });

    test('bản khai báo còn của công ty trước → piano', () async {
      final c = ProviderContainer(
        overrides: [
          sessionProvider.overrideWithValue(_session('t2')),
          appManifestProvider.overrideWith((ref) async => manifests['t1']),
        ],
      );
      addTearDown(c.dispose);
      await c.read(appManifestProvider.future);
      expect(c.read(industryVocabularyProvider), IndustryVocabulary.piano);
    });

    test('Vocab.reset → piano', () {
      Vocab.current = manifests['t1']!.vocabulary;
      expect(Vocab.unit, 'chiếc');
      Vocab.reset();
      expect(Vocab.unit, 'cây');
      expect(Vocab.current, IndustryVocabulary.piano);
    });
  });
}

Session _session(String tenantId) => Session(
  status: SessionStatus.authenticated,
  user: const SessionUser(id: 'u1', fullName: 'Lan', email: 'lan@a.vn'),
  tenant: SessionTenant(id: tenantId, name: 'Công ty $tenantId'),
  features: const {appShellFeature: true},
  apiCapabilities: const {appsManifestCapability},
);

/// Màn giả: chuỗi giao diện đọc Vocab như mọi widget sau codemod.
class _Host extends ConsumerStatefulWidget {
  const _Host();

  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> {
  late final ProviderSubscription<IndustryVocabulary> _sub;

  @override
  void initState() {
    super.initState();
    _sub = listenIndustryVocabulary(ref);
  }

  @override
  void dispose() {
    _sub.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Text('Thêm ${Vocab.unit} · ${Vocab.refurbCap}'),
  );
}
