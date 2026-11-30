import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/app/router.dart';
import 'package:quisby_rhinestone/app/theme.dart';

class QuisbyRhinestoneApp extends StatefulWidget {
  const new({super.key, this.initialLocation = AppRoutes.scanner});

  final String initialLocation;

  @override
  State<QuisbyRhinestoneApp> createState() => _QuisbyRhinestoneAppState();
}

class _QuisbyRhinestoneAppState extends State<QuisbyRhinestoneApp> {
  late final GoRouter _router = buildRouter(
    initialLocation: widget.initialLocation,
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Quisby-Rhinestone',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    routerConfig: _router,
  );
}
