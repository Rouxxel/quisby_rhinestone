import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_classifier.dart';
import 'package:quisby_rhinestone/features/scanner/scan_result.dart';
import 'package:quisby_rhinestone/features/scanner/scanner_screen.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _ScannerController extends MobileScannerController {
  new() : super(autoStart: false);

  BarcodeCapture? galleryCapture;
  int starts = 0;
  int stops = 0;

  @override
  Future<BarcodeCapture?> analyzeImage(String path, {List<BarcodeFormat> formats = const []}) async => galleryCapture;

  @override
  Future<void> start({CameraFacing? cameraDirection, CameraLensType? cameraLensType}) async => starts++;

  @override
  Future<void> stop() async => stops++;
}

class _GalleryPicker extends ImagePicker {
  bool? requestedFullMetadata;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    requestedFullMetadata = requestFullMetadata;
    return XFile('fixture.png');
  }
}

class _RecordingArchive extends ScanArchive {
  new(super._ref, this.scans);

  final List<ScanResult> scans;

  @override
  Future<String?> record(ScanResult result, {bool fullFrame = false}) async {
    scans.add(result);
    return null;
  }
}

BarcodeCapture _capture(String text) => BarcodeCapture(
  raw: const {'EXIF': 'Synthetic gallery metadata'},
  barcodes: [Barcode(format: BarcodeFormat.qrCode, rawValue: text)],
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  });

  for (final source in ScanSource.values) {
    final cases = [
      ('oversized', 'A' * (PayloadClassifier.maxLength + 1), 'QR code is too large to process'),
      ('malformed', 'WIFI:S:Example;malformed;', 'QR code could not be read'),
    ];
    for (final (description, raw, message) in cases) {
      testWidgets('$source rejects $description without archiving, then accepts a near-limit QR', (tester) async {
        final controller = _ScannerController();
        final picker = _GalleryPicker();
        final scans = <ScanResult>[];
        final routed = <ScanResult>[];
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => ScannerScreen(controller: controller, imagePicker: picker),
            ),
            GoRoute(
              path: scanResultRoute,
              builder: (_, state) {
                final result = state.extra! as ScanResult;
                if (!routed.contains(result)) {
                  routed.add(result);
                }
                return const Scaffold(body: Text('Scan result'));
              },
            ),
          ],
        );
        addTearDown(router.dispose);
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [scanArchiveProvider.overrideWith((ref) => _RecordingArchive(ref, scans))],
            child: MaterialApp.router(theme: VictorianTheme.light(), routerConfig: router),
          ),
        );
        await tester.pump();

        Future<void> scan(String text) async {
          final capture = _capture(text);
          if (source == ScanSource.camera) {
            tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(capture);
          } else {
            controller.galleryCapture = capture;
            await tester.tap(find.byTooltip('Scan from an image'));
          }
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
        }

        await scan(raw);
        expect(find.text(message), findsOneWidget);
        expect(find.byType(ScannerScreen), findsOneWidget);
        expect(routed, isEmpty);
        expect(scans, isEmpty);
        expect(controller.stops, 0);

        final nearLimit = 'A' * PayloadClassifier.maxLength;
        await scan(nearLimit);
        expect(find.text('Scan result'), findsOneWidget);
        expect(scans.single.source, source);
        expect(scans.single.payload.raw, nearLimit);
        expect(routed.single.payload.raw, nearLimit);
        if (source == ScanSource.gallery) {
          expect(picker.requestedFullMetadata, isFalse);
        } else {
          expect(controller.stops, 1);
        }

        router.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(ScannerScreen), findsOneWidget);
        if (source == ScanSource.camera) {
          expect(controller.starts, 1);
        }
      });
    }
  }
}
