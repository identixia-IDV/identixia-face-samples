import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'components.dart';
import 'engine.dart';
import 'support.dart';

typedef Analysis = ({List<Mark> overlays, List<Block> blocks});

/// The photo, its picker, and the run button, above a result panel.
class PhotoTool extends StatefulWidget {
  const PhotoTool({required this.hint, required this.intro, required this.runTitle, required this.run, this.extra, super.key});
  final String hint;
  final String intro;
  final String runTitle;
  final Future<Analysis> Function(Photo photo) run;
  final Widget? extra;

  @override
  State<PhotoTool> createState() => _PhotoToolState();
}

class _PhotoToolState extends State<PhotoTool> {
  Photo? photo;
  List<Mark> overlays = const [];
  List<Block> output = const [];
  bool busy = false;

  void _run() {
    final p = photo;
    if (p == null) return;
    perform((b) => setState(() => busy = b), (o) => setState(() => output = o), () async {
      final result = await widget.run(p);
      if (mounted) setState(() => overlays = result.overlays);
      return result.blocks;
    });
  }

  @override
  Widget build(BuildContext context) => spaced([
        Panel(children: [
          if (widget.extra != null) widget.extra!,
          PhotoStage(photo, overlays: overlays, hint: widget.hint, onPick: (p) => setState(() {
            photo = p.first;
            overlays = const [];
            output = [Note(widget.intro)];
          })),
          pair(
            PhotoButton('Choose photo', onPick: (p) => setState(() {
              photo = p.first;
              overlays = const [];
              output = [Note(widget.intro)];
            })),
            PrimaryButton(widget.runTitle, busy: busy, enabled: photo != null, onPressed: _run),
          ),
        ]),
        Panel(title: 'Result', children: [BlockList(output.isEmpty ? [Note(widget.intro)] : output)]),
      ], 14);
}

class FilterNote extends StatelessWidget {
  const FilterNote({required this.quality, required this.openSettings, super.key});
  final bool quality;
  final VoidCallback openSettings;

  @override
  Widget build(BuildContext context) {
    final on = quality ? Fields.pickedQuality : Fields.pickedAttributes;
    final label = quality ? 'Measures${Fields.family == 'server' ? ' (method ${Fields.qualityMethod})' : ''}' : 'Attributes';
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '$label: ${on.isEmpty ? 'none selected' : on.map(readable).join(', ')}. '),
        TextSpan(
          text: 'Change in Settings',
          style: TextStyle(color: hex(0x0642aa), fontWeight: FontWeight.w600),
          recognizer: TapGestureRecognizer()..onTap = openSettings,
        ),
      ]),
      style: style(13, color: Palette.subtle),
    );
  }
}

JSON imageInput(Photo p) => {'media': {'image': {'base64': p.base64}}};

// Face Detection

class DetectScreen extends StatelessWidget {
  const DetectScreen({super.key});

  Future<Analysis> _run(Photo p) async {
    final engine = Engine.instance;
    final det = await engine.call('detectFaces', {'input': imageInput(p), 'options': {'maxFaces': Store.maxFaces}});
    final faces = list(dict(det['result'])['faces']).map((f) => {...dict(f)}).toList();
    void merge(JSON response, String key) {
      for (final item in list(dict(response['result'])['faces']).map(dict)) {
        for (final f in faces) {
          if (text(f['faceId']) == text(item['faceId'])) f[key] = item[key];
        }
      }
    }

    if (engine.has('getFaceLandmarks') && faces.isNotEmpty) {
      merge(await engine.call('getFaceLandmarks', {'input': imageInput(p), 'options': Store.faceOptions, 'fields': ['faces.boundingBox', 'faces.landmarks']}), 'landmarks');
    }
    if (engine.has('estimateHeadPose') && faces.isNotEmpty) {
      merge(await engine.call('estimateHeadPose', {'input': imageInput(p), 'options': Store.faceOptions, 'fields': ['faces.headPose']}), 'headPose');
    }
    final overlays = <Mark>[];
    for (var i = 0; i < faces.length; i++) {
      final box = boxOf(faces[i]);
      if (box == null) continue;
      final points = [
        for (final pt in list(dict(faces[i]['landmarks'])['points']).map(dict))
          if (number(pt['x']) != null && number(pt['y']) != null) Offset(number(pt['x'])!, number(pt['y'])!),
      ];
      overlays.add(Mark(box, text(faces[i]['faceId']), faceColor(i), points));
    }
    final orientation = text(dict(det['result'])['orientation']) ?? 'NORMAL';
    final blocks = <Block>[
      VerdictBlock(faces.isEmpty ? Verdict.warn : Verdict.pass, faces.isEmpty ? 'No face detected' : '${plural(faces.length, 'face')} detected', 'Orientation $orientation'),
    ];
    for (var i = 0; i < faces.length; i++) {
      final f = faces[i];
      final pose = dict(f['headPose']);
      final cards = <(String, String)>[('Confidence', pct(number(f['confidence'])))];
      final box = boxOf(f);
      if (box != null) cards.add(('Box', '${box.width.round()}×${box.height.round()}'));
      if (pose.isNotEmpty) {
        cards.addAll([('Yaw', '${fix(number(pose['yaw']), 1)}°'), ('Pitch', '${fix(number(pose['pitch']), 1)}°'), ('Roll', '${fix(number(pose['roll']), 1)}°')]);
      }
      final points = list(dict(f['landmarks'])['points']);
      if (points.isNotEmpty) cards.add(('Landmarks', '${points.length} points'));
      blocks.add(FaceBlock(text(f['faceId']) ?? 'f${i + 1}', faceColor(i), null, [Cards(cards)]));
    }
    blocks.add(JsonBlock(det));
    return (overlays: overlays, blocks: blocks);
  }

  @override
  Widget build(BuildContext context) => PhotoTool(
        hint: 'Select a photo with one or more faces.',
        intro: 'Detection finds every face and reports its box, confidence, landmarks, and head pose.',
        runTitle: 'Detect faces',
        run: _run,
      );
}

// Quality

class QualityScreen extends StatelessWidget {
  const QualityScreen({required this.openSettings, super.key});
  final VoidCallback openSettings;

  Future<Analysis> _run(Photo p) async {
    final fields = Fields.qualityFields;
    if (fields.isEmpty) throw SDKError('No quality measure is selected. Choose measures in Settings.');
    final watch = Stopwatch()..start();
    final r = await Engine.instance.call('assessFaceQuality', {
      'input': imageInput(p),
      'options': {...Store.faceOptions, ...Fields.qualityOptions},
      'fields': fields,
    });
    final ms = watch.elapsedMilliseconds;
    final faces = list(dict(r['result'])['faces']).map(dict).toList();
    double? best(JSON f) => number(dict(f['quality'])['bestShot']);
    Color tint(JSON f, int i) {
      final b = best(f);
      return b == null ? faceColor(i) : (b >= Store.bestShot ? Palette.pass : Palette.retake);
    }

    final overlays = <Mark>[];
    for (var i = 0; i < faces.length; i++) {
      final box = boxOf(faces[i]);
      final b = best(faces[i]);
      if (box != null) overlays.add(Mark(box, b == null ? text(faces[i]['faceId']) : '${text(faces[i]['faceId']) ?? ''} · ${pct(b)}', tint(faces[i], i)));
    }
    var detail = '${Fields.pickedQuality.map(readable).join(', ')} · $ms ms';
    if (faces.any((f) => best(f) != null)) detail += ' · best shot of ${pct(Store.bestShot)} or more is suitable for enrollment';
    final blocks = <Block>[
      VerdictBlock(faces.isEmpty ? Verdict.warn : Verdict.pass, faces.isEmpty ? 'No face detected' : '${plural(faces.length, 'face')} graded', detail),
    ];
    for (var i = 0; i < faces.length; i++) {
      final f = faces[i];
      final q = dict(f['quality']);
      final pose = f['headPose'] != null ? dict(f['headPose']) : dict(q['angles']);
      final cards = <(String, String)>[];
      final b = best(f);
      if (b != null) cards.add(('Best shot', pct(b)));
      if (q['blurriness'] != null) cards.add(('Blur', pct(number(q['blurriness']))));
      if (q['blur'] != null) cards.add(('Blur', fix(number(q['blur']))));
      if (q['overexposure'] != null) cards.add(('Overexposed', pct(number(q['overexposure']))));
      if (q['underexposure'] != null) cards.add(('Underexposed', pct(number(q['underexposure']))));
      if (q['brightness'] != null) cards.add(('Brightness', fix(number(q['brightness']))));
      if (q['noise'] != null) cards.add(('Noise', fix(number(q['noise']))));
      if (q['eyesClosed'] is Map) {
        final eyes = dict(q['eyesClosed']);
        cards.add(('Eyes closed', 'L ${pct(number(eyes['left']))} · R ${pct(number(eyes['right']))}'));
      }
      if (q['occludedZones'] != null) cards.add(('Occluded zones', '${list(q['occludedZones']).length}'));
      if (pose.isNotEmpty) cards.add(('Yaw / pitch', '${fix(number(pose['yaw']), 1)}° / ${fix(number(pose['pitch']), 1)}°'));
      blocks.add(FaceBlock(text(f['faceId']) ?? 'f${i + 1}', tint(f, i), b == null ? null : (b >= Store.bestShot ? 'Enrollment ready' : 'Retake'), [
        Cards(cards),
        if (b != null) Bar(b),
      ]));
    }
    blocks.add(JsonBlock(r));
    return (overlays: overlays, blocks: blocks);
  }

  @override
  Widget build(BuildContext context) => PhotoTool(
        hint: 'Select a photo to grade every face for enrollment.',
        intro: 'Quality scores each face for best-shot selection, blur, exposure, closed eyes, occlusion, and pose.',
        runTitle: 'Assess quality',
        extra: FilterNote(quality: true, openSettings: openSettings),
        run: _run,
      );
}

// Attributes & Age

class AttributesScreen extends StatelessWidget {
  const AttributesScreen({required this.openSettings, super.key});
  final VoidCallback openSettings;

  bool get selectable => Engine.instance.has('analyzeFaces') || Engine.instance.has('getFaceAttributes');

  Future<Analysis> _run(Photo p) async {
    final engine = Engine.instance;
    await requireBestShot(p);
    final fields = ['faces.boundingBox', ...Fields.attributeFields];
    if (selectable && fields.length == 1) throw SDKError('No attribute is selected. Choose attributes in Settings.');
    final watch = Stopwatch()..start();
    final r = selectable
        ? await engine.call(engine.has('analyzeFaces') ? 'analyzeFaces' : 'getFaceAttributes', {
            'input': imageInput(p),
            'options': {...Store.faceOptions, ...Fields.attributeOptions},
            'fields': fields,
          })
        : await engine.call('estimateAge', {'input': imageInput(p), 'options': Store.faceOptions});
    final ms = watch.elapsedMilliseconds;
    final result = dict(r['result']);
    final faces = list(result['faces']).map(dict).toList();
    double? age(JSON f) {
      final a = dict(f['attributes']);
      return number(f['estimatedAgeYears']) ??
          number(a['age']) ??
          number(dict(a['demographics'])['age']) ??
          (faces.length == 1 ? number(result['estimatedAgeYears']) : null);
    }

    final overlays = <Mark>[];
    for (var i = 0; i < faces.length; i++) {
      final box = boxOf(faces[i]);
      final years = age(faces[i]);
      if (box != null) overlays.add(Mark(box, '${text(faces[i]['faceId']) ?? ''}${years == null ? '' : ' · ${years.round()} y'}', faceColor(i)));
    }
    final detail = <String>[
      if (selectable) Fields.pickedAttributes.map(readable).join(', '),
      if (number(result['estimatedAgeYears']) != null) 'Largest face ${fix(number(result['estimatedAgeYears']), 1)} years',
      '$ms ms',
    ];
    final blocks = <Block>[
      VerdictBlock(faces.isEmpty ? Verdict.warn : Verdict.pass, faces.isEmpty ? 'No face detected' : '${plural(faces.length, 'face')} analyzed', detail.join(' · ')),
    ];
    final order = Fields.allAttributes;
    int rank(String key) {
      final x = order.indexOf(key);
      return x < 0 ? 99 : x;
    }

    for (var i = 0; i < faces.length; i++) {
      final f = faces[i];
      final a = {...dict(f['attributes'])};
      if (a['demographics'] is Map) {
        final demo = dict(a['demographics']);
        a['gender'] ??= demo['gender'];
        a['ethnicity'] ??= demo['ethnicity'];
        a.remove('demographics');
      }
      a.remove('age');
      final cards = <(String, String)>[];
      final years = age(f);
      if (years != null) cards.add(('Age', '${fix(years, 1)} years'));
      final keys = a.keys.where((k) => a[k] != null).toList()
        ..sort((x, y) => rank(x) != rank(y) ? rank(x).compareTo(rank(y)) : x.compareTo(y));
      for (final k in keys) {
        cards.add((readable(k), valueText(a[k])));
      }
      blocks.add(FaceBlock(text(f['faceId']) ?? 'f${i + 1}', faceColor(i), null, [Cards(cards)]));
    }
    blocks.add(JsonBlock(r));
    return (overlays: overlays, blocks: blocks);
  }

  @override
  Widget build(BuildContext context) => PhotoTool(
        hint: 'Select a photo to estimate age and attributes for every face.',
        intro: 'Estimates age and reads attributes such as gender, glasses, facial hair, headwear, mask, and expression.',
        runTitle: 'Analyze faces',
        extra: selectable ? FilterNote(quality: false, openSettings: openSettings) : null,
        run: _run,
      );
}

// Age verification

class AgeScreen extends StatelessWidget {
  const AgeScreen({super.key});

  Future<Analysis> _run(Photo p) async {
    final minimum = Store.minimumAge;
    await requireBestShot(p);
    final watch = Stopwatch()..start();
    final r = await Engine.instance.call('estimateAge', {'input': imageInput(p), 'options': Store.faceOptions});
    final ms = watch.elapsedMilliseconds;
    final result = dict(r['result']);
    final faces = list(result['faces']).map(dict).toList();
    double? age(JSON f) {
      final a = dict(f['attributes']);
      return number(f['estimatedAgeYears']) ??
          number(a['age']) ??
          number(dict(a['demographics'])['age']) ??
          (faces.length == 1 ? number(result['estimatedAgeYears']) : null);
    }

    JSON? largest;
    for (final f in faces) {
      final box = boxOf(f);
      if (box == null) continue;
      final area = box.width * box.height;
      final best = largest == null ? null : boxOf(largest);
      if (best == null || area > best.width * best.height) largest = f;
    }
    final years = largest == null ? number(result['estimatedAgeYears']) : age(largest) ?? number(result['estimatedAgeYears']);
    final overlays = <Mark>[
      for (var i = 0; i < faces.length; i++)
        if (boxOf(faces[i]) != null)
          Mark(boxOf(faces[i])!, '${text(faces[i]['faceId']) ?? ''}${age(faces[i]) == null ? '' : ' · ${age(faces[i])!.round()} y'}', faceColor(i)),
    ];
    if (years == null) {
      return (
        overlays: overlays,
        blocks: [
          VerdictBlock(Verdict.warn, faces.isEmpty ? 'No face detected' : 'Age not estimated', 'Use one clear, frontal face. $ms ms'),
          JsonBlock(r),
        ],
      );
    }
    final pass = years >= minimum;
    return (
      overlays: overlays,
      blocks: [
        VerdictBlock(pass ? Verdict.pass : Verdict.fail, pass ? 'Age check passed' : 'Age check failed',
            'Estimated ${fix(years, 1)} years · minimum $minimum · $ms ms', '${years.round()}'),
        const Note('This is an age estimate from the face, not a check of an identity document.'),
        JsonBlock(r),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PhotoTool(
        hint: 'Select a photo with one face.',
        intro: 'Estimates the age of the largest face and compares it with the minimum age in Settings.',
        runTitle: 'Verify age',
        run: _run,
      );
}
