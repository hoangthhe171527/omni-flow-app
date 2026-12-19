import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/domain/nk_lot_form.dart';
import 'package:omni_app/modules/import/domain/nk_lot_grid.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/inventory/inventory_domain.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

void main() {
  group('Accountant RBAC (finance.expenses)', () {
    test(
      'finance.expenses + kho.cost unlocks money, customsEdit, bills, files, lotFiles',
      () {
        const session = Session(
          status: SessionStatus.authenticated,
          policy: AccessPolicy({
            'kho.read',
            'kho.cost',
            'nk.read',
            'finance.expenses',
          }),
          features: {'nhap_khau': true},
          apiCapabilities: {'nhap_khau', 'nk.dot4'},
        );
        final container = ProviderContainer(
          overrides: [sessionProvider.overrideWithValue(session)],
        );
        addTearDown(container.dispose);

        final perms = container.read(nkPermsProvider);
        expect(perms.read, isTrue);
        expect(perms.write, isFalse);
        expect(perms.money, isTrue);
        expect(perms.customsEdit, isTrue);
        expect(perms.bills, isTrue);
        expect(perms.payEdit, isTrue);
        expect(perms.deposit, isTrue);
        expect(perms.files, isTrue);
        expect(perms.lotFiles, isTrue);
      },
    );
  });

  group('KhoLotFileType.customs', () {
    test('parses and labels customs document type', () {
      expect(KhoLotFileType.parse('customs'), KhoLotFileType.customs);
      expect(KhoLotFileType.customs.wire, 'customs');
      expect(KhoLotFileType.customs.longLabel, 'Tờ khai hải quan');
    });
  });

  group('nk_lot_grid zero-hardcode & Wave 1-2 fields', () {
    test('NkItemRow has null pedal by default (no hardcoded 3)', () {
      const row = NkItemRow(model: 'M-100');
      expect(row.pedal, isNull);
    });

    test('nkTemplateTable has zero piano hardcode and uses tenant kinds', () {
      final neutral = nkTemplateTable();
      final flat = neutral.expand((r) => r).map((v) => '$v').join(' ');
      expect(flat.toLowerCase(), isNot(contains('piano')));
      expect(flat.toLowerCase(), isNot(contains('yamaha')));
      expect(flat.toLowerCase(), isNot(contains('casio')));

      final custom = nkTemplateTable(
        kinds: const [
          KhoKind(id: 'k1', name: 'Máy nén khí', byQty: false),
          KhoKind(id: 'k2', name: 'Phụ tùng lọc', byQty: true),
        ],
      );
      expect(custom[1].first, 'Máy nén khí');
      expect(custom[2].first, 'Phụ tùng lọc');
    });

    test('NkNewsRow serializes cond and invoice_fx', () {
      const row = NkNewsRow(
        kindId: 'k2',
        model: 'Part-A',
        cond: 'cu',
        qty: 5,
        yen: 2000,
        invoiceYen: 1500,
      );
      final json = row.toJson('k2');
      expect(json['cond'], 'cu');
      expect(json['invoice_fx'], 1500);
    });

    test('nkLotBody includes invoice_date when set', () {
      const draft = NkLotDraft(
        code: 'LOT-01',
        supplierId: 's1',
        invoice: 'INV-1',
        invoiceDate: '2026-12-10',
      );
      final body = nkLotBody(
        draft,
        withItems: false,
        withInvoiceYen: false,
        unitKind: 'k1',
        qtyKind: 'k2',
      );
      expect(body['invoice_date'], '2026-12-10');
    });
  });

  group('NkLotsPageData & NkCost Wave 2 fields', () {
    test(
      'NkLotsPageData parses meta.summary.latest_received_lot and pagination',
      () {
        final page = NkLotsPageData.fromResponse(
          const [
            {
              'id': 'l1',
              'code': 'LOT-9',
              'stage': 'received',
              'invoice_date': '2026-12-01',
            },
          ],
          const {
            'total': 42,
            'page': 1,
            'per_page': 20,
            'last_page': 3,
            'summary': {
              'latest_received_lot': {
                'id': 'l1',
                'code': 'LOT-9',
                'received_at': '2026-12-15',
                'units': 18,
              },
            },
          },
        );
        expect(page.total, 42);
        expect(page.lastPage, 3);
        expect(page.lots.single.invoiceDate, '2026-12-01');
        expect(page.latestReceived?.code, 'LOT-9');
        expect(page.latestReceived?.receivedAt, '2026-12-15');
        expect(page.latestReceived?.units, 18);
      },
    );

    test('NkCost parses goods_kind invoice/outside', () {
      final inv = NkCost.fromJson(const {'cid': 'c1', 'goods_kind': 'invoice'});
      final out = NkCost.fromJson(const {'cid': 'c2', 'goods_kind': 'outside'});
      final none = NkCost.fromJson(const {'cid': 'c3', 'goods_kind': 'other'});
      expect(inv.goodsKind, 'invoice');
      expect(out.goodsKind, 'outside');
      expect(none.goodsKind, isNull);
    });
  });
}
