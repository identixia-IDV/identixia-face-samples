import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'components.dart';
import 'engine.dart';
import 'support.dart';

const _mono = TextStyle(fontFamily: 'monospace', fontSize: 12);

// Developer

class DeveloperScreen extends StatefulWidget {
  const DeveloperScreen({super.key});
  @override
  State<DeveloperScreen> createState() => _DeveloperScreenState();
}

class _DeveloperScreenState extends State<DeveloperScreen> {
  late String operation = Engine.instance.operations.firstOrNull ?? 'detectFaces';
  List<Photo> photos = const [];
  final request = TextEditingController();
  String response = 'Choose an operation, select images if it needs them, and run it.';
  bool running = false;

  @override
  void initState() {
    super.initState();
    request.text = _template();
  }

  @override
  void dispose() {
    request.dispose();
    super.dispose();
  }

  String _template() {
    final op = operation;
    final galleryId = Store.galleryId;
    JSON image(int i) => {'base64': i < photos.length ? '\$image$i' : ''};
    JSON input = {'media': {'image': image(0)}};
    if (['verifyFace', 'compareFaces'].contains(op)) {
      input = {'probe': {'subject': {'image': image(0)}}, 'reference': {'subject': {'image': image(1)}}};
    }
    if (['searchFaces', 'identifyFace'].contains(op)) input = {'probe': {'subject': {'image': image(0)}}, 'galleryId': galleryId};
    if (op == 'enrollFace') input = {'galleryId': galleryId, 'subjectId': 'person-1', 'source': {'subject': {'image': image(0)}}};
    if (['createGallery', 'listEnrollments', 'getGalleryStatus', 'buildGalleryIndex', 'deleteGallery'].contains(op)) input = {'galleryId': galleryId};
    if (op == 'publishGalleryIndex') input = {'galleryId': galleryId, 'jobId': ''};
    if (op == 'removeEnrollment') input = {'galleryId': galleryId, 'templateId': ''};
    if (['getMachineCode', 'getLicenseStatus', 'activateLicense', 'startSession', 'readSessionEvents', 'finishSession', 'cancelSession'].contains(op)) input = {};
    if (op == 'assessLiveness' && photos.length == 5) {
      input = {
        'media': {'frames': [for (var i = 0; i < 5; i++) {'frameSequence': i + 1, 'image': image(i)}]},
      };
    }
    final req = <String, dynamic>{'schema': 'ix.face/1', 'operation': op, 'input': input};
    if (['getFaceAttributes', 'analyzeFaces'].contains(op)) req['fields'] = ['faces.boundingBox', ...Fields.attributeFields];
    if (op == 'assessFaceQuality') {
      req['fields'] = Fields.qualityFields;
      req['options'] = Fields.qualityOptions;
    }
    if (op == 'activateLicense') req['license'] = '';
    return prettyJSON(req);
  }

  Future<void> _run() async {
    setState(() {
      running = true;
      response = 'Running…';
    });
    final images = photos;
    String out;
    try {
      Object? parsed;
      try {
        parsed = jsonDecode(request.text);
      } catch (_) {}
      if (parsed is! Map) throw SDKError('The request must be a JSON object.');
      Object? fill(Object? value) {
        if (value is Map) {
          final o = dict(value);
          final ref = o['base64'];
          if (ref is String && ref.startsWith('\$image')) {
            final i = int.tryParse(ref.substring(6));
            if (i == null || i >= images.length) throw SDKError('Select the images this request uses.');
            return {...o, 'base64': images[i].base64};
          }
          return o.map((k, v) => MapEntry(k, fill(v)));
        }
        if (value is List) return value.map(fill).toList();
        return value;
      }

      out = prettyJSON(await Engine.instance.raw(dict(fill(parsed))));
    } catch (error) {
      out = asSDKError(error).display;
    }
    if (mounted) {
      setState(() {
        response = out;
        running = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => spaced([
        Panel(title: 'Request', children: [
          PopupMenuButton<String>(
            onSelected: (op) => setState(() {
              operation = op;
              request.text = _template();
            }),
            itemBuilder: (_) => [for (final op in Engine.instance.operations) PopupMenuItem(value: op, child: Text(op))],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              decoration: card(Colors.white, hex(0xb9cde6), 12),
              child: Text('Operation: $operation ▾', style: style(15, weight: FontWeight.w600)),
            ),
          ),
          PhotoButton(photos.isEmpty ? 'Select images in request order' : '${plural(photos.length, 'image')} selected', limit: 5,
              onPick: (p) => setState(() {
                    photos = p;
                    request.text = _template();
                  })),
          TextField(
            controller: request,
            minLines: 12,
            maxLines: null,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.multiline,
            style: _mono,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
          PrimaryButton(running ? 'Running…' : 'Run request', busy: running, onPressed: _run),
        ]),
        Panel(title: 'Response', children: [CodeBox(response)]),
      ], 14);
}

// License

class LicenseScreen extends StatefulWidget {
  const LicenseScreen({super.key});
  @override
  State<LicenseScreen> createState() => _LicenseScreenState();
}

const _licenseFeatures = [
  ('detection', 'Detection'), ('landmarks', 'Landmarks'), ('headPose', 'Head pose'), ('quality', 'Quality'), ('bestShot', 'Best shot'),
  ('eyesOpen', 'Eye state'), ('smile', 'Smile'), ('attributes', 'Attributes'), ('demographics', 'Age and gender'), ('tracking', 'Tracking'),
  ('reidentification', 'Re-identification'), ('templates', 'Templates'), ('verification', '1:1 verification'),
  ('identification', '1:N identification'), ('gallery', 'Gallery'), ('passiveLiveness', 'Passive liveness'),
  ('activeLiveness', 'Active liveness'), ('deepfake', 'Deepfake detection'),
];

class _LicenseScreenState extends State<LicenseScreen> {
  List<Block> status = const [Note('Reading license…')];
  List<String> granted = const [], refused = const [];
  String code = '–';
  final key = TextEditingController();
  List<Block> message = const [];
  bool busy = false;
  bool copied = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    key.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final engine = Engine.instance;
    List<Block> next;
    try {
      final s = dict((await engine.call('getLicenseStatus'))['result']);
      final keys = s.keys.where((k) => s[k] is! Map && s[k] is! List).toList()..sort();
      final permissions = dict(s['permissions']), bound = dict(s['boundTo']);
      granted = list(permissions['features']).whereType<String>().toList();
      refused = list(permissions['deniedOperations']).whereType<String>().toList();
      final ids = list(bound['ids']).whereType<String>().toList();
      next = [
        Cards([
          for (final k in keys) (readable(k), valueText(s[k])),
          if (bound['kind'] != null) ('Bound to', bound['kind'] == 'machine' ? 'This device' : ids.isEmpty ? readable(text(bound['kind'])!) : ids.join(', ')),
        ]),
      ];
    } catch (error) {
      next = [ErrorBlock(asSDKError(error))];
    }
    var device = code;
    if (engine.has('getMachineCode')) {
      try {
        device = text(dict((await engine.call('getMachineCode'))['result'])['machineCode']) ?? '–';
      } catch (error) {
        device = asSDKError(error).display;
      }
    }
    if (mounted) {
      setState(() {
        status = next;
        code = device;
      });
    }
  }

  void _activate() {
    final value = key.text.trim();
    perform((b) => setState(() => busy = b), (o) => setState(() => message = o), () async {
      if (value.isEmpty) throw SDKError('Paste a license key first.');
      await Engine.instance.call('activateLicense', {'license': value});
      key.clear();
      await _load();
      return const [VerdictBlock(Verdict.pass, 'License activated', 'The key was accepted for this device.')];
    });
  }

  Widget _permission(String key, String label) {
    final on = granted.contains(key);
    final tint = on ? Palette.pass : Palette.subtle;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: tint.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(on ? Icons.check_rounded : Icons.lock_rounded, size: 14, color: tint),
        const SizedBox(width: 4),
        Text(label, style: style(12, weight: FontWeight.w600, color: tint)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => spaced([
        Panel(title: 'Status', children: [
          BlockList(status),
        ]),
        Panel(title: 'How to activate', children: [
          Text('A mobile license is bound to this app, not to one phone. Follow these steps to install a key.',
              style: style(13, color: Palette.subtle)),
          for (final (index, step) in const [
            'Copy the application code on this page. It names this app.',
            'Send that code to Identixia with the product type you need. One key can name up to five app IDs.',
            'Use the key with the grant.json issued for this app.',
            'Paste the whole license key below and tap Activate license. The key starts with IX2.',
            'Check that Status says the license is active.',
          ].indexed)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Palette.signal, shape: BoxShape.circle),
                child: Text('${index + 1}', style: style(13, weight: FontWeight.w700, color: Colors.white)),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(step, style: style(14))),
            ]),
        ]),
        Panel(title: 'Permissions', children: [
          Text(granted.isEmpty ? 'No feature is allowed until a license is active.' : 'What this license allows. Locked features need a license of another type.',
              style: style(13, color: Palette.subtle)),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final (key, label) in _licenseFeatures) _permission(key, label)]),
          if (refused.any(Engine.instance.has))
            BlockList([VerdictBlock(Verdict.warn, 'This product needs a wider license', 'Refused: ${refused.where(Engine.instance.has).join(', ')}')]),
        ]),
        Panel(title: 'Application code', children: [
          Text('This code names the Android application ID and the iOS bundle ID. Send it to Identixia to receive a license.',
              style: style(13, color: Palette.subtle)),
          CodeBox(code),
          SecondaryButton(copied ? 'Copied' : 'Copy application code', onPressed: () {
            Clipboard.setData(ClipboardData(text: code));
            setState(() => copied = true);
          }),
        ]),
        Panel(title: 'Activate', children: [
          Text('License key', style: style(14, color: Palette.subtle)),
          TextField(
            controller: key,
            minLines: 4,
            maxLines: null,
            autocorrect: false,
            enableSuggestions: false,
            style: _mono,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
          PrimaryButton('Activate license', busy: busy, onPressed: _activate),
          if (message.isNotEmpty) BlockList(message),
        ]),
      ], 14);
}

// Settings

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({required this.onChange, super.key});
  final VoidCallback onChange;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  double threshold = Store.threshold, liveness = Store.liveness, bestShot = Store.bestShot, reidentifyThreshold = Store.reidentifyThreshold;
  int minimumAge = Store.minimumAge;
  int maxFaces = Store.maxFaces;
  String faceSelection = Store.faceSelection;
  int qualityMethod = Fields.qualityMethod;
  String attributeMethod = Fields.attributeMethod;
  late final gallery = TextEditingController(text: Store.galleryId);
  late final server = TextEditingController(text: Store.server);
  late final token = TextEditingController(text: Store.token);

  @override
  void dispose() {
    gallery.dispose();
    server.dispose();
    token.dispose();
    super.dispose();
  }

  Widget _slider(String title, double value, void Function(double) onValue) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(title, style: style(14, color: Palette.subtle))),
          Text(fix(value), style: style(14, weight: FontWeight.w600)),
        ]),
        Slider(value: value, onChanged: (v) => onValue((v * 100).round() / 100), activeColor: Palette.signal),
      ]);

  Widget _choices(List<(String, String)> options, String selected, void Function(String) onSelect) => RadioGroup<String>(
        groupValue: selected,
        onChanged: (v) => onSelect(v!),
        child: Column(children: [
          for (final (value, label) in options)
            InkWell(
              onTap: () => onSelect(value),
              child: Row(children: [
                Radio<String>(value: value, activeColor: Palette.signal),
                Expanded(child: Text(label, style: style(15))),
              ]),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final engine = Engine.instance;
    return spaced([
      Panel(title: 'Decisions', children: [
        _slider('Verification and identification threshold', threshold, (v) => setState(() => Store.threshold = threshold = v)),
        _slider('Liveness threshold', liveness, (v) => setState(() => Store.liveness = liveness = v)),
        if (engine.has('assessFaceQuality'))
          _slider('Best-shot threshold', bestShot, (v) => setState(() => Store.bestShot = bestShot = v)),
        if (engine.has('estimateAge'))
          Row(children: [
            Expanded(child: Text('Minimum age: $minimumAge', style: style(15))),
            OutlinedButton(onPressed: () => setState(() => Store.minimumAge = minimumAge = (minimumAge - 1).clamp(1, 99)), child: const Text('−')),
            const Gap(8),
            OutlinedButton(onPressed: () => setState(() => Store.minimumAge = minimumAge = (minimumAge + 1).clamp(1, 99)), child: const Text('+')),
          ]),
      ]),
      if (engine.has('startSession'))
        Panel(title: 'Tracker', children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Recognize returning people', style: style(15)),
            value: Store.reidentify,
            onChanged: (v) => setState(() => Store.reidentify = v),
          ),
          _slider('Same-person threshold', reidentifyThreshold, (v) => setState(() => Store.reidentifyThreshold = reidentifyThreshold = v)),
        ]),
      Panel(title: 'Faces', children: [
        Text('Faces to process', style: style(14, color: Palette.subtle)),
        _choices(const [('all', 'Every face'), ('largest', 'Largest face only')], faceSelection, (v) => setState(() => Store.faceSelection = faceSelection = v)),
        Row(children: [
          Expanded(child: Text('Maximum faces per photo: $maxFaces', style: style(15))),
          OutlinedButton(onPressed: () => setState(() => Store.maxFaces = maxFaces = (maxFaces - 1).clamp(1, 50)), child: const Text('−')),
          const Gap(8),
          OutlinedButton(onPressed: () => setState(() => Store.maxFaces = maxFaces = (maxFaces + 1).clamp(1, 50)), child: const Text('+')),
        ]),
        Text('Gallery ID', style: style(14, color: Palette.subtle)),
        TextField(
          controller: gallery,
          autocorrect: false,
          decoration: const InputDecoration(hintText: 'workspace', border: OutlineInputBorder()),
          onChanged: (v) => Store.galleryId = v.trim().isEmpty ? 'workspace' : v.trim(),
        ),
      ]),
      if (engine.has('analyzeFaces') || engine.has('getFaceAttributes'))
        Panel(title: 'Attributes', children: [
          Text(
            'The Attributes tab requests only these. Each runs its own model'
            '${Fields.family == 'mobile' ? '; age, gender, and ethnicity share one network, as do headwear, glasses, facial hair, and hair.' : '; smile comes from the emotion model.'}',
            style: style(13, color: Palette.subtle),
          ),
          FieldChecks(names: Fields.allAttributes, storeKey: Fields.attributeKey, onChange: widget.onChange),
          if (Fields.family == 'server') ...[
            Text('Appearance attribute method', style: style(14, color: Palette.subtle)),
            _choices(const [('', 'Product default'), ('1', 'Method 1 · one appearance network'), ('2', 'Method 2 · a network per appearance attribute')], attributeMethod,
                (v) => setState(() => Fields.attributeMethod = attributeMethod = v)),
          ],
        ]),
      if (engine.has('assessFaceQuality'))
        Panel(title: 'Quality', children: [
          Text('The Quality tab measures only these. Each measure runs its own model.', style: style(13, color: Palette.subtle)),
          if (Fields.family == 'server')
            _choices(const [('1', 'Method 1 · best shot, blur, exposure, eyes, occlusion, angles'), ('2', 'Method 2 · blur, brightness, noise')], '$qualityMethod', (v) {
              setState(() => Fields.qualityMethod = qualityMethod = int.parse(v));
              widget.onChange();
            }),
          FieldChecks(key: ValueKey(qualityMethod), names: Fields.allQuality, storeKey: Fields.qualityKey, onChange: widget.onChange),
        ]),
      Panel(title: 'Product', children: [
        CardGrid([
          ('Edition', engine.name),
          ('Platform', engine.target),
          ('Operations', '${engine.operations.length}'),
          ('Model files', '${engine.modelFileCount}'),
        ]),
      ]),
      if (engine.isRemote)
        Panel(title: 'Server connection', children: [
          Text('Photos are checked for a face on this device, then sent to your Identixia server.', style: style(13, color: Palette.subtle)),
          TextField(
            controller: server,
            autocorrect: false,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Server execution URL', border: OutlineInputBorder()),
            onChanged: (v) => Store.server = v,
          ),
          TextField(
            controller: token,
            obscureText: true,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Server bearer token', border: OutlineInputBorder()),
            onChanged: (v) => Store.token = v,
          ),
        ]),
    ], 14);
  }
}

/// Checkboxes for a field list, with Select all and Clear.
class FieldChecks extends StatefulWidget {
  const FieldChecks({required this.names, required this.storeKey, required this.onChange, super.key});
  final List<String> names;
  final String storeKey;
  final VoidCallback onChange;
  @override
  State<FieldChecks> createState() => _FieldChecksState();
}

class _FieldChecksState extends State<FieldChecks> {
  late List<String> on = Store.strings(widget.storeKey, widget.names);

  void _save(List<String> value) {
    setState(() => on = value);
    Store.setStrings(widget.storeKey, value);
    widget.onChange();
  }

  void _toggle(String name) => _save(on.contains(name) ? (on.toList()..remove(name)) : [...on, name]);

  Widget _check(String name) => InkWell(
        onTap: () => _toggle(name),
        child: Row(children: [
          Checkbox(value: on.contains(name), onChanged: (_) => _toggle(name), activeColor: Palette.signal),
          Flexible(child: Text(readable(name), style: style(14))),
        ]),
      );

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          OutlinedButton(onPressed: () => _save(widget.names), child: const Text('Select all', style: TextStyle(fontSize: 13))),
          const Gap(10),
          OutlinedButton(onPressed: () => _save([]), child: const Text('Clear', style: TextStyle(fontSize: 13))),
        ]),
        for (var i = 0; i < widget.names.length; i += 2)
          Row(children: [
            Expanded(child: _check(widget.names[i])),
            Expanded(child: i + 1 < widget.names.length ? _check(widget.names[i + 1]) : const SizedBox()),
          ]),
      ]);
}
