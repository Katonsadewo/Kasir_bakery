import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../data/providers.dart';
import '../stock/stock_screen.dart';
import 'bundle_tab.dart';
import 'cart_panel.dart';
import 'flavor_grid.dart';
import 'menu_groups.dart';

/// Mulai lebar ini menu dan keranjang tampil berdampingan.
const twoPaneWidth = 720.0;

class CashierScreen extends ConsumerWidget {
  const CashierScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menuState = ref.watch(menuProvider);
    final states = [
      menuState,
      ref.watch(todayStockProvider),
      ref.watch(cartProvider),
    ];
    final menu = menuState.valueOrNull;
    if (menu == null || states.any((s) => !s.hasValue)) {
      final error = states.map((s) => s.error).nonNulls.firstOrNull;
      return Scaffold(
        appBar: AppBar(title: const Text('Kasir')),
        body: Center(
          child: error == null
              ? const CircularProgressIndicator()
              : Text(messageOf(error)),
        ),
      );
    }

    final tabs = singlesTabsOf(menu.singles);
    // Scaffold sendiri supaya pesan tidak menutupi tombol Bayar.
    final menuPane = ScaffoldMessenger(
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: TabBarView(
          children: [
            for (final tab in tabs) FlavorGrid(tab: tab),
            BundleTab(menu: menu),
          ],
        ),
      ),
    );

    return DefaultTabController(
      length: tabs.length + 1,
      child: LayoutBuilder(builder: (context, constraints) {
        final twoPane = constraints.maxWidth >= twoPaneWidth;
        return Scaffold(
          // Isian hanya ada di dialog, jadi layar ini tidak perlu menyusut.
          resizeToAvoidBottomInset: false,
          appBar: AppBar(
            title: const Text('Kasir'),
            actions: [
              IconButton(
                tooltip: 'Stok hari ini',
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                        builder: (_) => const StockScreen())),
                icon: const Icon(Icons.inventory_2_outlined),
              ),
            ],
            bottom: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                for (final tab in tabs) Tab(text: tab.label),
                const Tab(text: 'Paket'),
              ],
            ),
          ),
          body: twoPane
              ? Row(
                  children: [
                    Expanded(child: menuPane),
                    const VerticalDivider(width: 1),
                    const SizedBox(width: 360, child: CartPanel()),
                  ],
                )
              : menuPane,
          bottomNavigationBar: twoPane ? null : const _CartBar(),
        );
      }),
    );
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
      showDragHandle: true,
      builder: (_) => const FractionallySizedBox(
          heightFactor: 0.9, child: CartPanel(isSheet: true)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pieces = ref.watch(cartProvider).valueOrNull?.pieces ?? 0;
    final overStock = ref.watch(overStockProvider).isNotEmpty;
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: SafeArea(
        minimum: const EdgeInsets.all(8),
        child: GestureDetector(
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) < 0) _openCart(context);
          },
          child: Row(
            children: [
              Expanded(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  title: Text('$pieces pcs'),
                  subtitle: Text(
                    overStock ? 'Melebihi stok' : 'Lihat pesanan',
                    style: overStock
                        ? TextStyle(color: theme.colorScheme.error)
                        : null,
                  ),
                  trailing: const Icon(Icons.keyboard_arrow_up),
                  onTap: () => _openCart(context),
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(child: PayButton()),
            ],
          ),
        ),
      ),
    );
  }
}
