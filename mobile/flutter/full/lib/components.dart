import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'engine.dart';
import 'support.dart';

// Result blocks

enum Verdict { pass, fail, warn }

/// One piece of a result. Screens build a list of blocks; `BlockList` renders them.
sealed class Block {
  const Block();
}

class Note extends Block {
  const Note(this.message);
  final String message;
}

class ErrorBlock extends Block {
  const ErrorBlock(this.error);
  final SDKError error;
}

class VerdictBlock extends Block {
  const VerdictBlock(this.kind, this.title, [this.detail, this.big]);
  final Verdict kind;
  final String title;
  final String? detail;
  final String? big;
}

class Cards extends Block {
  const Cards(this.items);
  final List<(String, String)> items;
}

class Bar extends Block {
  const Bar(this.value);
  final double value;
}

class FaceBlock extends Block {
  const FaceBlock(this.title, this.color, this.chip, this.children);
  final String title;
  final Color color;
  final String? chip;
  final List<Block> children;
}

class TableBlock extends Block {
  const TableBlock(this.headers, this.rows);
  final List<String> headers;
  final List<List<String>> rows;
}

class JsonBlock extends Block {
  const JsonBlock(this.value);
  final Object? value;
}

TextStyle style(double size, {FontWeight weight = FontWeight.w400, Color? color, double? spacing, String? family}) =>
    TextStyle(fontSize: size, fontWeight: weight, color: color ?? Palette.paper, letterSpacing: spacing, fontFamily: family);

BoxDecoration card(Color fill, Color edge, double radius) =>
    BoxDecoration(color: fill, borderRadius: BorderRadius.circular(radius), border: Border.all(color: edge));

class Gap extends StatelessWidget {
  const Gap(this.size, {super.key});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size);
}

Widget spaced(List<Widget> children, [double gap = 12]) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (var i = 0; i < children.length; i++) ...[if (i > 0) Gap(gap), children[i]]],
    );

class BlockList extends StatelessWidget {
  const BlockList(this.blocks, {super.key});
  final List<Block> blocks;
  @override
  Widget build(BuildContext context) => spaced(blocks.map(BlockView.new).toList());
}

class BlockView extends StatelessWidget {
  const BlockView(this.block, {super.key});
  final Block block;

  @override
  Widget build(BuildContext context) {
    final b = block;
    switch (b) {
      case Note():
        return Text(b.message, style: style(14, color: Palette.subtle));
      case ErrorBlock():
        return spaced([
          Container(
            padding: const EdgeInsets.all(12),
            decoration: card(hex(0xfdeeee), hex(0xf2c2c2), 10),
            child: Text(b.error.display, style: style(14, color: hex(0x9b1c1c))),
          ),
          if (b.error.result != null) JSONSection(b.error.result),
        ], 10);
      case VerdictBlock():
        return VerdictView(b.kind, b.title, b.detail, b.big);
      case Cards():
        return CardGrid(b.items);
      case Bar():
        return ScoreBar(b.value);
      case FaceBlock():
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: card(Colors.white, Palette.edge, 12),
          child: spaced([
            Row(children: [
              Container(width: 11, height: 11, decoration: BoxDecoration(color: b.color, shape: BoxShape.circle)),
              const Gap(8),
              Text(b.title, style: style(16, weight: FontWeight.w600)),
              if (b.chip != null) ...[
                const Gap(8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: hex(0xe6efff), borderRadius: BorderRadius.circular(99)),
                  child: Text(b.chip!, style: style(12, weight: FontWeight.w600, color: hex(0x0a3f9c))),
                ),
              ],
            ]),
            BlockList(b.children),
          ], 10),
        );
      case TableBlock():
        return TableView(b.headers, b.rows);
      case JsonBlock():
        return JSONSection(b.value);
    }
  }
}

class VerdictView extends StatelessWidget {
  const VerdictView(this.kind, this.title, this.detail, this.big, {super.key});
  final Verdict kind;
  final String title;
  final String? detail;
  final String? big;

  @override
  Widget build(BuildContext context) {
    final (fg, bg, _) = switch (kind) {
      Verdict.pass => (0x0c6b3d, 0xe9f8f0, 0),
      Verdict.fail => (0x9b1c1c, 0xfdeeee, 0),
      Verdict.warn => (0x8a5200, 0xfff6e6, 0),
    };
    final icon = switch (kind) { Verdict.pass => Icons.check_rounded, Verdict.fail => Icons.close_rounded, Verdict.warn => Icons.priority_high_rounded };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: hex(bg), borderRadius: BorderRadius.circular(20)),
      child: Row(children: [
        Container(
          width: 44, height: 44,
          decoration: BoxDecoration(color: hex(fg), shape: BoxShape.circle),
          child: Icon(icon, color: Colors.white, size: 24),
        ),
        const Gap(14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: style(19, weight: FontWeight.w700, color: hex(fg))),
            if (detail != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(detail!, style: style(13, color: hex(fg).withValues(alpha: 0.85)))),
          ]),
        ),
        if (big != null) Padding(padding: const EdgeInsets.only(left: 8), child: Text(big!, style: style(22, weight: FontWeight.w700, color: hex(fg)))),
      ]),
    );
  }
}

class CardGrid extends StatelessWidget {
  const CardGrid(this.items, {super.key});
  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += 2) {
      Widget cell((String, String) item) => Expanded(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: card(hex(0xf7faff), hex(0xdbe6f3), 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.$1.toUpperCase(), style: style(11, color: Palette.subtle, spacing: 0.4)),
                const Gap(2),
                Text(item.$2, style: style(14, weight: FontWeight.w700)),
              ]),
            ),
          );
      rows.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          cell(items[i]),
          const Gap(8),
          if (i + 1 < items.length) cell(items[i + 1]) else const Expanded(child: SizedBox()),
        ]),
      ));
    }
    return spaced(rows, 8);
  }
}

class ScoreBar extends StatelessWidget {
  const ScoreBar(this.value, {super.key});
  final double value;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: 7, backgroundColor: hex(0xe3ebf6), color: hex(0x0a52d6)),
      );
}

class TableView extends StatelessWidget {
  const TableView(this.headers, this.rows, {super.key});
  final List<String> headers;
  final List<List<String>> rows;
  @override
  Widget build(BuildContext context) => spaced([
        if (headers.isNotEmpty) ...[
          Row(children: [for (final h in headers) Expanded(child: Text(h, style: style(12, weight: FontWeight.w600, color: Palette.subtle)))]),
          Divider(height: 1, color: Palette.edge),
        ],
        for (final row in rows) Row(children: [for (final c in row) Expanded(child: Text(c, style: style(14)))]),
      ], 8);
}

class CodeBox extends StatelessWidget {
  const CodeBox(this.value, {super.key});
  final String value;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: hex(0x0f2236), borderRadius: BorderRadius.circular(10)),
        child: SelectableText(value, style: style(12, color: hex(0xd9e8ff), family: 'monospace')),
      );
}

class JSONSection extends StatefulWidget {
  const JSONSection(this.value, {super.key});
  final Object? value;
  @override
  State<JSONSection> createState() => _JSONSectionState();
}

class _JSONSectionState extends State<JSONSection> {
  bool open = false;
  @override
  Widget build(BuildContext context) => spaced([
        InkWell(
          onTap: () => setState(() => open = !open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text('${open ? '▾' : '▸'} Response JSON', style: style(14, weight: FontWeight.w600, color: hex(0x0642aa))),
          ),
        ),
        if (open) CodeBox(prettyJSON(widget.value)),
      ], 8);
}

// Layout

class Panel extends StatelessWidget {
  const Panel({this.title, required this.children, super.key});
  final String? title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (title != null) Padding(padding: const EdgeInsets.only(left: 4, bottom: 10), child: Text(title!, style: style(20, weight: FontWeight.w700, spacing: -0.3))),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(color: Palette.paper.withValues(alpha: 0.05), blurRadius: 14, offset: const Offset(0, 6))],
          ),
          child: spaced(children),
        ),
      ]);
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton(this.title, {this.busy = false, this.enabled = true, required this.onPressed, super.key});
  final String title;
  final bool busy;
  final bool enabled;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: enabled && !busy ? const LinearGradient(colors: [Color(0xff0a52d6), Color(0xff00b8f0)]) : null,
          color: enabled && !busy ? null : hex(0xe1e7f2),
          borderRadius: BorderRadius.circular(99),
        ),
        child: FilledButton(
          onPressed: busy || !enabled ? null : onPressed,
          style: FilledButton.styleFrom(
              backgroundColor: Colors.transparent, disabledBackgroundColor: Colors.transparent, shadowColor: Colors.transparent,
              foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
          child: Text(busy ? 'Processing…' : title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      );
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton(this.title, {this.enabled = true, required this.onPressed, super.key});
  final String title;
  final bool enabled;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: enabled ? onPressed : null,
        style: TextButton.styleFrom(
          foregroundColor: hex(0x0642aa),
          backgroundColor: Palette.signal.withValues(alpha: 0.08),
          minimumSize: const Size.fromHeight(52),
          shape: const StadiumBorder(),
        ),
        child: Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
      );
}

Widget pair(Widget a, Widget b) => Row(children: [Expanded(child: a), const Gap(10), Expanded(child: b)]);

// Photos

class Mark {
  const Mark(this.box, this.label, this.color, [this.points = const []]);
  final Rect box;
  final String? label;
  final Color color;
  final List<Offset> points;
}

/// A photo with face boxes, landmarks, and labels drawn on it.
class PhotoStage extends StatelessWidget {
  const PhotoStage(this.photo, {this.overlays = const [], required this.hint, this.onPick, super.key});
  final Photo? photo;
  final List<Mark> overlays;
  final String hint;
  final void Function(List<Photo>)? onPick;

  @override
  Widget build(BuildContext context) {
    final p = photo;
    final framed = CustomPaint(
      foregroundPainter: _Dashed(hex(0xb9cde6)),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xfff1f6ff), Color(0xffe6f4ff)]),
          borderRadius: BorderRadius.circular(20),
        ),
        child: p == null
            ? ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 200),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                        width: 64, height: 64,
                        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xff0036f0), Color(0xff00e5ff)])),
                        child: const Icon(Icons.face_retouching_natural_rounded, color: Colors.white, size: 32),
                      ),
                      const Gap(12),
                      Text(hint, textAlign: TextAlign.center, style: style(14, color: Palette.subtle)),
                      if (onPick != null) ...[
                        const Gap(12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                          decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xff0036f0), Color(0xff00b8f0)]), borderRadius: BorderRadius.circular(99)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.photo_camera_rounded, color: Colors.white, size: 16),
                            const Gap(8),
                            Text('Tap to add a photo', style: style(14, weight: FontWeight.w600, color: Colors.white)),
                          ]),
                        ),
                      ],
                    ]),
                  ),
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: AspectRatio(
                    aspectRatio: p.width / p.height,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: CustomPaint(
                        foregroundPainter: _Marks(p, overlays),
                        child: Image.memory(p.jpeg, fit: BoxFit.contain, gaplessPlayback: true),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
    final stage = p == null && onPick != null
        ? GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => pickPhotos(context, 1, onPick!), child: framed)
        : framed;
    if (onPick == null) return stage;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true): () async {
          final bytes = await pasteImage();
          final photo = bytes == null ? null : await Photo.load(bytes);
          if (photo != null) onPick!([photo]);
        },
        const SingleActivator(LogicalKeyboardKey.keyV, control: true): () async {
          final bytes = await pasteImage();
          final photo = bytes == null ? null : await Photo.load(bytes);
          if (photo != null) onPick!([photo]);
        },
      },
      child: Focus(autofocus: true, child: stage),
    );
  }
}

class _Marks extends CustomPainter {
  _Marks(this.photo, this.overlays);
  final Photo photo;
  final List<Mark> overlays;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / photo.width;
    final line = math.max(2.0, size.width / 320);
    for (final item in overlays) {
      final rect = Rect.fromLTWH(item.box.left * scale, item.box.top * scale, item.box.width * scale, item.box.height * scale);
      canvas.drawRect(rect, Paint()..color = item.color..style = PaintingStyle.stroke..strokeWidth = line);
      for (final p in item.points) {
        canvas.drawCircle(Offset(p.dx * scale, p.dy * scale), line, Paint()..color = item.color);
      }
      final label = item.label;
      if (label != null) {
        final painter = TextPainter(
          text: TextSpan(text: label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
          textDirection: TextDirection.ltr,
        )..layout();
        final left = math.max(0.0, math.min(rect.left - line / 2, size.width - painter.width - 8));
        final tag = Rect.fromLTWH(left, math.max(0, rect.top - painter.height - 4), painter.width + 8, painter.height + 4);
        canvas.drawRect(tag, Paint()..color = item.color);
        painter.paint(canvas, Offset(tag.left + 4, tag.top + 2));
      }
    }
  }

  @override
  bool shouldRepaint(_Marks old) => old.photo != photo || old.overlays != overlays;
}

class _Dashed extends CustomPainter {
  _Dashed(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(20)));
    final paint = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, math.min(d + 5, metric.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => old.color != color;
}

final _picker = ImagePicker();

/// Offers the camera, the photo library, and the clipboard, and hands over up to `limit` photos upright and downscaled.
Future<void> pickPhotos(BuildContext context, int limit, void Function(List<Photo>) onPick) async {
  Future<void> load(List<XFile> files) async {
    final messenger = ScaffoldMessenger.of(context);
    if (files.isEmpty) return;
    try {
      final photos = <Photo>[];
      for (final file in files.take(limit)) {
        final photo = await Photo.load(await file.readAsBytes());
        if (photo != null) photos.add(photo);
      }
      if (photos.length == files.take(limit).length) {
        onPick(photos);
      } else {
        messenger.showSnackBar(const SnackBar(content: Text('This file is not an image the app can read.')));
      }
    } on PlatformException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message ?? error.code)));
    }
  }

  final source = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (context) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Align(alignment: Alignment.centerLeft, child: Text(limit > 1 ? 'Add up to $limit photos' : 'Add a photo', style: style(18, weight: FontWeight.w700))),
        ),
        ListTile(leading: Icon(Icons.photo_camera_rounded, color: hex(0x0a52d6)), title: const Text('Take photo'), subtitle: const Text('Use the camera'), onTap: () => Navigator.pop(context, 'camera')),
        ListTile(leading: Icon(Icons.photo_library_rounded, color: hex(0x0a52d6)), title: const Text('Photo library'), subtitle: Text(limit > 1 ? 'Choose from your photos and albums' : 'Choose from your photos'), onTap: () => Navigator.pop(context, 'gallery')),
        ListTile(leading: Icon(Icons.content_paste_rounded, color: hex(0x0a52d6)), title: const Text('Paste'), subtitle: const Text('Use a photo copied to the clipboard'), onTap: () => Navigator.pop(context, 'paste')),
      ]),
    ),
  );
  if (source == null || !context.mounted) return;
  if (source == 'camera') {
    final file = await _picker.pickImage(source: ImageSource.camera, requestFullMetadata: false);
    if (context.mounted && file != null) await load([file]);
    return;
  }
  if (source == 'paste') {
    final bytes = await pasteImage();
    final photo = bytes == null ? null : await Photo.load(bytes);
    if (!context.mounted) return;
    if (photo == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copy a photo, then paste it.')));
    } else {
      onPick([photo]);
    }
    return;
  }
  final files = limit > 1
      ? await _picker.pickMultiImage(limit: limit, requestFullMetadata: false)
      : [await _picker.pickImage(source: ImageSource.gallery, requestFullMetadata: false)].whereType<XFile>().toList();
  if (context.mounted) await load(files);
}

/// Picks one photo, or several when `limit` is above one, and hands them over upright and downscaled.
class PhotoButton extends StatelessWidget {
  const PhotoButton(this.title, {this.limit = 1, required this.onPick, super.key});
  final String title;
  final int limit;
  final void Function(List<Photo>) onPick;

  @override
  Widget build(BuildContext context) => SecondaryButton(title, onPressed: () => pickPhotos(context, limit, onPick));
}

/// Runs `work`, shows progress, and turns a thrown error into an error block.
Future<void> perform(void Function(bool) setBusy, void Function(List<Block>) setOutput, Future<List<Block>> Function() work) async {
  setBusy(true);
  setOutput(const [Note('Running on the Identixia engine…')]);
  try {
    final blocks = await work();
    setOutput(blocks);
    final verdict = blocks.whereType<VerdictBlock>().firstOrNull;
    if (verdict != null) verdict.kind == Verdict.pass ? HapticFeedback.mediumImpact() : HapticFeedback.heavyImpact();
  } catch (error) {
    setOutput([ErrorBlock(asSDKError(error))]);
    HapticFeedback.heavyImpact();
  }
  setBusy(false);
}
