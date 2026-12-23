import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'theme.dart';

/// Side of the saved profile picture, in pixels. It is square; the app shows it inside a circle.
const kProfilePhotoPx = 512;

/// Opens the crop screen for [bytes] (a photo from the camera or the gallery). The person moves and zooms the
/// picture under a round window and taps "Use photo"; the result is the square inside the window as a PNG.
/// Cancelling gives null.
Future<Uint8List?> showPhotoCrop(BuildContext context, Uint8List bytes) =>
    Navigator.of(context).push<Uint8List>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => PhotoCropPage(bytes: bytes)));

/// Largest zoom, as a multiple of the "just covers the window" size.
const kCropMaxZoom = 6.0;

class PhotoCropPage extends StatefulWidget {
  final Uint8List bytes;
  const PhotoCropPage({super.key, required this.bytes});
  @override
  State<PhotoCropPage> createState() => _PhotoCropPageState();
}

class _PhotoCropPageState extends State<PhotoCropPage> {
  final _view = TransformationController();
  final _boundary = GlobalKey();
  ui.Image? _img;
  bool _failed = false;
  bool _saving = false;
  double _side = 0; // side of the square window, set by the layout
  double _zoom = 1;

  @override
  void initState() {
    super.initState();
    _view.addListener(_follow);
    decodeImageFromList(widget.bytes).then((i) {
      if (mounted) setState(() => _img = i);
    }).catchError((Object _) {
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    _view.removeListener(_follow);
    _view.dispose();
    _img?.dispose();
    super.dispose();
  }

  void _follow() {
    final z = _view.value.getMaxScaleOnAxis();
    if ((z - _zoom).abs() > .001 && mounted) setState(() => _zoom = z.clamp(1.0, kCropMaxZoom).toDouble());
  }

  /// The picture's size when it just covers the window.
  Size _cover(double side) {
    final i = _img!;
    final k = side / (i.width < i.height ? i.width : i.height);
    return Size(i.width * k, i.height * k);
  }

  /// Zoom to [target] around the middle of the window, keeping the picture over the whole window.
  void _zoomTo(double target) {
    final side = _side;
    if (side <= 0 || _img == null) return;
    final cover = _cover(side);
    final m = _view.value;
    final cur = m.getMaxScaleOnAxis();
    final f = target / cur;
    final c = side / 2;
    final next = Matrix4.translationValues(c, c, 0) * Matrix4.diagonal3Values(f, f, 1) * Matrix4.translationValues(-c, -c, 0);
    final r = next * m;
    final s = r.getMaxScaleOnAxis();
    final tx = r.storage[12].clamp(side - cover.width * s, 0.0).toDouble();
    final ty = r.storage[13].clamp(side - cover.height * s, 0.0).toDouble();
    _view.value = Matrix4.translationValues(tx, ty, 0) * Matrix4.diagonal3Values(s, s, 1);
  }

  /// Start with the middle of the picture in the window.
  void _centre(double side) {
    if (_side == side) return;
    final first = _side == 0;
    _side = side;
    final cover = _cover(side);
    final m = Matrix4.translationValues(-(cover.width - side) / 2, -(cover.height - side) / 2, 0);
    if (first) {
      _view.value = m; // nothing is listening yet
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _view.value = m;
      });
    }
  }

  Future<void> _use() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final b = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final out = await b.toImage(pixelRatio: (kProfilePhotoPx - .01) / _side);
      final data = await out.toByteData(format: ui.ImageByteFormat.png);
      out.dispose();
      if (!mounted) return;
      Navigator.pop(context, data!.buffer.asUint8List());
    } catch (_) {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const ink = Colors.white;
    return Scaffold(
      backgroundColor: const Color(0xFF111111),
      appBar: AppBar(
        backgroundColor: const Color(0xFF111111),
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text('Crop photo', style: TextStyle(fontWeight: FontWeight.w800)),
        leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cancel', onPressed: () => Navigator.pop(context)),
      ),
      body: SafeArea(
        child: _failed
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('This picture could not be opened. Choose another one.', textAlign: TextAlign.center, style: TextStyle(color: ink))))
            : _img == null
                ? const Center(child: CircularProgressIndicator(color: ink))
                : Column(children: [
                    Expanded(
                      child: LayoutBuilder(builder: (context, box) {
                        final side = (box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight) - 24;
                        _centre(side);
                        final cover = _cover(side);
                        return Center(
                          child: SizedBox(
                            width: side,
                            height: side,
                            child: Stack(children: [
                              RepaintBoundary(
                                key: _boundary,
                                child: ClipRect(
                                  child: SizedBox(
                                    width: side,
                                    height: side,
                                    child: InteractiveViewer(
                                      transformationController: _view,
                                      constrained: false,
                                      minScale: 1,
                                      maxScale: kCropMaxZoom,
                                      boundaryMargin: EdgeInsets.zero,
                                      child: SizedBox(width: cover.width, height: cover.height, child: RawImage(image: _img, fit: BoxFit.fill)),
                                    ),
                                  ),
                                ),
                              ),
                              // the round window: everything outside it is dimmed
                              const Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _RoundWindow()))),
                            ]),
                          ),
                        );
                      }),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(24, 4, 24, 0),
                      child: Text('Drag to move. Pinch or use the slider to zoom.', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 2, 14, 0),
                      child: Row(children: [
                        const Icon(Icons.zoom_out, color: Colors.white70, size: 20),
                        Expanded(
                          child: Slider(
                            key: const ValueKey('crop-zoom'),
                            value: _zoom.clamp(1.0, kCropMaxZoom).toDouble(),
                            min: 1,
                            max: kCropMaxZoom,
                            activeColor: C.orange,
                            inactiveColor: Colors.white24,
                            onChanged: _zoomTo,
                          ),
                        ),
                        const Icon(Icons.zoom_in, color: Colors.white70, size: 20),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                      child: Row(children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _saving ? null : () => Navigator.pop(context),
                            style: OutlinedButton.styleFrom(foregroundColor: ink, side: const BorderSide(color: Colors.white38), minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                            child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _use,
                            icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white)) : const Icon(Icons.check_rounded, size: 20),
                            label: const Text('Use photo', style: TextStyle(fontWeight: FontWeight.w800)),
                            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: C.orange, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                          ),
                        ),
                      ]),
                    ),
                  ]),
      ),
    );
  }
}

class _RoundWindow extends CustomPainter {
  const _RoundWindow();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final dim = Path()
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: c, radius: r))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(dim, Paint()..color = Colors.black.withValues(alpha: .58));
    canvas.drawCircle(c, r - .75, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = Colors.white.withValues(alpha: .85));
  }

  @override
  bool shouldRepaint(covariant _RoundWindow old) => false;
}
