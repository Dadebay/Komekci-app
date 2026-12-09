import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/localization/app_strings.dart';
import '../../core/localization/language_provider.dart';
import '../../core/theme/app_theme_tokens.dart';
import '../utils/image_compress.dart';
import 'app_icon.dart';

/// Width / height of the profile banner frame (about 320 x 150 on a phone).
const bannerAspect = 32 / 15;

/// Output width of the cropped banner; wide enough for sharp phone screens.
const _bannerOutputWidth = 1280;

/// Full-screen editor: the master drags and pinch-zooms [source] inside a
/// banner-shaped frame, so the top, the bottom or any part of the photo can
/// be chosen. Returns the cropped JPEG, or null when cancelled.
Future<File?> cropBanner(BuildContext context, File source) {
  return Navigator.of(context).push<File>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => BannerCropScreen(source: source),
    ),
  );
}

class BannerCropScreen extends StatefulWidget {
  const BannerCropScreen({super.key, required this.source});

  final File source;

  @override
  State<BannerCropScreen> createState() => _BannerCropScreenState();
}

class _BannerCropScreenState extends State<BannerCropScreen> {
  Size? _imageSize;
  Size? _frame;

  /// Zoom on top of "just covers the frame" (1 = covers, 4 = max).
  double _zoom = 1;

  /// Image centre relative to the frame centre, in logical pixels.
  Offset _offset = Offset.zero;
  double _startZoom = 1;
  Offset _startOffset = Offset.zero;
  Offset _startFocal = Offset.zero;
  bool _saving = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSize());
  }

  Future<void> _loadSize() async {
    try {
      final bytes = await widget.source.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final size = Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
      frame.image.dispose();
      codec.dispose();
      if (mounted) setState(() => _imageSize = size);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Size of the image when scaled to just cover the frame.
  Size _covered(Size frame, Size image) {
    final base = frame.width / image.width > frame.height / image.height
        ? frame.width / image.width
        : frame.height / image.height;
    return Size(image.width * base, image.height * base);
  }

  Size _shown(Size frame, Size image) {
    final c = _covered(frame, image);
    return Size(c.width * _zoom, c.height * _zoom);
  }

  /// Keeps the image covering the whole frame, so no empty strip can end up
  /// inside the banner.
  Offset _clamp(Offset o, Size frame, Size image) {
    final shown = _shown(frame, image);
    final mx = math.max(0.0, (shown.width - frame.width) / 2);
    final my = math.max(0.0, (shown.height - frame.height) / 2);
    return Offset(o.dx.clamp(-mx, mx), o.dy.clamp(-my, my));
  }

  Future<void> _done() async {
    final frame = _frame;
    final image = _imageSize;
    if (frame == null || image == null || _saving) return;
    setState(() => _saving = true);
    final shown = _shown(frame, image);
    // Frame window inside the displayed image, then in source pixels.
    final k = image.width / shown.width;
    final x = ((shown.width - frame.width) / 2 - _offset.dx) * k;
    final y = ((shown.height - frame.height) / 2 - _offset.dy) * k;
    final w = frame.width * k;
    final h = frame.height * k;
    final bytes = await widget.source.readAsBytes();
    final out = await _cropInIsolate(bytes, x, y, w, h);
    if (!mounted) return;
    if (out == null) {
      setState(() {
        _saving = false;
        _failed = true;
      });
      return;
    }
    var file = File(
      '${Directory.systemTemp.path}/komekci_banner_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    file = await file.writeAsBytes(out);
    file = await compressImageUnder(file);
    if (mounted) Navigator.of(context).pop(file);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final language = context.read<LanguageProvider>().language;
    final image = _imageSize;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          AppStrings.cabinetAdjustBanner.select(language),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        leading: IconButton(
          icon: const AppIcon(Icons.close, color: Colors.white, size: 22),
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
        ),
        actions: [
          TextButton(
            onPressed: image == null || _saving ? null : _done,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    AppStrings.cabinetDone.select(language),
                    style: TextStyle(
                      color: tokens.accent,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: image == null
                    ? (_failed
                          ? const AppIcon(
                              Icons.broken_image_outlined,
                              color: Colors.white54,
                              size: 40,
                            )
                          : const CircularProgressIndicator())
                    : LayoutBuilder(
                        builder: (context, box) {
                          final area = Size(box.maxWidth, box.maxHeight);
                          final fw = area.width - 32;
                          final frame = Size(fw, fw / bannerAspect);
                          _frame = frame;
                          final shown = _shown(frame, image);
                          final center = Offset(
                            area.width / 2,
                            area.height / 2,
                          );
                          final imageCenter = center + _offset;
                          final frameRect = Rect.fromCenter(
                            center: center,
                            width: frame.width,
                            height: frame.height,
                          );
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onScaleStart: (d) {
                              _startZoom = _zoom;
                              _startOffset = _offset;
                              _startFocal = d.focalPoint;
                            },
                            onScaleUpdate: (d) => setState(() {
                              final zoom = (_startZoom * d.scale).clamp(
                                1.0,
                                4.0,
                              );
                              // Zoom around the frame centre, then pan.
                              final ratio = zoom / _startZoom;
                              _zoom = zoom;
                              _offset = _clamp(
                                _startOffset * ratio +
                                    (d.focalPoint - _startFocal),
                                frame,
                                image,
                              );
                            }),
                            child: SizedBox(
                              width: area.width,
                              height: area.height,
                              child: ClipRect(
                                child: Stack(
                                  children: [
                                    Positioned(
                                      left: imageCenter.dx - shown.width / 2,
                                      top: imageCenter.dy - shown.height / 2,
                                      width: shown.width,
                                      height: shown.height,
                                      child: Image.file(
                                        widget.source,
                                        fit: BoxFit.fill,
                                        gaplessPlayback: true,
                                      ),
                                    ),
                                    // Grey out everything outside the banner.
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: CustomPaint(
                                          painter: _FramePainter(
                                            frameRect,
                                            tokens.accent,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              child: Text(
                AppStrings.cabinetAdjustBannerHint.select(language),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dims the photo outside the banner area and draws a dashed border around
/// the part that will become the banner.
class _FramePainter extends CustomPainter {
  _FramePainter(this.frame, this.accent);

  final Rect frame;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(frame, const Radius.circular(22));
    final dim = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(rrect);
    canvas.drawPath(
      dim,
      Paint()..color = const Color(0xFF000000).withValues(alpha: .72),
    );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = Colors.white;
    for (final metric in (Path()..addRRect(rrect)).computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 9), stroke);
        d += 16;
      }
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.frame != frame || old.accent != accent;
}

/// Runs [_cropJpeg] off the UI thread. Kept top-level on purpose: a closure
/// created inside the State would capture it (and the whole widget tree),
/// which cannot be sent to another isolate.
Future<Uint8List?> _cropInIsolate(
  Uint8List bytes,
  double x,
  double y,
  double w,
  double h,
) => Isolate.run(() => _cropJpeg(bytes, x, y, w, h));

/// Crops the window ([x], [y], [w], [h] in source pixels) and encodes a JPEG
/// no wider than [_bannerOutputWidth]. Null when the image cannot be decoded.
Uint8List? _cropJpeg(Uint8List bytes, double x, double y, double w, double h) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final src = img.bakeOrientation(decoded);
  final cx = x.round().clamp(0, src.width - 1);
  final cy = y.round().clamp(0, src.height - 1);
  final cw = w.round().clamp(1, src.width - cx);
  final ch = h.round().clamp(1, src.height - cy);
  var out = img.copyCrop(src, x: cx, y: cy, width: cw, height: ch);
  if (out.width > _bannerOutputWidth) {
    out = img.copyResize(out, width: _bannerOutputWidth);
  }
  return Uint8List.fromList(img.encodeJpg(out, quality: 85));
}
