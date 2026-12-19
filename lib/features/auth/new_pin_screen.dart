import 'package:material_ui/material_ui.dart';

import '../../core/widgets/centered_body.dart';
import '../../core/widgets/pin_pad.dart';

/// Meminta PIN baru dua kali. Mengembalikan PIN, atau null bila dibatalkan.
Future<String?> askNewPin(BuildContext context, {required String name}) =>
    Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => NewPinScreen(name: name)),
    );

class NewPinScreen extends StatefulWidget {
  const NewPinScreen({super.key, required this.name});

  final String name;

  @override
  State<NewPinScreen> createState() => _NewPinScreenState();
}

class _NewPinScreenState extends State<NewPinScreen> {
  String? _firstPin;
  String? _error;

  Future<void> _onSubmit(String pin) async {
    if (_firstPin == null) {
      setState(() {
        _firstPin = pin;
        _error = null;
      });
    } else if (_firstPin == pin) {
      Navigator.of(context).pop(pin);
    } else {
      setState(() {
        _firstPin = null;
        _error = 'PIN tidak sama. Ulangi dari awal.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('PIN ${widget.name}')),
      body: CenteredBody(
        children: [
          Text(
            _firstPin == null ? 'Buat PIN 4 sampai 6 angka' : 'Ketik ulang PIN tadi',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          PinPad(onSubmit: _onSubmit, errorText: _error),
        ],
      ),
    );
  }
}
