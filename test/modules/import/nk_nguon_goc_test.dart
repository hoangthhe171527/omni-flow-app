import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/domain/industry_vocabulary.dart';
import 'package:omni_app/modules/import/domain/nk_history.dart';
import 'package:omni_app/modules/import/domain/nk_lot_form.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/domain/nk_pay.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_suppliers.dart';

/// Nguồn gốc lô (API PR #294): lô / NCC từ Nhật giữ nguyên từng chữ; lô
/// không từ Nhật (`origin_jp == false`) bỏ chữ "Nhật" ở điều kiện giao, chặng
/// và dòng mẫu thanh toán; API cũ (thiếu `origin_jp`) như hôm nay.
void main() {
  tearDown(Vocab.reset);

  Map<String, dynamic> lotJson({Object? originJp, bool withKey = true}) => {
    'id': 'l1',
    'code': 'L1',
    'stage': 'departed',
    'inco': 'FOB',
    'fx_currency': 'CNY',
    'ship': {
      'log': [
        {'stage': 'departed', 'at': '2026-12-01'},
      ],
    },
    if (withKey) 'origin_jp': originJp,
  };

  const jpRows = [
    {'name': 'Phí nội địa Nhật (trucking)', 'yen': true, 'cat': 'truck'},
  ];
  const neutralRows = [
    {'name': 'Phí nội địa nước xuất (trucking)', 'yen': true, 'cat': 'truck'},
  ];
  final tplJson = <String, dynamic>{
    'rows': [
      {'name': 'Tiền hàng theo invoice', 'yen': true, 'cat': 'goods'},
      {'name': 'Thuế nhập khẩu', 'yen': false, 'cat': 'duty'},
    ],
    'inco_rows': {'EXW': jpRows, 'FOB': jpRows},
    'inco_rows_neutral': {'EXW': neutralRows, 'FOB': neutralRows},
    'insert_before': 'Thuế nhập khẩu',
  };

  group('khoOriginJp (API ImportRules::japanOrigin)', () {
    test('quốc gia NCC ghi Nhật → Nhật, bất kể ngoại tệ', () {
      for (final c in ['Nhật Bản', 'nhật', 'Japan', 'JP', ' nhat ban ', '日本']) {
        expect(
          khoOriginJp(country: c, currency: 'USD'),
          isTrue,
          reason: c,
        );
      }
    });

    test('quốc gia khác → không phải Nhật, kể cả mua bằng JPY', () {
      expect(khoOriginJp(country: 'Trung Quốc', currency: 'CNY'), isFalse);
      expect(khoOriginJp(country: 'Trung Quốc', currency: 'JPY'), isFalse);
    });

    test('NCC không ghi quốc gia → theo ngoại tệ (thiếu / JPY = Nhật)', () {
      expect(khoOriginJp(currency: 'JPY'), isTrue);
      expect(khoOriginJp(country: '', currency: null), isTrue);
      expect(khoOriginJp(country: ' ', currency: 'CNY'), isFalse);
      expect(khoOriginJp(currency: 'usd'), isFalse);
    });
  });

  group('nhãn điều kiện giao', () {
    test('lô / NCC Nhật và API cũ: đúng từng chữ như trước', () {
      expect(khoIncoLabel('FOB'), 'FOB · giao lên tàu ở cảng Nhật');
      expect(
        khoIncoLabel('FOB', originJp: true),
        'FOB · giao lên tàu ở cảng Nhật',
      );
      for (final e in khoIncoterms.entries) {
        expect(khoIncoLabel(e.key, originJp: true), e.value);
      }
    });

    test('lô không từ Nhật: FOB bỏ chữ "Nhật", mã khác giữ nguyên', () {
      expect(
        khoIncoLabel('FOB', originJp: false),
        'FOB · giao lên tàu ở cảng xuất',
      );
      expect(khoIncoLabel('CIF', originJp: false), khoIncoterms['CIF']);
      expect(khoIncoLabel('XYZ', originJp: false), isNull);
      expect(khoIncoLabel(null), isNull);
    });

    test(
      'form lô: theo quốc gia NCC, NCC trống quốc gia thì theo ngoại tệ',
      () {
        const cn = KhoSupplier(
          id: 'sp-cn',
          code: 'NCC9',
          name: 'NCC Quảng Châu',
          country: 'Trung Quốc',
          currency: 'CNY',
        );
        const jp = KhoSupplier(
          id: 'sp-jp',
          code: 'NCC1',
          name: 'Tokyo Gakki',
          country: 'Nhật Bản',
        );
        expect(
          nkIncoLabel('FOB', supplier: cn, currency: 'CNY'),
          'FOB · giao lên tàu ở cảng xuất',
        );
        expect(
          nkIncoLabel('FOB', supplier: jp, currency: 'JPY'),
          'FOB · giao lên tàu ở cảng Nhật',
        );
        expect(
          nkIncoLabel('FOB', currency: 'JPY'),
          'FOB · giao lên tàu ở cảng Nhật',
        );
        expect(
          nkIncoLabel('FOB', currency: 'USD'),
          'FOB · giao lên tàu ở cảng xuất',
        );
      },
    );

    test('khoNeutralOrigin như PHP strtr: cụm dài thắng, chữ khác nguyên', () {
      expect(khoNeutralOrigin('Đã xuất cảng Nhật'), 'Đã xuất cảng');
      expect(khoNeutralOrigin('Xuất cảng Nhật'), 'Xuất cảng');
      expect(
        khoNeutralOrigin('Hàng lên tàu tại cảng Nhật.'),
        'Hàng lên tàu tại cảng xuất.',
      );
      expect(
        khoNeutralOrigin('Phí nội địa Nhật (trucking)'),
        'Phí nội địa nước xuất (trucking)',
      );
      expect(khoNeutralOrigin('Cước biển quốc tế'), 'Cước biển quốc tế');
    });
  });

  group('chặng "Đã xuất cảng Nhật"', () {
    test('origin_jp true / thiếu: giữ chữ cũ', () {
      for (final j in [
        lotJson(originJp: true),
        lotJson(withKey: false),
        lotJson(originJp: 'false'), // không phải bool → coi như thiếu
      ]) {
        final lot = NkLot.fromJson(j);
        expect(lot.stageLabel, 'Đã xuất cảng Nhật');
        expect(NkStage.departed.labelFor(lot.originJp), 'Đã xuất cảng Nhật');
      }
      expect(NkLot.fromJson(lotJson(withKey: false)).originJp, isNull);
    });

    test('origin_jp false: chặng và lịch sử lô bỏ chữ "Nhật"', () {
      final lot = NkLot.fromJson(lotJson(originJp: false));
      expect(lot.originJp, isFalse);
      expect(lot.stageLabel, 'Đã xuất cảng');
      expect(NkStage.atPort.labelFor(false), 'Đã về cảng');
      final hist = nkLotHistory(lot, const []);
      expect(hist.map((h) => h.text), contains('Chuyển chặng: Đã xuất cảng'));
      expect(
        hist.map((h) => h.text),
        isNot(contains('Chuyển chặng: Đã xuất cảng Nhật')),
      );
    });

    test('gói gửi `long` có "Nhật": lô không từ Nhật vẫn bỏ', () {
      Vocab.current = IndustryVocabulary.fromJson({
        'pack': 'piano',
        'catalogs': {
          'import_stages': [
            {
              'key': 'departed',
              'label': 'Đã xuất cảng',
              'short': 'Xuất cảng',
              'long': 'Đã xuất cảng Nhật',
            },
          ],
        },
      });
      expect(NkStage.departed.labelFor(null), 'Đã xuất cảng Nhật');
      expect(NkStage.departed.labelFor(false), 'Đã xuất cảng');
    });
  });

  group('dòng mẫu thanh toán theo điều kiện giao', () {
    final tpl = NkPayTemplate.fromJson(tplJson);
    List<String> names(NkLot lot, NkPayTemplate t) =>
        buildPayRows(lot, t).map((r) => r.name).toList();

    test('lô Nhật / API cũ thiếu origin_jp: dòng inco_rows như cũ', () {
      for (final j in [lotJson(originJp: true), lotJson(withKey: false)]) {
        expect(names(NkLot.fromJson(j), tpl), [
          'Tiền hàng theo invoice',
          'Phí nội địa Nhật (trucking)',
          'Thuế nhập khẩu',
        ]);
      }
    });

    test('lô không từ Nhật: dòng inco_rows_neutral', () {
      expect(names(NkLot.fromJson(lotJson(originJp: false)), tpl), [
        'Tiền hàng theo invoice',
        'Phí nội địa nước xuất (trucking)',
        'Thuế nhập khẩu',
      ]);
    });

    test(
      'API cũ không gửi inco_rows_neutral: lô không từ Nhật dùng inco_rows',
      () {
        final old = NkPayTemplate.fromJson(
          {...tplJson}..remove('inco_rows_neutral'),
        );
        expect(old.incoRowsNeutral, isNull);
        expect(
          names(NkLot.fromJson(lotJson(originJp: false)), old),
          contains('Phí nội địa Nhật (trucking)'),
        );
      },
    );
  });

  group('NCC mới: quốc gia theo gói', () {
    test('gói piano (và API cũ): "Nhật Bản" như cũ', () {
      expect(khoSupplierDefaultCountry, 'Nhật Bản');
      expect(KhoSupplierDraft.fresh().country, 'Nhật Bản');
      expect(KhoSupplierDraft.fresh().body()['country'], 'Nhật Bản');
    });

    test('gói khác: để trống', () {
      Vocab.current = IndustryVocabulary.fromJson({'pack': 'chung'});
      expect(khoSupplierDefaultCountry, '');
      expect(KhoSupplierDraft.fresh().country, '');
      expect(KhoSupplierDraft.fresh().body()['country'], isNull);
    });
  });
}
