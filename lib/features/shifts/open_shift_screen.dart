import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_exception.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/money_field.dart';
import '../../data/providers.dart';
import '../stock/stock_screen.dart';

class OpenShiftScreen extends ConsumerStatefulWidget {
  const OpenShiftScreen({super.key});

  @override
  ConsumerState<OpenShiftScreen> createState() => _OpenShiftScreenState();
}

class _OpenShiftScreenState extends ConsumerState<OpenShiftScreen> {
  int? _openingCash;
  bool _busy = false;

  Future<void> _open() async {
    final user = ref.read(sessionProvider);
    final cash = _openingCash;
    if (user == null || cash == null) return;
    final stock = ref.read(stockRepositoryProvider);
    setState(() => _busy = true);
    try {
      await ref
          .read(shiftRepositoryProvider)
          .openShift(user: user, openingCash: cash);
      final hasProduction = await stock.hasProductionToday();
      if (!mounted) return;
      final navigator = Navigator.of(context);
      if (hasProduction) {
        navigator.pop();
      } else {
        navigator.pushReplacement(MaterialPageRoute<void>(
            builder: (_) => const StockScreen(firstProduction: true)));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, messageOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Buka shift')),
      body: CenteredBody(
        children: [
          MoneyField(
            label: 'Modal kas awal',
            helperText: 'Hitung uang di laci sebelum mulai jualan. Isi 0 kalau kosong.',
            onChanged: (value) => setState(() => _openingCash = value),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy || _openingCash == null ? null : _open,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            child: const Text('Buka shift'),
          ),
        ],
      ),
    );
  }
}
