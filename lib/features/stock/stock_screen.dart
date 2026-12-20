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

enum _Mode {
  production(
    label: 'Tambah produksi',
    save: 'Simpan produksi',
    saved: 'Produksi tersimpan.',
    help: 'Isi jumlah yang baru selesai dibuat. Angkanya ditambahkan ke stok.',
  ),
  discard(
    label: 'Dibuang',
    save: 'Simpan yang dibuang',
    saved: 'Yang dibuang tersimpan.',
    help: 'Isi jumlah yang basi atau rusak lalu dibuang. Stoknya berkurang dan '
        'tercatat sebagai dibuang di laporan.',
  ),
  correction(
    label: 'Koreksi',
    save: 'Simpan koreksi',
    saved: 'Koreksi tersimpan.',
    help: 'Hanya untuk memperbaiki salah ketik produksi. Isi jumlah yang harus '
        'dikurangi. Yang basi atau rusak dicatat di Dibuang.',
  );

  const _Mode({
    required this.label,
    required this.save,
    required this.saved,
    required this.help,
  });

  final String label;
  final String save;
  final String saved;
  final String help;
}

/// Semua stok dengan pergerakannya hari ini: tambah produksi, catat yang
/// dibuang, atau koreksi salah ketik. Di bawahnya tanda habis per rasa.
class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key, this.afterOpenShift = false});

  /// Muncul setelah buka shift, untuk memeriksa sisa yang terbawa.
  final bool afterOpenShift;

  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  /// Isian per mode dan id stok. Disimpan di sini, dan terpisah per mode,
  /// supaya tidak hilang saat stok berubah dan tidak tertukar tandanya.
  final _inputs = {
    for (final mode in _Mode.values) mode: <String, TextEditingController>{},
  };
  _Mode _mode = _Mode.production;
  bool _busy = false;

  /// Sudah ada yang disimpan sejak layar ini dibuka.
  bool _saved = false;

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

  /// Yang berhenti dijual tidak diproduksi lagi. Yang telanjur diisi tetap
  /// tampil, supaya tidak ada isian tersembunyi yang ikut tersimpan.
  bool _takesInput(StockLevel level) =>
      level.onSale ||
      _mode != _Mode.production ||
      _inputOf(level.stockItemId).text.isNotEmpty;

  /// Jumlah yang diisi (lebih dari 0) untuk satu mode.
  Map<String, int> _filled(_Mode mode) => {
        for (final MapEntry(:key, :value) in _inputs[mode]!.entries)
          if ((int.tryParse(value.text) ?? 0) > 0) key: int.parse(value.text),
      };

  Future<void> _save() async {
    final actor = ref.read(sessionProvider);
    if (actor == null || _busy) return;
    final mode = _mode;
    final filled = _filled(mode);
    if (mode == _Mode.discard && !await _confirmDiscard(filled)) return;
    if (!mounted) return;

    final stock = ref.read(stockRepositoryProvider);
    setState(() => _busy = true);
    try {
      await switch (mode) {
        _Mode.production => stock.addProduction(actor: actor, changes: filled),
        _Mode.discard => stock.discard(actor: actor, quantities: filled),
        _Mode.correction => stock.addProduction(
            actor: actor, changes: filled.map((id, qty) => MapEntry(id, -qty))),
      };
      if (!mounted) return;
      for (final input in _inputs[mode]!.values) {
        input.clear();
      }
      _saved = true;
      if (isCurrentScreen(context)) showMessage(context, mode.saved);
    } catch (e) {
      if (mounted) showMessage(context, messageOf(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<bool> _confirmDiscard(Map<String, int> quantities) {
    final levels = ref.read(todayStockProvider).valueOrNull ?? const {};
    return askConfirm(
      context,
      title: 'Catat sebagai dibuang?',
      message: [
        for (final MapEntry(key: id, value: qty) in quantities.entries)
          '${levels[id]?.name}: $qty pcs',
        '',
        'Stoknya berkurang dan catatannya tidak bisa dihapus.',
      ].join('\n'),
      action: 'Catat',
    );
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
    final sections = ref.watch(stockSectionsProvider);
    final canSell =
        levels?.values.any((l) => l.onSale && l.available > 0) ?? false;
    final unsaved = _Mode.values.any((m) => _filled(m).isNotEmpty);

    return PopScope(
      canPop: !unsaved && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Stok hari ini')),
        body: menu == null || sections == null || soldOut == null
            ? Center(
                child: error == null
                    ? const CircularProgressIndicator()
                    : Text(messageOf(error)))
            : _body(menu, sections, soldOut, canSell: canSell),
        bottomNavigationBar:
            _bottomAction(unsaved: unsaved, canSell: canSell),
      ),
    );
  }

  Widget _bottomAction({required bool unsaved, required bool canSell}) {
    if (unsaved || _busy) {
      final empty = _filled(_mode).isEmpty;
      final others = [
        for (final mode in _Mode.values)
          if (_filled(mode).isNotEmpty) mode.label,
      ];
      return BottomAction(
        label: _mode.save,
        note: empty && others.isNotEmpty
            ? 'Isian ${others.join(' dan ')} belum disimpan.'
            : null,
        onPressed: _busy || empty ? null : _save,
      );
    }
    if (widget.afterOpenShift && !_saved) {
      return canSell
          ? BottomAction(label: 'Lewati', onPressed: () => popIfCurrent(context))
          : BottomAction(
              label: _mode.save,
              note: 'Belum ada stok yang bisa dijual.',
              onPressed: null,
            );
    }
    // Tanpa isian tidak ada yang perlu disimpan: tanda habis sudah tersimpan.
    // Tombol mati di sini dikira tandanya belum tersimpan.
    return BottomAction(
        label: 'Selesai', onPressed: () => popIfCurrent(context));
  }

  Widget _body(MenuData menu, List<StockSection> sections, Set<String> soldOut,
      {required bool canSell}) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.afterOpenShift) ...[
              InfoCard(
                canSell
                    ? 'Di bawah ini stok yang masih ada. Isi produksi baru, '
                        'catat yang dibuang, atau lewati.'
                    : 'Belum ada stok, jadi belum ada yang bisa dijual. Isi '
                        'produksi dulu. Kalau belum ada, kembali dan isi nanti '
                        'lewat Stok hari ini.',
                title: 'Shift sudah dibuka',
              ),
              const SizedBox(height: 16),
            ],
            Wrap(
              spacing: 8,
              children: [
                for (final mode in _Mode.values)
                  ChoiceChip(
                    label: Text(mode.label),
                    selected: _mode == mode,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected:
                        _busy ? null : (_) => setState(() => _mode = mode),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(_mode.help),
            const SizedBox(height: 8),
            for (final StockSection(:title, :levels) in sections) ...[
              if (title != null) ...[
                const SizedBox(height: 16),
                Text(title, style: text.titleLarge),
              ],
              for (final level in levels)
                _StockRow(
                  key: ValueKey((_mode, level.stockItemId)),
                  level: level,
                  input: _takesInput(level)
                      ? _inputOf(level.stockItemId)
                      : null,
                  sign: _mode == _Mode.production ? '+' : '-',
                  enabled: !_busy,
                  onChanged: () => setState(() {}),
                ),
            ],
            const Divider(height: 32),
            Text('Rasa hari ini', style: text.titleLarge),
            const Text('Tandai Habis kalau satu rasa tidak bisa dijual lagi '
                'walau stoknya masih ada. Langsung tersimpan, dan besok '
                'tersedia lagi.'),
            for (final single in menu.singles) ...[
              const SizedBox(height: 16),
              Text(single.fullName, style: text.titleMedium),
              for (final flavor in single.flavors)
                _FlavorRow(
                  key: ValueKey(flavor.id),
                  name: flavor.name,
                  soldOut: soldOut.contains(flavor.id),
                  onChanged: (value) => _mark(
                      flavor.id,
                      single.labelOf(flavor),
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

  /// Null bila stok ini tidak bisa diisi.
  final TextEditingController? input;
  final String sign;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final input = this.input;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(level.name, style: text.titleMedium),
                Text([
                  'Sisa kemarin ${level.carried}',
                  'Produksi ${level.produced}',
                  'Terjual ${level.sold}',
                  'Dibuang ${level.discarded}',
                  if (level.adjusted != 0)
                    'Penyesuaian hitungan '
                        '${level.adjusted > 0 ? '+' : ''}${level.adjusted}',
                ].join(' · ')),
                Text('Sisa ${level.available}', style: text.titleSmall),
                if (level.isRetired)
                  const Text('Rasanya sudah memakai stok lain. Catat dibuang, '
                      'atau hitung saat tutup shift.')
                else if (!level.onSale)
                  const Text('Berhenti dijual'),
              ],
            ),
          ),
          if (input != null) ...[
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
