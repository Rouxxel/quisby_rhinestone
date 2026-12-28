import 'package:go_router/go_router.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_controller.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_report_screen.dart';
import 'package:quisby_rhinestone/features/export/export_screen.dart';
import 'package:quisby_rhinestone/features/history/history_detail_screen.dart';
import 'package:quisby_rhinestone/features/history/history_screen.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_result_screen.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_controller.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_report_screen.dart';
import 'package:quisby_rhinestone/features/scanner/scan_result.dart';
import 'package:quisby_rhinestone/features/scanner/scanner_screen.dart';
import 'package:quisby_rhinestone/features/settings/settings_screen.dart';
import 'package:quisby_rhinestone/features/storage_management/data_storage_screen.dart';

/// Route paths used across the app.
abstract final class AppRoutes {
  static const scanner = '/';
  static const history = '/history';
  static const settings = '/settings';
  static const dataStorage = '/settings/data-storage';
  static const export = '/settings/export';
  static const analysis = '/analysis';
  static const quickCheck = '/quick-check';
}

GoRouter buildRouter({String initialLocation = AppRoutes.scanner}) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    GoRoute(path: AppRoutes.scanner, builder: (context, state) => const ScannerScreen()),
    GoRoute(
      path: AppRoutes.analysis,
      builder: (context, state) {
        final request = state.extra;
        return AnalysisReportScreen(request: request is AnalysisRequest ? request : null);
      },
    ),
    GoRoute(
      path: AppRoutes.quickCheck,
      builder: (context, state) => QuickCheckReportScreen(request: state.extra! as QuickCheckRequest),
    ),
    GoRoute(
      path: scanResultRoute,
      builder: (context, state) => PayloadResultScreen(result: state.extra! as ScanResult),
    ),
    GoRoute(
      path: AppRoutes.history,
      builder: (context, state) => const HistoryScreen(),
      routes: [
        GoRoute(
          path: ':id',
          builder: (context, state) => HistoryDetailScreen(entryId: state.pathParameters['id']!),
        ),
      ],
    ),
    GoRoute(
      path: AppRoutes.settings,
      builder: (context, state) => const SettingsScreen(),
      routes: [
        GoRoute(path: 'data-storage', builder: (context, state) => const DataStorageScreen()),
        GoRoute(path: 'export', builder: (context, state) => const ExportScreen()),
      ],
    ),
  ],
);
