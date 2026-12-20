import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/navigation.dart';
import '../../core/widgets/bottom_action.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/info_card.dart';
import '../../data/providers.dart';
import '../../domain/cart.dart';

enum _Mode { production, correction }

/// Stok induk hari ini (tambah produksi atau koreksi salah ketik), dan tanda
/// habis per rasa.
class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key, this.firstProduction = false});

  /// Muncul setelah buka shift karena produksi hari ini masih kosong.
  final bool firstProduction;

  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  /// Isian per mode dan id stok induk. Disimpan di sini, dan terpisah per mode,
  /// supaya tidak hilang saat stok berubah dan tidak tertukar tandanya.
  final _inputs = {
    for (final mode in _Mode.values) mode: <String, TextEditingController>{},
  };
  _Mode _mode = _Mode.production;
  bool _busy = false;

  /// Id rasa yang tandanya sedang disimpan, supaya ketuk ganda diabaikan.
  final _marking = <String>{};

  @override
  void dispose() {
    for (final input in _inputs.values.expand((m) => m.values)) {
      input.dispose();
    }
    super.dispose();
  }

  TextEditingController _inputOf(String stockItemId) =>
      _inputs[_mode]!.putIfAbsent(stockItemId, TextEditingController.new);

  /// Jumlah yang diisi (lebih dari 0) untuk satu mode.
  Map<String, int> _filled(_Mode mode) => {
        for (final MapEntry(:key, :value) in _inputs[mode]!.entries)
          if ((int.tryParse(value.text) ?? 0) > 0) key: int.parse(value.text),
      };

  Future<void> _save() async {
    final actor = ref.read(sessionProvider);
    if (actor == null) return;
    final mode = _mode;
    final sign = mode == _Mode.correction ? -1 : 1;
    setState(() => _busy = true);
    try {
      await ref.read(stockRepositoryProvider).addProduction(
            actor: actor,
            changes: _filled(mode).map((id, qty) => MapEntry(id, sign * qty)),
          );
      if (!mounted) return;
      for (final input in _inputs[mode]!.values) {
        input.clear();
      }
      showMessage(
          context,
          mode == _Mode.correction
              ? 'Koreksi tersimpan.'
              : 'Produksi tersimpan.');
      if (widget.firstProduction) {
        popIfCurrent(context);
        return;
      }
    } catch (e) {
      if (mounted) showMessage(context, messageOf(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Langsung tersimpan, terpisah dari isian produksi.
  Future<void> _mark(String flavorId, String name, bool soldOut) async {
    final actor = ref.read(sessionProvider);
    if (actor == null || !_marking.add(flavorId)) return;
    String message;
    try {
      await ref.read(stockRepositoryProvider).setFlavorSoldOut(
          actor: actor, flavorId: flavorId, soldOut: soldOut);
      message = soldOut
          ? 'Tersimpan: $name habis hari ini.'
          : 'Tersimpan: $name tersedia lagi.';
    } catch (e) {
      message = messageOf(e);
    }
    _marking.remove(flavorId);
    if (mounted && isCurrentScreen(context)) showMessage(context, message);
  }

  Future<void> _confirmLeave() async {
    final leave = await askConfirm(
      context,
      title: 'Keluar tanpa menyimpan?',
      message: 'Jumlah yang sudah diisi belum disimpan dan akan hilang.',
      action: 'Keluar',
    );
    if (leave && mounted) popIfCurrent(context);
  }

  @override
  Widget build(BuildContext context) {
    final menuState = ref.watch(menuProvider);
    final stockState = ref.watch(todayStockProvider);
    final soldOutState = ref.watch(soldOutFlavorsProvider);
    final menu = menuState.valueOrNull;
    final levels = stockState.valueOrNull;
    final soldOut = soldOutState.valueOrNull;
    final error = menuState.error ?? stockState.error ?? soldOutState.error;
    final unsaved = _Mode.values.any((m) => _filled(m).isNotEmpty);

    return PopScope(
      canPop: !unsaved && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Stok hari ini')),
        body: menu == null || levels == null || soldOut == null
            ? Center(
                child: error == null
                    ? const CircularProgressIndicator()
                    : Text(messageOf(error)))
            : _body(menu, levels, soldOut),
        // Tanpa isian tidak ada yang perlu disimpan: tanda habis sudah
        // tersimpan. Tombol mati di sini dikira tandanya belum tersimpan.
        bottomNavigationBar: unsaved || _busy
            ? BottomAction(
                label: _mode == _Mode.correction
                    ? 'Simpan koreksi'
                    : 'Simpan produksi',
                onPressed: _busy || _filled(_mode).isEmpty ? null : _save,
              )
            : BottomAction(
                label: 'Selesai',
                onPressed: () => popIfCurrent(context),
              ),
      ),
    );
  }

  Widget _body(
      MenuData menu, Map<String, StockLevel> levels, Set<String> soldOut) {
    final text = Theme.of(context).textTheme;
    final correction = _mode == _Mode.correction;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.firstProduction) ...[
              InfoCard(
                'Shift sudah dibuka, tetapi produksi hari ini belum diisi. '
                '${levels.values.map((l) => l.name).join(' atau ')} dengan '
                'stok 0 tidak bisa dijual. Kalau '
                'belum ada, isi nanti lewat menu Stok hari ini.',
              ),
              const SizedBox(height: 16),
            ],
            SegmentedButton<_Mode>(
              style: SegmentedButton.styleFrom(
                  minimumSize: const Size(0, 48)),
              segments: const [
                ButtonSegment(
                    value: _Mode.production,
                    label: Text('Tambah produksi')),
                ButtonSegment(
                    value: _Mode.correction, label: Text('Koreksi')),
              ],
              selected: {_mode},
              onSelectionChanged: _busy
                  ? null
                  : (selected) => setState(() => _mode = selected.first),
            ),
            const SizedBox(height: 12),
            Text(
              correction
                  ? 'Hanya untuk memperbaiki salah ketik. Isi jumlah '
                      'yang harus dikurangi dari stok dibuat.'
                  : 'Isi jumlah yang baru selesai dibuat. Angkanya '
                      'ditambahkan ke stok hari ini.',
              style: correction
                  ? TextStyle(color: Theme.of(context).colorScheme.error)
                  : null,
            ),
            const SizedBox(height: 8),
            for (final level in levels.values)
              _StockRow(
                key: ValueKey((_mode, level.stockItemId)),
                level: level,
                input: _inputOf(level.stockItemId),
                sign: correction ? '-' : '+',
                enabled: !_busy,
                onChanged: () => setState(() {}),
              ),
            const Divider(height: 32),
            Text('Rasa hari ini', style: text.titleLarge),
            const Text('Tandai Habis kalau satu rasa tidak bisa dijual lagi '
                'walau stoknya masih ada. Langsung tersimpan, dan besok '
                'tersedia lagi.'),
            for (final single in menu.singles) ...[
              const SizedBox(height: 16),
              Text(single.product.name, style: text.titleMedium),
              for (final flavor in single.flavors)
                _FlavorRow(
                  key: ValueKey(flavor.id),
                  name: flavor.name,
                  soldOut: soldOut.contains(flavor.id),
                  onChanged: (value) => _mark(
                      flavor.id,
                      flavorLabel(single.product.name, flavor.name),
                      value),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StockRow extends StatelessWidget {
  const _StockRow({
    super.key,
    required this.level,
    required this.input,
    required this.sign,
    required this.enabled,
    required this.onChanged,
  });

  final StockLevel level;
  final TextEditingController input;
  final String sign;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(level.name,
                    style: Theme.of(context).textTheme.titleMedium),
                Text('Produksi ${level.produced} · Terjual ${level.sold} · '
                    'Sisa ${level.available}'),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 112,
            child: TextField(
              controller: input,
              enabled: enabled,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              decoration: InputDecoration(
                hintText: '0',
                prefixText: '$sign ',
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => onChanged(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Satu rasa dengan pilihan Tersedia atau Habis; yang berlaku bercentang.
class _FlavorRow extends StatelessWidget {
  const _FlavorRow({
    super.key,
    required this.name,
    required this.soldOut,
    required this.onChanged,
  });

  final String name;
  final bool soldOut;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      // Tombolnya turun ke bawah nama bila tidak muat.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Text(name, style: Theme.of(context).textTheme.bodyLarge),
          Semantics(
            container: true,
            label: name,
            child: SegmentedButton<bool>(
              style:
                  SegmentedButton.styleFrom(minimumSize: const Size(0, 48)),
              segments: const [
                ButtonSegment(
                    value: false,
                    icon: Icon(Icons.circle_outlined),
                    label: Text('Tersedia')),
                ButtonSegment(
                    value: true,
                    icon: Icon(Icons.circle_outlined),
                    label: Text('Habis')),
              ],
              selectedIcon: const Icon(Icons.check_circle),
              selected: {soldOut},
              onSelectionChanged: (selected) => onChanged(selected.first),
            ),
          ),
        ],
      ),
    );
  }
}
