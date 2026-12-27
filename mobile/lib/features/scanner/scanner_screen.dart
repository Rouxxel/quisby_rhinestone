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
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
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
  final _recentRejection = ScanDeduplicator();
  var _handling = false;
  var _flash = false;
  var _manualMode = false;
  BarcodeCapture? _latestCapture;
  var _oversizedInView = false;

  @override
  void dispose() {
    if (widget.controller == null) {
      unawaited(_controller.dispose());
    }
    super.dispose();
  }

  void _onCameraDetect(BarcodeCapture capture) {
    if (!_manualMode) {
      unawaited(_onDetect(capture, ScanSource.camera));
      return;
    }
    final value = capture.barcodes.where((b) => b.rawValue != null).firstOrNull?.rawValue;
    _oversizedInView = value != null && !PayloadClassifier.isWithinInputLimits(value);
    _latestCapture = value == null || _oversizedInView ? null : capture;
  }

  /// The zoom control's screen edge is a preference: flipping it persists.
  void _flipZoomSide() {
    final settings = ref.read(localSettingsProvider).value;
    if (settings != null) {
      unawaited(
        ref
            .read(localSettingsProvider.notifier)
            .save(settings.copyWith(zoomControlOnRight: !settings.zoomControlOnRight)),
      );
    }
  }

  /// Manual capture: act on whatever is currently in front of the camera.
  Future<void> _manualScan() async {
    if (_oversizedInView) {
      _showScanRejection(UnknownReason.oversized, ScanSource.camera);
      return;
    }
    final capture = _latestCapture;
    if (capture == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No QR code in view')));
      return;
    }
    _deduplicator.reset();
    await _onDetect(capture, ScanSource.camera);
  }

  Future<void> _onDetect(BarcodeCapture capture, ScanSource source) async {
    if (_handling) {
      return;
    }
    final barcode = capture.barcodes.where((b) => b.rawValue != null).firstOrNull;
    final raw = barcode?.rawValue;
    if (barcode == null || raw == null) {
      return;
    }
    if (!PayloadClassifier.isWithinInputLimits(raw)) {
      _showScanRejection(UnknownReason.oversized, source);
      return;
    }
    if (!_deduplicator.accept(raw)) {
      return;
    }
    final payload = PayloadClassifier.classify(raw);
    if (payload case UnknownPayload(:final reason)) {
      _showScanRejection(reason, source);
      return;
    }
    _handling = true;
    unawaited(HapticFeedback.mediumImpact());
    setState(() => _flash = true);
    final frame = capture.image;
    // The full camera frame is kept only when explicitly enabled; otherwise only the code is cropped
    final fullFrame = (ref.read(localSettingsProvider).value?.fullFrameSnapshots ?? false) && frame != null;
    final snapshot = frame == null ? null : (fullFrame ? frame : await QrSnapshot.crop(frame, barcode.corners));
    var result = ScanResult(payload: payload, scannedAt: DateTime.now().toUtc(), source: source, snapshot: snapshot);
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

  void _showScanRejection(UnknownReason reason, ScanSource source) {
    if (source == ScanSource.camera && !_manualMode && !_recentRejection.accept('rejected')) {
      return;
    }
    final message = reason == UnknownReason.oversized ? 'QR code is too large to process' : 'QR code could not be read';
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _scanFromGallery() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    if (picked == null || !mounted) {
      return;
    }
    final capture = await _controller.analyzeImage(picked.path, formats: const [BarcodeFormat.qrCode]);
    if (!mounted) {
      return;
    }
    if (capture == null || !capture.barcodes.any((b) => b.rawValue != null)) {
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
              onDetect: _onCameraDetect,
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
            // Flush against a screen edge, inside the strip the scan window
            // leaves free beside it — never over the guide overlay. The user
            // picks which edge; right-handed is the default.
            Align(
              alignment: (ref.watch(localSettingsProvider).value?.zoomControlOnRight ?? true)
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              child: _ZoomRail(
                controller: _controller,
                onRight: ref.watch(localSettingsProvider).value?.zoomControlOnRight ?? true,
                onFlipSide: _flipZoomSide,
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_manualMode) ...[_ScanShutter(onPressed: _manualScan), const SizedBox(height: 12)],
                  WoodPanel(
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text('Point the camera at a QR code. Nothing opens without your permission.'),
                        ),
                        Tooltip(
                          message: _manualMode
                              ? 'Manual capture: tap the shutter to scan'
                              : 'Automatic capture: codes scan as they appear',
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                height: 32,
                                child: Switch(
                                  value: !_manualMode,
                                  onChanged: (automatic) => setState(() {
                                    _manualMode = !automatic;
                                    _latestCapture = null;
                                    _oversizedInView = false;
                                  }),
                                ),
                              ),
                              Text(_manualMode ? 'Manual' : 'Auto', style: Theme.of(context).textTheme.labelSmall),
                            ],
                          ),
                        ),
                        ValueListenableBuilder(
                          valueListenable: _controller,
                          builder: (context, state, _) => state.torchState == TorchState.unavailable
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: state.torchState == TorchState.on
                                      ? 'Turn off the light'
                                      : 'Turn on the light',
                                  icon: Icon(state.torchState == TorchState.on ? Icons.flash_on : Icons.flash_off),
                                  onPressed: _controller.toggleTorch,
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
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

/// Vertical zoom control on the right edge of the viewfinder. The slider
/// reflects the camera's actual zoom — including autoZoom adjustments — and
/// dragging it takes manual control.
class _ZoomRail extends StatelessWidget {
  const new({required this.controller, required this.onRight, required this.onFlipSide});

  final MobileScannerController controller;
  final bool onRight;
  final VoidCallback onFlipSide;

  @override
  Widget build(BuildContext context) {
    final ornaments = Theme.of(context).ornaments;
    final side = BorderSide(color: ornaments.gilt, width: 1.4);
    // Slim enough to sit in the narrow strip between the scan window and the
    // screen edge, flush against it like a pull tab, on whichever side the
    // user prefers.
    return Container(
      decoration: BoxDecoration(
        color: ornaments.woodDark.withValues(alpha: 0.82),
        borderRadius: BorderRadius.horizontal(
          left: onRight ? const Radius.circular(10) : Radius.zero,
          right: onRight ? Radius.zero : const Radius.circular(10),
        ),
        border: Border(
          left: onRight ? side : BorderSide.none,
          right: onRight ? BorderSide.none : side,
          top: side,
          bottom: side,
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.add, size: 16, color: ornaments.gilt),
          RotatedBox(
            quarterTurns: 3,
            child: SizedBox(
              width: 130,
              height: 32,
              child: ValueListenableBuilder(
                valueListenable: controller,
                builder: (context, state, _) => SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                  ),
                  child: Slider(value: state.zoomScale.clamp(0.0, 1.0), onChanged: controller.setZoomScale),
                ),
              ),
            ),
          ),
          Icon(Icons.remove, size: 16, color: ornaments.gilt),
          const SizedBox(height: 4),
          Tooltip(
            message: 'Move the zoom control to the other side',
            child: InkWell(
              onTap: onFlipSide,
              customBorder: const CircleBorder(),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(Icons.swap_horiz, size: 16, color: ornaments.gilt),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The gilt shutter button shown only in manual capture mode.
class _ScanShutter extends StatelessWidget {
  const new({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ornaments = Theme.of(context).ornaments;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ornaments.giltHighlight,
            border: Border.all(color: ornaments.giltShadow, width: 2),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 8)],
          ),
          child: Icon(Icons.qr_code_scanner, size: 32, color: ornaments.woodDark, semanticLabel: 'Scan now'),
        ),
      ),
    );
  }
}
