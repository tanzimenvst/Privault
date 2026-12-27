import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/crypto/totp_engine.dart';
import '../../core/theme/app_theme.dart';

/// Full-screen Android QR Code scanner for `otpauth://totp/...` 2FA enrollment.
/// Supports live camera scanning (Impeller-native via mobile_scanner 7+) as well
/// as scanning a QR screenshot/image from device storage.
class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  final MobileScannerController _scanner = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;
  bool _torchOn = false;
  bool _analyzingImage = false;
  String? _hintError;

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  void _handleBarcodes(List<Barcode> barcodes, {String? emptyMessage}) {
    if (_handled) return;
    if (barcodes.isEmpty) {
      if (emptyMessage != null && mounted) {
        setState(() => _hintError = emptyMessage);
      }
      return;
    }

    String? lastError;
    for (final barcode in barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;
      try {
        final parsed = TotpConfig.parse(raw);
        _handled = true;
        if (mounted) Navigator.pop(context, parsed);
        return;
      } on TotpException catch (e) {
        lastError = e.message;
      }
    }

    if (mounted) {
      setState(
        () => _hintError = lastError ?? 'QR code is not a valid 2FA TOTP code.',
      );
    }
  }

  void _onDetect(BarcodeCapture capture) {
    _handleBarcodes(capture.barcodes);
  }

  Future<void> _pickAndAnalyzeImage() async {
    if (_analyzingImage || _handled) return;
    setState(() {
      _analyzingImage = true;
      _hintError = null;
    });
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.image);
      final path = picked?.files.single.path;
      if (path == null || path.isEmpty) return;

      final capture = await _scanner.analyzeImage(
        path,
        formats: const [BarcodeFormat.qrCode],
      );
      _handleBarcodes(
        capture?.barcodes ?? const [],
        emptyMessage: 'No 2FA QR code found in the selected image.',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _hintError = 'Could not read QR from image: $e');
      }
    } finally {
      if (mounted) setState(() => _analyzingImage = false);
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _scanner.toggleTorch();
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {
      // Ignore if camera is not running or device has no torch
    }
  }

  Future<void> _switchCamera() async {
    try {
      await _scanner.switchCamera();
    } catch (_) {
      // Ignore if camera is not initialized or only one camera exists
    }
  }

  Future<void> _retryCamera() async {
    try {
      await _scanner.start();
    } catch (_) {
      // Error state is automatically surfaced via MobileScanner.errorBuilder
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid) {
      return Scaffold(
        appBar: AppBar(title: const Text('Scan 2FA QR Code')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Camera QR scanning is available on Android. On Windows, click "setup key" on the website and paste it directly.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan 2FA QR Code'),
        actions: [
          IconButton(
            tooltip: 'Scan QR from image',
            icon: _analyzingImage
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.photo_library_outlined),
            onPressed: _analyzingImage ? null : _pickAndAnalyzeImage,
          ),
          IconButton(
            tooltip: _torchOn ? 'Turn off flashlight' : 'Turn on flashlight',
            icon: Icon(
              _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
            ),
            onPressed: _toggleTorch,
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _scanner,
            onDetect: _onDetect,
            tapToFocus: true,
            overlayBuilder: (context, constraints) => Center(
              child: Container(
                width: 250,
                height: 250,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 3),
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
            errorBuilder: (context, error) {
              final isDenied =
                  error.errorCode == MobileScannerErrorCode.permissionDenied;
              final detail = error.errorDetails?.message;
              return ColoredBox(
                color: const Color(0xFF0F172A),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isDenied
                              ? Icons.no_photography_rounded
                              : Icons.videocam_off_rounded,
                          size: 56,
                          color: Colors.white70,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          isDenied
                              ? 'Camera Permission Required'
                              : 'Camera Could Not Start',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isDenied
                              ? 'Allow Camera access for Privault in Android App Settings, then tap Retry.'
                              : '${error.errorCode.message}'
                                  '${detail != null && detail.isNotEmpty ? '\n(${error.errorCode.name}: $detail)' : ''}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.icon(
                              onPressed: _retryCamera,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Retry Camera'),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white54),
                              ),
                              onPressed: _pickAndAnalyzeImage,
                              icon: const Icon(
                                Icons.photo_library_outlined,
                                size: 18,
                              ),
                              label: const Text('Scan QR from Image'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 36,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                _hintError ??
                    'Point your camera at the 2FA QR code (or tap the gallery icon above to scan a screenshot).',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _hintError != null
                      ? const Color(0xFFFCA5A5)
                      : Colors.white,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.small(
        backgroundColor: AppTheme.navyPrimary,
        foregroundColor: Colors.white,
        tooltip: 'Switch camera',
        onPressed: _switchCamera,
        child: const Icon(Icons.cameraswitch_rounded),
      ),
    );
  }
}
