import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../data/providers.dart';

/// Daftar menu dan harga, hanya untuk dilihat.
class MenuPreviewScreen extends ConsumerWidget {
  const MenuPreviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = ref.watch(menuProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Menu dan harga')),
      body: menu.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal membaca database: $e')),
        data: (data) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Satuan', style: Theme.of(context).textTheme.titleLarge),
            for (final s in data.singles)
              ExpansionTile(
                title: Text(s.product.name),
                subtitle: Text(
                    '${formatRupiah(s.product.price)} / pcs · ${s.flavors.length} rasa'),
                children: [
                  for (final f in s.flavors) ListTile(dense: true, title: Text(f.name)),
                ],
              ),
            const SizedBox(height: 16),
            Text('Paket', style: Theme.of(context).textTheme.titleLarge),
            for (final b in data.bundles)
              ListTile(
                title: Text(b.product.name),
                subtitle: Text(b.items.map((i) => '${i.qty} ${i.name}').join(' + ')),
                trailing: Text(formatRupiah(b.product.price)),
              ),
          ],
        ),
      ),
    );
  }
}
