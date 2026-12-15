import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image/image.dart' as img;

/// Lets the institute owner crop a chosen image into the square used in PDFs.
class LogoCropDialog extends StatefulWidget {
  const LogoCropDialog({super.key, required this.bytes});

  final Uint8List bytes;

  @override
  State<LogoCropDialog> createState() => _LogoCropDialogState();
}

class _LogoCropDialogState extends State<LogoCropDialog> {
  static const _maxZoom = 4.0;
  final _cropKey = GlobalKey();
  final _transform = TransformationController();
  double? _aspectRatio;
  double _frameSize = 280;
  bool _positioned = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _readAspectRatio();
  }

  Future<void> _readAspectRatio() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final aspect = image.width / image.height;
      image.dispose();
      codec.dispose();
      if (mounted) setState(() => _aspectRatio = aspect);
    } catch (_) {
      if (mounted) Navigator.of(context).pop();
    }
  }

  void _centerImage(double childWidth, double childHeight) {
    if (_positioned) return;
    _positioned = true;
    _transform.value = Matrix4.translationValues(
      (_frameSize - 4 - childWidth) / 2,
      (_frameSize - 4 - childHeight) / 2,
      0,
    );
  }

  void _setZoom(double zoom) {
    final center = Offset((_frameSize - 4) / 2, (_frameSize - 4) / 2);
    final sceneCenter = _transform.toScene(center);
    _transform.value = Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..scaleByDouble(zoom, zoom, 1, 1)
      ..translateByDouble(-sceneCenter.dx, -sceneCenter.dy, 0, 1);
  }

  Future<void> _useCrop() async {
    final render = _cropKey.currentContext?.findRenderObject();
    if (render is! RenderRepaintBoundary || _saving) return;
    setState(() => _saving = true);
    try {
      final cropped = await render.toImage(pixelRatio: 2);
      final png = await cropped.toByteData(format: ui.ImageByteFormat.png);
      cropped.dispose();
      var result = png == null
          ? null
          : Uint8List.view(png.buffer, png.offsetInBytes, png.lengthInBytes);
      if (result != null && result.length > 390 * 1024) {
        final decoded = img.decodeImage(result);
        if (decoded != null) {
          result = Uint8List.fromList(img.encodeJpg(decoded, quality: 85));
        }
      }
      if (result == null || result.length > 400 * 1024) {
        throw StateError(
          'The cropped image is too large. Please try a simpler image.',
        );
      }
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not crop this image: $error')),
      );
    }
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final aspect = _aspectRatio;
    final screenWidth = MediaQuery.sizeOf(context).width;
    _frameSize = (screenWidth - 64).clamp(220.0, 320.0);
    if (aspect == null) {
      return const AlertDialog(
        content: SizedBox(
          height: 120,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    final viewportSize = _frameSize - 4;
    final childWidth = aspect >= 1 ? viewportSize * aspect : viewportSize;
    final childHeight = aspect >= 1 ? viewportSize : viewportSize / aspect;
    _centerImage(childWidth, childHeight);

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: const Text('Adjust institute logo'),
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      content: SizedBox(
        width: _frameSize,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Crop tightly around the emblem. Keep surrounding text outside the square.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 14),
            DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: RepaintBoundary(
                  key: _cropKey,
                  child: SizedBox(
                    width: viewportSize,
                    height: viewportSize,
                    child: InteractiveViewer(
                      transformationController: _transform,
                      minScale: 1,
                      maxScale: _maxZoom,
                      boundaryMargin: EdgeInsets.zero,
                      clipBehavior: Clip.hardEdge,
                      child: SizedBox(
                        width: childWidth,
                        height: childHeight,
                        child: Image.memory(widget.bytes, fit: BoxFit.fill),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.zoom_out, size: 19),
                Expanded(
                  child: ValueListenableBuilder<Matrix4>(
                    valueListenable: _transform,
                    builder: (_, matrix, _) => Slider(
                      min: 1,
                      max: _maxZoom,
                      divisions: 30,
                      value: matrix.getMaxScaleOnAxis().clamp(1.0, _maxZoom),
                      onChanged: _setZoom,
                    ),
                  ),
                ),
                const Icon(Icons.zoom_in, size: 19),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('CANCEL'),
        ),
        FilledButton.icon(
          onPressed: _saving ? null : _useCrop,
          icon: _saving
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check, size: 18),
          label: const Text('USE LOGO'),
        ),
      ],
    );
  }
}
