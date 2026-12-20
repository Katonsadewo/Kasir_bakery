import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/breakpoints.dart';
import '../../core/theme.dart';
import '../../core/time.dart';
import '../../core/widgets/app_header.dart';
import '../../data/providers.dart';
import '../stock/stock_screen.dart';
import 'bundle_tab.dart';
import 'cart_panel.dart';
import 'cashier_tabs.dart';
import 'flavor_grid.dart';
import 'stock_bar.dart';

class CashierScreen extends ConsumerWidget {
  const CashierScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menuState = ref.watch(menuProvider);
    final states = [
      menuState,
      ref.watch(todayStockProvider),
      ref.watch(soldOutFlavorsProvider),
      ref.watch(cartProvider),
    ];
    final menu = menuState.valueOrNull;
    if (menu == null || states.any((s) => !s.hasValue)) {
      final error = states.map((s) => s.error).nonNulls.firstOrNull;
      return Scaffold(
        appBar: const AppHeader(title: 'Kasir'),
        body: Center(
          child: error == null
              ? const CircularProgressIndicator()
              : Text(messageOf(error)),
        ),
      );
    }

    return _CashierBody(menu: menu);
  }
}

class _CashierBody extends ConsumerStatefulWidget {
  const _CashierBody({required this.menu});

  final MenuData menu;

  @override
  ConsumerState<_CashierBody> createState() => _CashierBodyState();
}

class _CashierBodyState extends ConsumerState<_CashierBody>
    with TickerProviderStateMixin {
  late List<String> _tabIds = _idsOf(widget.menu);
  late TabController _tabs = TabController(length: _tabIds.length, vsync: this);

  static List<String> _idsOf(MenuData menu) =>
      [for (final tab in menu.tabs) tab.id, 'paket'];

  /// Tab bisa bertambah, hilang, atau berpindah selagi layar terbuka. Yang
  /// sedang dilihat dicari lagi dengan idnya, bukan urutannya.
  @override
  void didUpdateWidget(_CashierBody old) {
    super.didUpdateWidget(old);
    final ids = _idsOf(widget.menu);
    if (listEquals(ids, _tabIds)) return;
    final index = ids.indexOf(_tabIds[_tabs.index]);
    _tabs.dispose();
    _tabs = TabController(
        length: ids.length, initialIndex: index < 0 ? 0 : index, vsync: this);
    _tabIds = ids;
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final menu = widget.menu;
    final isEmpty = menu.singles.isEmpty;
    // Scaffold sendiri supaya pesan tidak menutupi tombol Bayar.
    final menuPane = ScaffoldMessenger(
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Belum ada menu yang dijual. Owner bisa menambah atau '
                    'menjualnya lagi di Menu dan harga.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : TabBarView(
                controller: _tabs,
                children: [
                  for (final tab in menu.tabs)
                    FlavorGrid(key: ValueKey(tab.id), tab: tab),
                  BundleTab(key: const ValueKey('paket'), menu: menu),
                ],
              ),
      ),
    );

    return LayoutBuilder(builder: (context, constraints) {
      final twoPane = constraints.maxWidth >= twoPaneWidth;
      // HP rebah: kepala layar ditipiskan supaya menunya tetap terlihat.
      final compact = constraints.maxHeight < 480;
      final width =
          constraints.maxWidth - 32 - (twoPane ? _cartPaneWidth : 0);
      final menuSide = Scaffold(
        // Isian hanya ada di dialog, jadi layar ini tidak perlu menyusut.
        resizeToAvoidBottomInset: false,
        appBar: AppHeader(
          title: 'Kasir',
          subtitle: compact ? null : _shiftLabel(),
          actions: [
            Tooltip(
              message: 'Stok hari ini',
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                        builder: (_) => const StockScreen())),
                style: OutlinedButton.styleFrom(
                  shape: const StadiumBorder(),
                  side: const BorderSide(
                      color: AppColors.lineButton, width: 1.5),
                  textStyle: Theme.of(context).textTheme.labelMedium,
                ),
                child: const Text('Isi stok'),
              ),
            ),
            const SizedBox(width: 16),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StockBar(width: width, compact: compact),
            if (!isEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(
                    16, compact ? 4 : 12, 16, compact ? 0 : 4),
                child: CashierTabs(
                  labels: [for (final tab in menu.tabs) tab.label, 'Paket'],
                  controller: _tabs,
                  width: width,
                  compact: compact,
                ),
              ),
            Expanded(child: menuPane),
          ],
        ),
        bottomNavigationBar: twoPane ? null : const _CartBar(),
      );
      if (!twoPane) return menuSide;
      return Row(
        children: [
          Expanded(child: menuSide),
          Container(
            width: _cartPaneWidth,
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(
                  left: BorderSide(color: AppColors.line, width: 1.5)),
            ),
            child: const SafeArea(left: false, child: CartPanel()),
          ),
        ],
      );
    });
  }

  static const _cartPaneWidth = 384.0;

  /// "Sari, shift sejak 08.00"; null sesaat bila shiftnya belum terbaca.
  String? _shiftLabel() {
    final open = ref.watch(openShiftProvider).valueOrNull;
    if (open == null) return null;
    final openedAt = open.shift.openedAt;
    final isToday = businessDateOf(openedAt) == ref.watch(businessDateProvider);
    return '${open.user.name}, shift sejak '
        '${isToday ? formatTimeWib(openedAt) : formatDateTimeWib(openedAt)}';
  }
}

/// Bar bawah di HP: ketuk atau tarik ke atas untuk membuka keranjang.
class _CartBar extends ConsumerWidget {
  const _CartBar();

  void _openCart(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const FractionallySizedBox(
          heightFactor: 0.9, child: CartPanel(isSheet: true)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final pieces = ref.watch(cartProvider).valueOrNull?.pieces ?? 0;
    final hasProblem = ref.watch(cartProblemsProvider).isNotEmpty;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.line, width: 1.5)),
      ),
      child: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: GestureDetector(
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) < 0) _openCart(context);
          },
          child: SizedBox(
            height: 60,
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  flex: 2,
                  child: OutlinedButton(
                    onPressed: () => _openCart(context),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 60),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.centerLeft,
                      side: const BorderSide(
                          color: AppColors.lineButton, width: 1.5),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18)),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$pieces pcs', style: text.titleMedium),
                          Text(
                            hasProblem ? 'Cek pesanan dulu' : 'Lihat pesanan',
                            style: text.bodySmall?.copyWith(
                              color: hasProblem
                                  ? AppColors.error
                                  : AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Expanded(flex: 3, child: PayButton()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
