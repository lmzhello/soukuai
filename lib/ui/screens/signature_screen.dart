import 'dart:io';
import 'dart:ui' as ui;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../state/app_state.dart';

class SignaturePlacementResult {
  const SignaturePlacementResult({
    required this.signaturePngPath,
    required this.pageIndex,
    required this.xRatio,
    required this.yRatio,
    required this.widthRatio,
  });

  final String signaturePngPath;
  final int pageIndex;
  final double xRatio;
  final double yRatio;
  final double widthRatio;
}

class SignatureScreen extends StatefulWidget {
  const SignatureScreen({
    super.key,
    required this.appState,
    required this.inputPath,
    required this.fileName,
  });

  final AppState appState;
  final String inputPath;
  final String fileName;

  @override
  State<SignatureScreen> createState() => _SignatureScreenState();
}

class _SignatureScreenState extends State<SignatureScreen> {
  final List<List<Offset>> _strokes = [];
  Color _penColor = const Color(0xFF111827);
  double _strokeWidth = 4.5;
  bool _includeDateStamp = true;

  // Step 2: Placement on target PDF page
  bool _placingStep = false;
  String? _renderedSigPath;
  Directory? _workDir;
  List<String> _pageThumbPaths = [];
  int _selectedPageIndex = 0;
  double _xRatio = 0.58;
  double _yRatio = 0.78;
  double _widthRatio = 0.28;
  bool _loadingPages = false;

  @override
  void dispose() {
    // Only delete preview thumbnails; if user confirmed, caller owns the signature PNG.
    super.dispose();
  }

  Future<void> _goToPlacementStep() async {
    if (_strokes.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先在下方空白画板手写签名')));
      return;
    }
    setState(() => _loadingPages = true);
    try {
      final workDir = await widget.appState.cacheManager.createJobDir(
        'sig_${const Uuid().v4()}',
      );
      _workDir = workDir;

      final sigPath = p.join(workDir.path, 'signature.png');
      await _exportSignaturePng(sigPath);

      final thumbs = await widget.appState.pdfEngine.renderThumbnails(
        inputPath: widget.inputPath,
        outputDir: p.join(workDir.path, 'thumbs'),
        maxWidth: 500,
      );

      if (!mounted) return;
      setState(() {
        _renderedSigPath = sigPath;
        _pageThumbPaths = thumbs;
        _selectedPageIndex = thumbs.isNotEmpty ? thumbs.length - 1 : 0;
        _placingStep = true;
        _loadingPages = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingPages = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('准备盖章预览失败：$e')));
    }
  }

  Future<void> _exportSignaturePng(String outPath) async {
    const canvasW = 640.0;
    const canvasH = 280.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      const Rect.fromLTWH(0, 0, canvasW, canvasH),
    );

    // Compute bounding box of strokes to normalize signature cleanly.
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;
    for (final stroke in _strokes) {
      for (final pt in stroke) {
        if (pt.dx < minX) minX = pt.dx;
        if (pt.dy < minY) minY = pt.dy;
        if (pt.dx > maxX) maxX = pt.dx;
        if (pt.dy > maxY) maxY = pt.dy;
      }
    }
    final pad = 24.0;
    final dateArea = _includeDateStamp ? 46.0 : 0.0;
    final srcW = (maxX - minX).clamp(1.0, double.infinity);
    final srcH = (maxY - minY).clamp(1.0, double.infinity);
    final availW = canvasW - pad * 2;
    final availH = canvasH - pad * 2 - dateArea;
    final scale = (availW / srcW) < (availH / srcH)
        ? (availW / srcW)
        : (availH / srcH);

    final offsetX = (canvasW - srcW * scale) / 2 - minX * scale;
    final offsetY = (availH - srcH * scale) / 2 + pad - minY * scale;

    final paint = Paint()
      ..color = _penColor
      ..strokeWidth = (_strokeWidth * 1.4).clamp(4.0, 12.0)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in _strokes) {
      if (stroke.length == 1) {
        canvas.drawCircle(
          Offset(stroke.first.dx * scale + offsetX, stroke.first.dy * scale + offsetY),
          paint.strokeWidth / 2,
          paint..style = PaintingStyle.fill,
        );
        paint.style = PaintingStyle.stroke;
      } else {
        final path = Path();
        for (int i = 0; i < stroke.length; i++) {
          final px = stroke[i].dx * scale + offsetX;
          final py = stroke[i].dy * scale + offsetY;
          if (i == 0) {
            path.moveTo(px, py);
          } else {
            path.lineTo(px, py);
          }
        }
        canvas.drawPath(path, paint);
      }
    }

    if (_includeDateStamp) {
      final dateText = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final tp = TextPainter(
        text: TextSpan(
          text: dateText,
          style: TextStyle(
            color: _penColor.withValues(alpha: 0.85),
            fontSize: 28,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset((canvasW - tp.width) / 2, canvasH - dateArea + 4));
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(canvasW.toInt(), canvasH.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(outPath).writeAsBytes(byteData!.buffer.asUint8List());
  }

  void _confirmStamp() {
    final sigPath = _renderedSigPath;
    if (sigPath == null) return;
    Navigator.pop(
      context,
      SignaturePlacementResult(
        signaturePngPath: sigPath,
        pageIndex: _selectedPageIndex,
        xRatio: _xRatio,
        yRatio: _yRatio,
        widthRatio: _widthRatio,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_placingStep) {
      return _buildPlacementView(context);
    }
    return _buildDrawView(context);
  }

  Widget _buildDrawView(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('手写电子签名'),
        actions: [
          TextButton(
            onPressed: _strokes.isEmpty
                ? null
                : () => setState(() => _strokes.clear()),
            child: const Text('重写'),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '请用手指在下方画板签名（透明底防篡改写入 ${widget.fileName}）',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: cs.outlineVariant, width: 1.5),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(15),
                  child: GestureDetector(
                    onPanStart: (d) {
                      setState(() {
                        _strokes.add([d.localPosition]);
                      });
                    },
                    onPanUpdate: (d) {
                      setState(() {
                        _strokes.last.add(d.localPosition);
                      });
                    },
                    child: CustomPaint(
                      painter: _SignaturePadPainter(
                        strokes: _strokes,
                        color: _penColor,
                        strokeWidth: _strokeWidth,
                      ),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('笔色：'),
                ...[
                  const Color(0xFF111827),
                  const Color(0xFF1D4ED8),
                  const Color(0xFFDC2626),
                ].map(
                  (c) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      onTap: () => setState(() => _penColor = c),
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: c,
                        child: _penColor == c
                            ? const Icon(
                                Icons.check,
                                color: Colors.white,
                                size: 16,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                const Text('粗细'),
                SizedBox(
                  width: 110,
                  child: Slider(
                    min: 2.0,
                    max: 9.0,
                    value: _strokeWidth,
                    onChanged: (v) => setState(() => _strokeWidth = v),
                  ),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('签名下方附带今日日期戳'),
              value: _includeDateStamp,
              onChanged: (v) => setState(() => _includeDateStamp = v),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _loadingPages ? null : _goToPlacementStep,
              icon: _loadingPages
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.arrow_forward),
              label: const Text('下一步：拖动调整盖章位置'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlacementView(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasPages = _pageThumbPaths.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('拖动调整签名位置'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            widget.appState.cacheManager.deleteJobDir(_workDir);
            setState(() => _placingStep = false);
          },
        ),
        actions: [
          FilledButton(
            onPressed: _confirmStamp,
            child: const Text('确认盖章'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (hasPages)
              Row(
                children: [
                  const Text('签名页码：'),
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    onPressed: _selectedPageIndex > 0
                        ? () => setState(() => _selectedPageIndex--)
                        : null,
                  ),
                  Text(
                    '第 ${_selectedPageIndex + 1} / ${_pageThumbPaths.length} 页',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _selectedPageIndex < _pageThumbPaths.length - 1
                        ? () => setState(() => _selectedPageIndex++)
                        : null,
                  ),
                ],
              ),
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: 0.707,
                  child: LayoutBuilder(
                    builder: (ctx, constraints) {
                      final boxW = constraints.maxWidth;
                      final boxH = constraints.maxHeight;
                      final sigW = boxW * _widthRatio;
                      final sigH = sigW * (280.0 / 640.0);
                      final left = (_xRatio * boxW).clamp(0.0, boxW - sigW);
                      final top = (_yRatio * boxH).clamp(0.0, boxH - sigH);

                      return Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: cs.outline),
                          boxShadow: const [
                            BoxShadow(color: Colors.black12, blurRadius: 8),
                          ],
                        ),
                        child: Stack(
                          children: [
                            if (hasPages)
                              Positioned.fill(
                                child: Image.file(
                                  File(_pageThumbPaths[_selectedPageIndex]),
                                  fit: BoxFit.fill,
                                ),
                              ),
                            Positioned(
                              left: left,
                              top: top,
                              width: sigW,
                              height: sigH,
                              child: GestureDetector(
                                onPanUpdate: (d) {
                                  setState(() {
                                    _xRatio = ((left + d.delta.dx) / boxW)
                                        .clamp(0.0, 1.0 - _widthRatio);
                                    _yRatio = ((top + d.delta.dy) / boxH)
                                        .clamp(0.0, 1.0 - sigH / boxH);
                                  });
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: cs.primary,
                                      width: 1.5,
                                    ),
                                    color: cs.primary.withValues(alpha: 0.06),
                                  ),
                                  child: _renderedSigPath != null
                                      ? Image.file(
                                          File(_renderedSigPath!),
                                          fit: BoxFit.contain,
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('签名大小'),
                Expanded(
                  child: Slider(
                    min: 0.12,
                    max: 0.60,
                    value: _widthRatio,
                    onChanged: (v) => setState(() => _widthRatio = v),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SignaturePadPainter extends CustomPainter {
  _SignaturePadPainter({
    required this.strokes,
    required this.color,
    required this.strokeWidth,
  });

  final List<List<Offset>> strokes;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in strokes) {
      if (stroke.length == 1) {
        canvas.drawCircle(
          stroke.first,
          strokeWidth / 2,
          paint..style = PaintingStyle.fill,
        );
        paint.style = PaintingStyle.stroke;
      } else {
        final path = Path();
        for (int i = 0; i < stroke.length; i++) {
          if (i == 0) {
            path.moveTo(stroke[i].dx, stroke[i].dy);
          } else {
            path.lineTo(stroke[i].dx, stroke[i].dy);
          }
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePadPainter oldDelegate) => true;
}
