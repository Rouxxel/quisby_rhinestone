import 'package:material_ui/material_ui.dart';

/// Local-only scan history.
class HistoryScreen extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('History')),
    body: const Center(child: Text('History')),
  );
}
