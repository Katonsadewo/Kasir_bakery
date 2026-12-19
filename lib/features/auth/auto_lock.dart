import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// Mengunci aplikasi (kembali ke layar PIN) setelah lama tidak disentuh,
/// termasuk saat aplikasi ditinggal di latar belakang. Shift tetap terbuka.
class AutoLock extends ConsumerStatefulWidget {
  const AutoLock({
    super.key,
    required this.child,
    this.timeout = const Duration(minutes: 5),
  });

  final Widget child;
  final Duration timeout;

  @override
  ConsumerState<AutoLock> createState() => _AutoLockState();
}

class _AutoLockState extends ConsumerState<AutoLock> with WidgetsBindingObserver {
  Timer? _timer;
  DateTime _lastActivity = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Timer bisa tertunda selama aplikasi di latar belakang.
    if (state == AppLifecycleState.resumed &&
        DateTime.now().difference(_lastActivity) >= widget.timeout) {
      _lock();
    }
  }

  void _lock() {
    _timer?.cancel();
    ref.read(sessionProvider.notifier).lock();
  }

  void _touch() {
    _lastActivity = DateTime.now();
    _timer?.cancel();
    if (ref.read(sessionProvider) != null) _timer = Timer(widget.timeout, _lock);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider, (_, __) => _touch());
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _touch(),
      child: widget.child,
    );
  }
}
