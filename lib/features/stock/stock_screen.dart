import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/stock_repository.dart';

enum _Mode { production, correction }

/// Stok hari ini per rasa: tambah produksi, atau koreksi salah ketik.
class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key, this.firstProduction = false});

  /// Muncul setelah buka shift karena produksi hari ini masih kosong.
  final bool firstProduction;

  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  /// Isian per mode dan id rasa. Disimpan di sini, dan terpisah per mode,
  /// supaya tidak hilang saat stok berubah dan tidak tertukar tandanya.
  final _inputs = {
    for (final mode in _Mode.values) mode: <String, TextEditingController>{},
  };
  _Mode _mode = _Mode.production;
  bool _busy = false;

  @override
  void dispose() {
    for (final input in _inputs.values.expand((m) => m.values)) {
      input.dispose();
    }
    super.dispose();
  }

  TextEditingController _inputOf(String flavorId) =>
      _inputs[_mode]!.putIfAbsent(flavorId, TextEditingController.new);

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
        Navigator.of(context).pop();
        return;
      }
    } catch (e) {
      if (mounted) showMessage(context, messageOf(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _confirmLeave() async {
    final leave = await askConfirm(
      context,
      title: 'Keluar tanpa menyimpan?',
      message: 'Jumlah yang sudah diisi belum disimpan dan akan hilang.',
      action: 'Keluar',
    );
    if (leave && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final menuState = ref.watch(menuProvider);
    final stockState = ref.watch(todayStockProvider);
    final menu = menuState.valueOrNull;
    final levels = stockState.valueOrNull;
    final error = menuState.error ?? stockState.error;
    final unsaved = _Mode.values.any((m) => _filled(m).isNotEmpty);

    return PopScope(
      canPop: !unsaved && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Stok hari ini')),
        body: menu == null || levels == null
            ? Center(
                child: error == null
                    ? const CircularProgressIndicator()
                    : Text(messageOf(error)))
            : _body(menu, levels),
        // Padding ikut keyboard supaya tombol simpan tidak tertutup.
        bottomNavigationBar: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SafeArea(
            minimum: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: FilledButton(
              onPressed: _busy || _filled(_mode).isEmpty ? null : _save,
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56)),
              child: Text(_mode == _Mode.correction
                  ? 'Simpan koreksi'
                  : 'Simpan produksi'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(MenuData menu, Map<String, StockLevel> levels) {
    final text = Theme.of(context).textTheme;
    final correction = _mode == _Mode.correction;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.firstProduction) ...[
              const _FirstProductionInfo(),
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
            for (final single in menu.singles) ...[
              const SizedBox(height: 24),
              Text(single.product.name, style: text.titleLarge),
              for (final flavor in single.flavors)
                _StockRow(
                  key: ValueKey((_mode, flavor.id)),
                  flavor: flavor,
                  level: levels[flavor.id] ??
                      const StockLevel(produced: 0, sold: 0),
                  input: _inputOf(flavor.id),
                  sign: correction ? '-' : '+',
                  enabled: !_busy,
                  onChanged: () => setState(() {}),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FirstProductionInfo extends StatelessWidget {
  const _FirstProductionInfo();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: colors.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Shift sudah dibuka, tetapi produksi hari ini belum diisi. Rasa '
          'dengan stok 0 tidak bisa dijual. Kalau belum ada, isi nanti lewat '
          'menu Stok hari ini.',
          style: TextStyle(color: colors.onTertiaryContainer),
        ),
      ),
    );
  }
}

class _StockRow extends StatelessWidget {
  const _StockRow({
    super.key,
    required this.flavor,
    required this.level,
    required this.input,
    required this.sign,
    required this.enabled,
    required this.onChanged,
  });

  final Flavor flavor;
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
                Text(flavor.name,
                    style: Theme.of(context).textTheme.titleMedium),
                Text('Dibuat ${level.produced} · Terjual ${level.sold} · '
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
