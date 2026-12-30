import 'dart:convert';

import 'package:flutter/material.dart';

import 'analysis.dart';
import 'components.dart';
import 'engine.dart';
import 'support.dart';

Future<JSON> ensureGallery() async {
  final engine = Engine.instance;
  final galleryId = Store.galleryId;
  try {
    return dict((await engine.call('getGalleryStatus', {'input': {'galleryId': galleryId}}))['result']);
  } on SDKError catch (error) {
    if (error.code != 'not_found') rethrow;
    await engine.call('createGallery', {'input': {'galleryId': galleryId}});
    return dict((await engine.call('getGalleryStatus', {'input': {'galleryId': galleryId}}))['result']);
  }
}

JSON subject(Photo p) => {'subject': {'image': {'base64': p.base64}}};

/// The gallery of products without server gallery operations, kept on this device: each person keeps one
/// enrollment photo (at most 480 px). Identification compares the probe with every enrolled photo, which gives
/// the calibrated similarity of every face in the probe.
class LocalGallery {
  static bool get active => !Engine.instance.has('createGallery') && Engine.instance.has('compareFaces');
  static List<JSON> get items => list(jsonDecode(Store.string('localGallery', '[]'))).map(dict).toList();
  static set items(List<JSON> value) => Store.setString('localGallery', jsonEncode(value));

  static Future<String> enroll(String display, Photo photo) async {
    await requireBestShot(photo);
    final faces = list(dict((await Engine.instance.call('detectFaces', {'input': {'image': {'base64': photo.base64}}}))['result'])['faces']);
    if (faces.isEmpty) throw SDKError('No face was found in this photo.');
    if (faces.length > 1) throw SDKError('Use a photo with only this person in it.');
    final small = await Photo.load(photo.jpeg, maxSide: 480, quality: 90);
    final id = 'local-${DateTime.now().millisecondsSinceEpoch}';
    items = [...items, {'templateId': id, 'subjectId': slug(display), 'photo': small?.base64 ?? photo.base64}];
    return id;
  }

  static void remove(String templateId) => items = items.where((i) => i['templateId'] != templateId).toList();
  static void clear() => items = [];

  /// A response shaped like identifyFace: result.faces[].candidates[], best first.
  static Future<JSON> identify(Photo probe) async {
    final faces = <String, JSON>{};
    final candidates = <String, List<JSON>>{};
    for (final item in items) {
      final r = await Engine.instance.call('compareFaces', {
        'input': {'probe': subject(probe), 'reference': {'subject': {'image': {'base64': item['photo']}}}},
        'options': {...Store.faceOptions, 'faceSelection': 'all'},
      });
      final res = dict(r['result']);
      for (final f in list(dict(res['faces'])['probe']).map(dict)) {
        faces.putIfAbsent(text(f['faceId']) ?? 'f1', () => f);
      }
      final pairs = list(res['pairs']).map(dict).toList();
      final scores = <String, double>{};
      for (final pair in pairs.isEmpty ? [res] : pairs) {
        final face = text(pair['probeFaceId']) ?? 'f1';
        final score = scoreOf(pair['similarityScore']) ?? 0;
        if (score > (scores[face] ?? -1)) scores[face] = score;
      }
      scores.forEach((face, score) => (candidates[face] ??= []).add({
            'templateId': item['templateId'],
            'subjectId': item['subjectId'],
            'similarityScore': {'value': score},
          }));
    }
    double score(JSON c) => scoreOf(c['similarityScore']) ?? 0;
    return {
      'result': {
        'faces': [
          for (final entry in faces.entries)
            {...entry.value, 'candidates': ((candidates[entry.key] ?? [])..sort((a, b) => score(b).compareTo(score(a)))).take(5).toList()},
        ],
      },
    };
  }
}

// 1:1 Verification

class VerifyScreen extends StatefulWidget {
  const VerifyScreen({super.key});
  @override
  State<VerifyScreen> createState() => _VerifyScreenState();
}

class _VerifyScreenState extends State<VerifyScreen> {
  static const intro = 'Every face in the probe is compared with every face in the reference. The best pair decides the result.';
  Photo? probe, reference;
  List<Mark> probeMarks = const [], referenceMarks = const [];
  List<Block> output = const [];
  bool busy = false;

  void _run() {
    final p = probe, r0 = reference;
    if (p == null || r0 == null) return;
    perform((b) => setState(() => busy = b), (o) => setState(() => output = o), () async {
      final engine = Engine.instance;
      await requireBestShot(p, 'The probe');
      await requireBestShot(r0, 'The reference');
      final op = engine.has('verifyFace') ? 'verifyFace' : 'compareFaces';
      final threshold = Store.threshold;
      final options = {...Store.faceOptions, if (op == 'verifyFace') ...{'policy': 'verify.selfie.v1', 'threshold': threshold}};
      final r = await engine.call(op, {'input': {'probe': subject(p), 'reference': subject(r0)}, 'options': options});
      final res = dict(r['result']);
      final score = scoreOf(res['similarityScore']) ?? 0;
      final decision = dict(res['decision']);
      final pass = decision.isEmpty ? score >= threshold : text(decision['verdict']) == 'pass';
      List<Mark> marks(Object? faces, String? best) => [
            for (final f in list(faces).map(dict))
              if (boxOf(f) != null)
                Mark(boxOf(f)!, text(f['faceId']), text(f['faceId']) == best ? (pass ? Palette.pass : Palette.fail) : hex(0x8aa0b8)),
          ];
      final faces = dict(res['faces']);
      setState(() {
        probeMarks = marks(faces['probe'], text(res['probeFaceId']));
        referenceMarks = marks(faces['reference'], text(res['referenceFaceId']));
      });
      final blocks = <Block>[
        VerdictBlock(pass ? Verdict.pass : Verdict.fail, pass ? 'Same person' : 'Different people',
            'Best pair ${text(res['probeFaceId']) ?? 'f1'} ↔ ${text(res['referenceFaceId']) ?? 'f1'} · threshold ${fix(number(decision['threshold']) ?? threshold)}', pct(score)),
        Bar(score),
      ];
      final pairs = list(res['pairs']).map(dict).toList();
      if (pairs.length > 1) {
        blocks.add(TableBlock(['Probe', 'Reference', 'Similarity', 'Result'], [
          for (final pr in pairs)
            () {
              final s = scoreOf(pr['similarityScore']) ?? 0;
              final ok = pr['verdict'] != null ? text(pr['verdict']) == 'pass' : s >= threshold;
              return [text(pr['probeFaceId']) ?? '', text(pr['referenceFaceId']) ?? '', pct(s), ok ? 'Match' : 'No match'];
            }(),
        ]));
      }
      blocks.add(JsonBlock(r));
      return blocks;
    });
  }

  @override
  Widget build(BuildContext context) => spaced([
        Panel(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: spaced([
                PhotoStage(probe, overlays: probeMarks, hint: 'Probe photo, such as a selfie.', onPick: (p) => setState(() {
                  probe = p.first;
                  probeMarks = const [];
                })),
                PhotoButton('Probe photo', onPick: (p) => setState(() {
                  probe = p.first;
                  probeMarks = const [];
                })),
              ], 8),
            ),
            const Gap(10),
            Expanded(
              child: spaced([
                PhotoStage(reference, overlays: referenceMarks, hint: 'Reference photo, such as an ID portrait.', onPick: (p) => setState(() {
                  reference = p.first;
                  referenceMarks = const [];
                })),
                PhotoButton('Reference photo', onPick: (p) => setState(() {
                  reference = p.first;
                  referenceMarks = const [];
                })),
              ], 8),
            ),
          ]),
          PrimaryButton('Verify', busy: busy, enabled: probe != null && reference != null, onPressed: _run),
        ]),
        Panel(title: 'Result', children: [BlockList(output.isEmpty ? const [Note(intro)] : output)]),
      ], 14);
}

// 1:N Identification

class IdentifyScreen extends StatelessWidget {
  const IdentifyScreen({super.key});

  Future<Analysis> _run(Photo p) async {
    final engine = Engine.instance;
    await requireBestShot(p);
    final local = LocalGallery.active;
    final count = local ? LocalGallery.items.length : number((await ensureGallery())['count']) ?? 0;
    if (count == 0) throw SDKError('The gallery is empty. Enroll people in the Gallery tab first.');
    final threshold = Store.threshold;
    final JSON r;
    if (local) {
      r = await LocalGallery.identify(p);
    } else {
      r = await engine.call(engine.has('identifyFace') ? 'identifyFace' : 'searchFaces', {
        'input': {'probe': subject(p), 'galleryId': Store.galleryId},
        'options': {...Store.faceOptions, 'topK': 5, 'rankBy': 'similarity', 'policy': 'verify.selfie.v1', 'threshold': threshold},
      });
    }
    final faces = list(dict(r['result'])['faces']).map(dict).toList();
    final names = Store.names;
    String who(JSON c) => names[text(c['templateId']) ?? ''] ?? text(c['subjectId']) ?? 'Unknown';
    JSON? top(JSON f) => list(f['candidates']).isEmpty ? null : dict(list(f['candidates']).first);
    double best(JSON f) => scoreOf(top(f)?['similarityScore']) ?? 0;

    final overlays = <Mark>[
      for (final f in faces)
        if (boxOf(f) != null)
          top(f) != null && best(f) >= threshold
              ? Mark(boxOf(f)!, '${who(top(f)!)} · ${pct(best(f))}', Palette.pass)
              : Mark(boxOf(f)!, 'Unknown', Palette.fail),
    ];
    final known = faces.where((f) => best(f) >= threshold).length;
    final blocks = <Block>[
      VerdictBlock(known > 0 ? Verdict.pass : Verdict.fail, known > 0 ? '$known of ${plural(faces.length, 'face')} identified' : 'No enrolled person found',
          '${local ? 'Gallery on this device' : 'Gallery ${Store.galleryId}'} · ${plural(count.toInt(), local ? 'person' : 'template')} · threshold ${fix(threshold)}'),
    ];
    for (var i = 0; i < faces.length; i++) {
      final rows = [
        for (final c in list(faces[i]['candidates']).map(dict))
          [who(c), pct(scoreOf(c['similarityScore']) ?? 0), (scoreOf(c['similarityScore']) ?? 0) >= threshold ? 'Match' : ''],
      ];
      blocks.add(FaceBlock(text(faces[i]['faceId']) ?? 'f${i + 1}', faceColor(i), null, [TableBlock(const [], rows)]));
    }
    blocks.add(JsonBlock(r));
    return (overlays: overlays, blocks: blocks);
  }

  @override
  Widget build(BuildContext context) => PhotoTool(
        hint: 'Select a photo. Every face is searched in the gallery.',
        intro: 'Enroll people in the Gallery tab, then identify everyone in a photo.',
        runTitle: 'Identify',
        run: _run,
      );
}

// Gallery

const _accents = {
  'àáâãäåā': 'a', 'çćč': 'c', 'èéêëēė': 'e', 'ìíîïī': 'i', 'ñń': 'n', 'òóôõöøō': 'o', 'ùúûüū': 'u', 'ýÿ': 'y', 'šś': 's', 'žźż': 'z', 'ß': 'ss', 'ł': 'l',
};

String slug(String name) {
  final out = StringBuffer();
  for (final ch in name.toLowerCase().split('')) {
    final plain = _accents.entries.where((e) => e.key.contains(ch)).map((e) => e.value).firstOrNull;
    out.write(plain ?? ch);
  }
  return out.toString().replaceAll(RegExp('[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
}

class GalleryScreen extends StatefulWidget {
  const GalleryScreen({required this.visible, super.key});
  final bool visible;
  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  final name = TextEditingController();
  Photo? photo;
  List<JSON> people = const [];
  String status = 'Loading gallery…';
  List<Block> message = const [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.visible) _refresh();
  }

  @override
  void didUpdateWidget(GalleryScreen old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) _refresh();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (LocalGallery.active) {
      setState(() {
        people = LocalGallery.items;
        status = 'Gallery on this device · ${plural(people.length, 'person')}';
      });
      return;
    }
    try {
      final s = await ensureGallery();
      final r = await Engine.instance.call('listEnrollments', {'input': {'galleryId': Store.galleryId, 'limit': 200}});
      if (!mounted) return;
      setState(() {
        status = 'Gallery ${Store.galleryId} · ${plural((number(s['count']) ?? 0).toInt(), 'template')} · revision ${valueText(s['revision'])} · ${text(s['formatId']) ?? ''}';
        people = list(dict(r['result'])['items']).map(dict).toList();
      });
    } catch (error) {
      if (mounted) setState(() {
        status = '';
        message = [ErrorBlock(asSDKError(error))];
      });
    }
  }

  void _enroll() {
    final p = photo;
    if (p == null) return;
    final display = name.text.trim();
    perform((b) => setState(() => busy = b), (o) => setState(() => message = o), () async {
      if (display.isEmpty) throw SDKError('Enter a name or ID first.');
      await requireBestShot(p);
      if (LocalGallery.active) {
        final templateId = await LocalGallery.enroll(display, p);
        Store.thumbs = {...Store.thumbs, templateId: await p.thumbnail()};
        Store.names = {...Store.names, templateId: display};
        setState(() {
          name.clear();
          photo = null;
        });
        await _refresh();
        return [VerdictBlock(Verdict.pass, '$display enrolled', 'Kept on this device')];
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final id = slug(display);
      final r = await Engine.instance.call('enrollFace', {
        'input': {'galleryId': Store.galleryId, 'subjectId': id.isEmpty ? 'person-${now ~/ 1000}' : id, 'source': subject(p)},
        'idempotencyKey': 'enroll-$now',
      });
      final result = dict(r['result']);
      final templateId = text(result['templateId']) ?? '';
      Store.thumbs = {...Store.thumbs, templateId: await p.thumbnail()};
      Store.names = {...Store.names, templateId: display};
      setState(() {
        name.clear();
        photo = null;
      });
      await _refresh();
      return [VerdictBlock(Verdict.pass, '$display enrolled', 'Template $templateId · revision ${valueText(result['revision'])}')];
    });
  }

  Future<void> _attempt(Future<void> Function() work) async {
    try {
      await work();
      await _refresh();
    } catch (error) {
      setState(() => message = [ErrorBlock(asSDKError(error))]);
    }
  }

  void _remove(String templateId) => _attempt(() async {
        if (LocalGallery.active) return LocalGallery.remove(templateId);
        await Engine.instance.call('removeEnrollment', {'input': {'galleryId': Store.galleryId, 'templateId': templateId}});
      });

  Future<void> _confirmDelete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete every enrollment in this gallery?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text('Delete gallery', style: TextStyle(color: Palette.fail))),
        ],
      ),
    );
    if (yes != true) return;
    _attempt(() async {
      if (LocalGallery.active) {
        LocalGallery.clear();
      } else {
        await Engine.instance.call('deleteGallery', {'input': {'galleryId': Store.galleryId, 'confirmId': Store.galleryId}});
      }
      Store.thumbs = {};
      Store.names = {};
    });
  }

  Widget _person(JSON item) {
    final id = text(item['templateId']) ?? '';
    final thumb = Store.thumbs[id];
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: card(Colors.white, Palette.edge, 12),
      child: Column(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 110,
            width: double.infinity,
            color: hex(0xedf4fd),
            child: thumb == null || thumb.isEmpty ? null : Image.memory(base64Decode(thumb), fit: BoxFit.cover),
          ),
        ),
        const Gap(6),
        Text(Store.names[id] ?? text(item['subjectId']) ?? id, maxLines: 1, overflow: TextOverflow.ellipsis, style: style(14, weight: FontWeight.w700)),
        Text(id, maxLines: 1, overflow: TextOverflow.ellipsis, style: style(11, color: Palette.subtle)),
        const Gap(6),
        OutlinedButton(onPressed: () => _remove(id), child: const Text('Remove', style: TextStyle(fontSize: 13))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => spaced([
        Panel(title: 'Enroll', children: [
          PhotoStage(photo, hint: 'Select a clear photo of the person.', onPick: (p) => setState(() => photo = p.first)),
          TextField(
            controller: name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: 'Full name or ID', border: OutlineInputBorder()),
          ),
          pair(
            PhotoButton('Choose photo', onPick: (p) => setState(() => photo = p.first)),
            PrimaryButton('Enroll person', busy: busy, enabled: photo != null, onPressed: _enroll),
          ),
          if (message.isNotEmpty) BlockList(message),
        ]),
        Panel(title: 'Enrolled people', children: [
          if (status.isNotEmpty) Text(status, style: style(13, color: Palette.subtle)),
          if (people.isEmpty)
            Text('No one is enrolled yet.', style: style(14, color: Palette.subtle))
          else
            for (var i = 0; i < people.length; i += 2)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: _person(people[i])),
                const Gap(10),
                Expanded(child: i + 1 < people.length ? _person(people[i + 1]) : const SizedBox()),
              ]),
          SecondaryButton('Delete gallery', onPressed: _confirmDelete),
        ]),
      ], 14);
}
