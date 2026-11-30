import 'package:material_ui/material_ui.dart';

/// User-initiated CSV export and sharing.
class ExportScreen extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Export')),
    body: const Center(child: Text('Export')),
  );
}
