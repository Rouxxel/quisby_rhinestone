import 'dart:async';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:quisby_rhinestone/app/router.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_classifier.dart';
import 'package:quisby_rhinestone/features/scanner/qr_snapshot.dart';
import 'package:quisby_rhinestone/features/scanner/scan_deduplicator.dart';
import 'package:quisby_rhinestone/features/scanner/scan_result.dart';

/// Route that shows a [ScanResult] (passed as `extra`).
const scanResultRoute = '/result';

/// Camera scanner inside the gilded viewfinder. A detection only classifies
/// the code and shows the result screen; nothing is ever opened automatically.
class ScannerScreen extends ConsumerStatefulWidget {
  const new({super.key, this.controller, this.imagePicker});

  /// Injected in tests; created internally otherwise.
  final MobileScannerController? controller;
  final ImagePicker? imagePicker;

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> {
  late final MobileScannerController _controller =
      widget.controller ??
      MobileScannerController(formats: const [BarcodeFormat.qrCode], returnImage: true, autoZoom: true);
  late final ImagePicker _picker = widget.imagePicker ?? ImagePicker();
  final _deduplicator = ScanDeduplicator();
  var _handling = false;
  var _flash = false;

  @override
  void dispose() {
    if (widget.controller == null) {
      unawaited(_controller.dispose());
    }
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture, ScanSource source) async {
    final barcode = capture.barcodes.where((b) => b.rawValue != null).firstOrNull;
    if (barcode == null || _handling || !_deduplicator.accept(barcode.rawValue!)) {
      return;
    }
    _handling = true;
    unawaited(HapticFeedback.mediumImpact());
    setState(() => _flash = true);
    final frame = capture.image;
    // The full camera frame is kept only when explicitly enabled; otherwise only the code is cropped
    final fullFrame = (ref.read(localSettingsProvider).value?.fullFrameSnapshots ?? false) && frame != null;
    final snapshot = frame == null ? null : (fullFrame ? frame : await QrSnapshot.crop(frame, barcode.corners));
    var result = ScanResult(
      payload: PayloadClassifier.classify(barcode.rawValue!),
      scannedAt: DateTime.now().toUtc(),
      source: source,
      snapshot: snapshot,
    );
    try {
      result = result.withEntryId(await ref.read(scanArchiveProvider).record(result, fullFrame: fullFrame));
      ref.read(historyRevisionProvider.notifier).bump();
    } on Object catch (error) {
      debugPrint('Scan could not be archived: ${error.runtimeType}');
    }
    if (!mounted) {
      return;
    }
    setState(() => _flash = false);
    if (source == ScanSource.camera) {
      await _controller.stop();
    }
    if (!mounted) {
      return;
    }
    await context.push(scanResultRoute, extra: result);
    _deduplicator.reset();
    _handling = false;
    if (mounted && source == ScanSource.camera) {
      await _controller.start();
    }
  }

  Future<void> _scanFromGallery() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) {
      return;
    }
    final capture = await _controller.analyzeImage(picked.path, formats: const [BarcodeFormat.qrCode]);
    if (!mounted) {
      return;
    }
    if (capture == null || capture.barcodes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No QR code found in that image')));
      return;
    }
    _deduplicator.reset();
    await _onDetect(capture, ScanSource.gallery);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Quisby-Rhinestone'),
      actions: [
        IconButton(
          tooltip: 'History',
          icon: const Icon(Icons.history),
          onPressed: () => context.push(AppRoutes.history),
        ),
        IconButton(
          tooltip: 'Scan from an image',
          icon: const Icon(Icons.photo_library_outlined),
          onPressed: _scanFromGallery,
        ),
        IconButton(
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => context.push(AppRoutes.settings),
        ),
      ],
    ),
    body: LayoutBuilder(
      builder: (context, constraints) {
        final window = ScannerViewfinder.windowFor(constraints.biggest);
        return Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _controller,
              scanWindow: window,
              onDetect: (capture) => _onDetect(capture, ScanSource.camera),
              errorBuilder: (context, error) => _CameraProblem(error: error, onGallery: _scanFromGallery),
            ),
            const ScannerViewfinder(),
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: _flash ? 0.35 : 0,
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 150),
                child: const ColoredBox(color: Color(0xFFC9A14A)),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: WoodPanel(
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('Point the camera at a QR code. Nothing opens without your permission.'),
                    ),
                    ValueListenableBuilder(
                      valueListenable: _controller,
                      builder: (context, state, _) => state.torchState == TorchState.unavailable
                          ? const SizedBox.shrink()
                          : IconButton(
                              tooltip: state.torchState == TorchState.on ? 'Turn off the light' : 'Turn on the light',
                              icon: Icon(state.torchState == TorchState.on ? Icons.flash_on : Icons.flash_off),
                              onPressed: _controller.toggleTorch,
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Explains camera problems and offers a way forward.
class _CameraProblem extends StatelessWidget {
  const new({required this.error, required this.onGallery});

  final MobileScannerException error;
  final VoidCallback onGallery;

  @override
  Widget build(BuildContext context) {
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    final unsupported = error.errorCode == MobileScannerErrorCode.unsupported;
    return DamaskBackground(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: OrnateFrame(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  denied
                      ? 'Camera access is turned off'
                      : unsupported
                      ? 'No camera available'
                      : 'The camera could not start',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  denied
                      ? 'Allow camera access in the system settings to scan codes, or scan a code from an image instead.'
                      : 'You can still scan a QR code from an image.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [
                    if (denied)
                      const GiltButton(
                        label: 'Open settings',
                        icon: Icons.settings,
                        onPressed: AppSettings.openAppSettings,
                      ),
                    EngravedButton(
                      label: 'Scan from an image',
                      icon: Icons.photo_library_outlined,
                      onPressed: onGallery,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
