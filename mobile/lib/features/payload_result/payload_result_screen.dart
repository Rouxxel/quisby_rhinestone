import 'package:material_ui/material_ui.dart';

/// Type-specific view of a decoded QR payload with explicit user actions.
class PayloadResultScreen extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan result')),
    body: const Center(child: Text('Scan result')),
  );
}
