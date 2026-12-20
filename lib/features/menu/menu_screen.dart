import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/load_error.dart';
import '../../data/providers.dart';
import '../../data/repositories/auth_repository.dart';
import 'bundle_prices_tab.dart';
import 'singles_menu_tab.dart';

/// Semua menu dan harganya, termasuk yang berhenti dijual. Hanya owner yang
/// mendapat tombol untuk mengubah.
class MenuScreen extends ConsumerWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = ref.watch(sessionProvider)?.isOwner ?? false;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Menu dan harga'),
          bottom: const TabBar(
              tabs: [Tab(text: 'Satuan'), Tab(text: 'Paket')]),
        ),
        body: ref.watch(fullMenuProvider).when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => LoadError(
                  error: e, onRetry: () => ref.invalidate(fullMenuProvider)),
              data: (menu) => TabBarView(
                children: [
                  SinglesMenuTab(menu: menu, canEdit: canEdit),
                  BundlePricesTab(menu: menu, canEdit: canEdit),
                ],
              ),
            ),
      ),
    );
  }
}
