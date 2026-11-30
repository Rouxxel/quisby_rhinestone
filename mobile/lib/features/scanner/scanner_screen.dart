import 'package:material_ui/material_ui.dart';

/// Camera scanner; scanned content is never acted on automatically.
class ScannerScreen extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan')),
    body: const Center(child: Text('Scan')),
  );
}
