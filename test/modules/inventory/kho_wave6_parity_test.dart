import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/domain/industry_catalogs.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/modules/inventory/domain/kho_catalog.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_out.dart';
import 'package:omni_app/modules/inventory/domain/kho_stock.dart';
import 'package:omni_app/modules/inventory/domain/kho_stock_import.dart';
import 'package:omni_app/modules/inventory/domain/order_draft.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/kho_ui.dart';

void main() {
  group('DraftVat dynamic vat_mode (Wave 6 P0)', () {
    test(
      'preserves dynamic numeric and incl:<rate> modes without resetting to none',
      () {
        expect(DraftVat.parse('none'), DraftVat.none);
        expect(DraftVat.parse('8'), DraftVat.plus8);
        expect(DraftVat.parse('5').wire, '5');
        expect(DraftVat.parse('5').label, 'Cộng VAT 5%');
        expect(DraftVat.parse('10').wire, '10');
        expect(DraftVat.parse('0').wire, '0');
        expect(DraftVat.parse('incl'), DraftVat.incl);
        expect(DraftVat.parse('incl').isIncl, isTrue);
        expect(DraftVat.parse('incl').inclRatePct, 8);
        expect(DraftVat.parse('incl:10').wire, 'incl:10');
        expect(DraftVat.parse('incl:10').isIncl, isTrue);
        expect(DraftVat.parse('incl:10').inclRatePct, 10);
        expect(DraftVat.parse('custom'), DraftVat.custom);
        expect(DraftVat.parse('special_tax').wire, 'special_tax');
        expect(DraftVat.parse('special_tax').isNone, isFalse);
      },
    );

    test(
      'optionsFor builds tenant vat_rates list and keeps current selection',
      () {
        final opts = DraftVat.optionsFor([
          0,
          5,
          10,
        ], current: DraftVat.parse('incl:10'));
        expect(opts.map((v) => v.wire).toList(), [
          'none',
          '0',
          '5',
          '10',
          'incl',
          'incl:10',
          'custom',
        ]);
      },
    );
  });

  group('KhoInvoice not_required (Wave 6)', () {
    test(
      'parses and labels not_required and hides invoice fields when not_required',
      () {
        final inv = KhoUnitInvoice.fromJson({'status': 'not_required'});
        expect(inv.status, 'not_required');
        expect(inv.label, 'Không xuất');
        expect(
          khoInvoiceStatuses.any(
            (s) => s.$1 == 'not_required' && s.$2 == 'Không xuất',
          ),
          isTrue,
        );

        final draft = KhoInvoiceDraft.of(inv);
        expect(draft.on, isFalse);
        final body = khoInvoiceChanges(
          init: const KhoInvoiceDraft(status: 'none'),
          draft: draft,
          today: '2026-12-19',
          full: true,
        );
        expect(body, {'status': 'not_required'});
      },
    );
  });

  group('KhoWork 6 refurb states + synced IndustryCatalogs labels', () {
    test('recognizes ready (Chờ xác nhận) and maps warning tone', () {
      expect(KhoWork.of({'state': 'ready'}), KhoWork.ready);
      expect(KhoWork.of({'state': 'doing', 'ready': true}), KhoWork.ready);
      expect(
        KhoWork.of({
          'state': 'doing',
          'ep': {
            'mark': {'st': 'ready'},
            'done': false,
          },
        }),
        KhoWork.ready,
      );
      expect(KhoWork.ready.label, 'Chờ xác nhận');
      expect(KhoUi.workTone(KhoWork.ready), OmniTone.warning);
    });

    test('IndustryCatalogs.piano uses Đóng 2 đầu / Đóng toàn bộ', () {
      expect(IndustryCatalogs.piano.workRequestLabel('k2'), 'Đóng 2 đầu');
      expect(IndustryCatalogs.piano.workRequestLabel('kall'), 'Đóng toàn bộ');
    });
  });

  group('lockL lotIdentityLocked & neutral Excel templates', () {
    test(
      'distinguishes delivered identityLocked vs lot-sourced lotIdentityLocked',
      () {
        const lotUnit = KhoUnit(id: 'u1', lotId: 'l1', sale: KhoSale.available);
        const deliveredLot = KhoUnit(
          id: 'u2',
          lotId: 'l1',
          sale: KhoSale.delivered,
        );
        const manualUnit = KhoUnit(id: 'u3', sale: KhoSale.available);

        expect(lotUnit.identityLocked, isFalse);
        expect(lotUnit.lotIdentityLocked, isTrue);
        expect(deliveredLot.identityLocked, isTrue);
        expect(deliveredLot.lotIdentityLocked, isFalse);
        expect(manualUnit.identityLocked, isFalse);
        expect(manualUnit.lotIdentityLocked, isFalse);
      },
    );

    test('templates do not leak hardcoded piano brand/kind names', () {
      final catTable = khoCatalogTemplateTable();
      final catRow = catTable[1].join(' ');
      expect(catRow, isNot(contains('Piano')));
      expect(catRow, isNot(contains('Yamaha')));

      const tpl = KhoImportTemplate(
        columns: [
          KhoImportColumn(key: 'kind', label: 'Loại hàng', required: true),
          KhoImportColumn(key: 'brand', label: 'Hãng'),
        ],
      );
      final impRows = tpl.table().skip(1).expand((r) => r).join(' ');
      expect(impRows, isNot(contains('Piano')));
      expect(impRows, isNot(contains('Yamaha')));
      expect(impRows, isNot(contains('Casio')));
    });

    test('parses KhoUrgentUnit and server KhoStockGroup', () {
      final urgent = KhoUrgentUnit.fromJson({
        'id': 'u-9',
        'brand': 'Acme',
        'model': 'M1',
        'order_code': 'DH-0099',
        'days_left': 1,
      });
      expect(urgent.name, 'Acme M1');
      expect(urgent.orderCode, 'DH-0099');

      final grp = KhoStockGroup.fromServerJson({
        'kind_id': 'k1',
        'brand': 'Acme',
        'model': 'M1',
        'count': 5,
        'available': 3,
        'reserved': 2,
        'ready': 4,
        'avg_cost': 10000000,
        'max_days': 45,
      });
      expect(grp.units, 5);
      expect(grp.avgCost, 10000000);
      expect(grp.oldest, 45);

      // Payload live từ GET /kho/units/grouped (`total`, `total_cost`, `avg_days`).
      final liveGrp = KhoStockGroup.fromServerJson({
        'kind_id': 'k1',
        'brand': 'Acme',
        'model': 'M2',
        'total': 10,
        'available': 7,
        'reserved': 3,
        'total_cost': 250000000,
        'avg_days': 18,
      });
      expect(liveGrp.units, 10);
      expect(liveGrp.available, 7);
      expect(liveGrp.reserved, 3);
      expect(liveGrp.costSum, 250000000);
      expect(liveGrp.avgCost, 25000000);
      expect(liveGrp.oldest, 18);
    });
  });
}
