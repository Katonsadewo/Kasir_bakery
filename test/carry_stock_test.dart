import 'dart:convert';
import 'dart:math';

import 'package:excel_community/excel_community.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/time.dart';
import 'package:kasir_donat/data/export/report_excel.dart';
import 'package:kasir_donat/data/repositories/report_repository.dart';
import 'package:kasir_donat/domain/report_period.dart';

import 'helpers.dart';

void main() {
  late TestShop shop;

  setUp(() async {
    shop = await TestShop.open();
    shop.now = wib(1, 7);
  });
  tearDown(() => shop.db.close());

  Future<void> open() =>
      shop.shifts.openShift(user: shop.sari, openingCash: 0);
  Future<PeriodReport> report(int from, [int? to]) => shop.reports.period(
      actor: shop.owner,
      period: ReportPeriod(businessDateOf(wib(from, 12)),
          businessDateOf(wib(to ?? from, 12))));

  test('produksi 100, jual 36, dihitung 63, besok 63 + 50 = 113', () async {
    await open();
    await shop.produce({'Donat': 100});
    await shop.sell([
      shop.single('Topping Oreo', 30),
      shop.bundle('Paket 6 Klasik', {'Klasik Original': 6}),
    ]);
    shop.now = wib(1, 21);
    final closed = await shop.close({'Donat': 63});
    expect(closed.stock.map((c) => (c.name, c.expected, c.counted, c.difference)),
        [('Donat', 64, 63, -1)]);

    shop.now = wib(2, 7);
    await open();
    var donat = await shop.level('Donat');
    expect((donat.carried, donat.produced, donat.available), (63, 0, 63));
    await shop.produce({'Donat': 50});
    donat = await shop.level('Donat');
    expect((donat.carried, donat.produced, donat.available), (63, 50, 113));

    final days = (await report(1, 2)).stock;
    expect(
        days.map((s) => (s.opening, s.expected, s.counted, s.difference, s.closing)),
        [(0, 64, 63, -1, 63), (63, 113, null, null, 113)]);
  });

  test('beberapa hari tanpa jualan: sisanya tetap', () async {
    await shop.produce({'Donat': 12});
    shop.now = wib(6, 8);
    final donat = await shop.level('Donat');
    expect((donat.carried, donat.available), (12, 12));
    final quiet = (await report(4)).stock.single;
    expect((quiet.opening, quiet.closing), (12, 12));
    // Tidak menulis tanggal yang belum tiba.
    expect((await report(1, 31)).stock, hasLength(6));
    expect((await report(1, 31)).stockTotals.single.closing, 12);
  });

  test('dibuang: melebihi sisa ditolak, tercatat, terpisah dari koreksi',
      () async {
    await shop.produce({'Donat': 10, 'Bomboloni': 2});
    await shop.produce({'Donat': -1});
    shop.now = wib(2, 8);
    for (final (quantities, message) in [
      ({'Donat': 10}, 'sisa stok hanya 9'),
      ({'Donat': 1, 'Bomboloni': 3}, 'sisa stok hanya 2'),
      ({'Donat': -1}, 'lebih dari 0'),
      ({'Donat': 0}, 'Belum ada jumlah'),
      ({'Lain': 1}, 'Stok tidak ditemukan'),
    ]) {
      await expectLater(shop.discard(quantities), throwsApp(message));
    }
    expect((await shop.level('Donat')).available, 9);
    expect(await shop.audit('discard_stock'), isEmpty);

    await shop.discard({'Donat': 4, 'Bomboloni': 2});
    final donat = await shop.level('Donat');
    expect((donat.carried, donat.produced, donat.discarded, donat.available),
        (9, 0, 4, 5));
    expect((await shop.level('Bomboloni')).available, 0);
    final audit = (await shop.audit('discard_stock')).single;
    expect(audit.userId, shop.sari.id);
    expect(jsonDecode(audit.detail!),
        shop.counts({'Donat': 4, 'Bomboloni': 2}));
    final row = (await report(2)).stock.first;
    expect((row.opening, row.level.discarded, row.expected), (9, 4, 5));
  });

  test('shift lewat tengah malam: hitungan di tanggal tutup, void kemarin '
      'mengubah kedua hari', () async {
    shop.now = wib(1, 20);
    await open();
    await shop.produce({'Donat': 20});
    final id = await shop.sell([shop.single('Topping Oreo', 5)]);
    shop.now = wib(2, 0, 30);
    await shop.sell([shop.single('Topping Oreo', 2)]);
    expect((await report(2)).stock.single.opening, 15);
    await shop.voidSale(id);
    var days = (await report(1, 2)).stock;
    expect(days.map((s) => (s.opening, s.closing)), [(0, 20), (20, 18)]);
    final closed = await shop.close({'Donat': 17});
    expect(closed.stock.single.difference, -1);
    days = (await report(1, 2)).stock;
    expect(days.map((s) => (s.opening, s.counted, s.closing)),
        [(0, null, 20), (20, 17, 17)]);
    expect((await shop.level('Donat')).available, 17);
  });

  test('jam perangkat pernah salah: catatannya tetap dihitung', () async {
    shop.now = wib(25, 8);
    await shop.produce({'Donat': 5});
    shop.now = wib(2, 8);
    final donat = await shop.level('Donat');
    expect((donat.carried, donat.available), (5, 5));
    await expectLater(shop.produce({'Donat': -6}), throwsApp('hanya 5'));
  });

  test('acak: sisa kemarin selalu sama dengan sisa akhir hari sebelumnya',
      () async {
    final random = Random(7);
    await shop.addSaltbread();
    const flavorOf = {
      'Donat': 'Topping Oreo',
      'Bomboloni': 'Bomboloni Classic Vanila',
      'Saltbread Original': 'Saltbread Original',
    };
    final real = {for (final name in flavorOf.keys) name: 0};
    final fromOpenShift = <String, Map<String, int>>{};
    var isOpen = false;
    for (var day = 1; day <= 28; day++) {
      if (random.nextInt(4) == 0) continue; // toko tutup
      for (var step = 0; step < 6; step++) {
        shop.now = wib(day, 1 + step * 3, random.nextInt(60));
        final name = flavorOf.keys.elementAt(random.nextInt(3));
        final left = real[name]!;
        final qty = left == 0 ? 0 : 1 + random.nextInt(left);
        switch (random.nextInt(6)) {
          case 0 || 1:
            final made = 1 + random.nextInt(30);
            await shop.produce({name: made});
            real[name] = left + made;
          case 2 when qty > 0 && isOpen:
            fromOpenShift[await shop.sell([shop.single(flavorOf[name]!, qty)])] =
                {name: qty};
            real[name] = left - qty;
          case 3 when qty > 0:
            await shop.discard({name: qty});
            real[name] = left - qty;
          case 4 when fromOpenShift.isNotEmpty:
            final id = fromOpenShift.keys.first;
            await shop.voidSale(id);
            fromOpenShift.remove(id)!.forEach((name, qty) {
              real[name] = real[name]! + qty;
            });
          case 5 when !isOpen:
            await open();
            isOpen = true;
          case 5:
            final shift = (await shop.shifts.watchOpenShift().first)!.shift;
            final names = [
              for (final i in await shop.shifts.stockItemsToCount(shift.id))
                i.name,
            ];
            final counts = {
              for (final name in names)
                name: max(0, real[name]! + random.nextInt(5) - 2),
            };
            await shop.close(counts);
            real.addAll(counts);
            fromOpenShift.clear();
            isOpen = false;
        }
        for (final MapEntry(key: name, value: qty) in real.entries) {
          expect((await shop.level(name)).available, qty, reason: '$day $name');
        }
      }
    }

    final all = await report(1, 28);
    for (final name in flavorOf.keys) {
      final rows = all.stock.where((s) => s.name == name).toList();
      expect(rows.length, greaterThan(10));
      var closing = 0;
      for (final row in rows) {
        expect(row.opening, closing, reason: '$name ${row.businessDate}');
        closing = row.closing!;
        expect(closing, isNonNegative);
        // Laporan harian sama dengan baris di laporan periode.
        final day = (await shop.reports
                .daily(actor: shop.owner, businessDate: row.businessDate))
            .stock
            .firstWhere((s) => s.name == name);
        expect((day.opening, day.expected, day.counted, day.difference, day.closing),
            (row.opening, row.expected, row.counted, row.difference, row.closing));
      }
      expect(closing, real[name]);
      final total = all.stockTotals.firstWhere((t) => t.name == name);
      expect(
          total.opening! +
              total.produced -
              total.sold -
              total.discarded +
              (total.difference ?? 0),
          total.closing);
      expect(total.closing, real[name]);
    }

    // Excel memakai angka yang sama.
    final sheet =
        Excel.decodeBytes(buildReportExcel(all)).tables['Stok']!.rows.skip(1);
    final closing = <String, String?>{};
    for (final row in sheet) {
      String? cell(int i) => row[i]?.value?.toString();
      expect(cell(2), closing[cell(1)] ?? '0');
      closing[cell(1)!] = cell(9);
    }
  });
}
