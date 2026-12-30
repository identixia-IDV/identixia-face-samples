import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'active.dart';
import 'analysis.dart';
import 'components.dart';
import 'engine.dart';
import 'liveness.dart';
import 'recognition.dart';
import 'support.dart';
import 'tools.dart';
import 'tracker.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await Store.init();
  await Engine.instance.init();
  runApp(const EvaluationApp());
}

class EvaluationApp extends StatelessWidget {
  const EvaluationApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: Engine.instance.name,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Palette.signal, primary: Palette.signal, surface: Colors.white),
      scaffoldBackgroundColor: Palette.ink,
    ),
    home: const SplashGate(),
  );
}

enum Feature {
  detect('Face Detection', Icons.center_focus_strong_rounded),
  quality('Quality', Icons.auto_awesome_rounded),
  attributes('Attributes & Age', Icons.badge_rounded),
  age('Age Verification', Icons.cake_rounded),
  tracker('Tracker', Icons.track_changes_rounded),
  verify('1:1 Verification', Icons.people_rounded),
  identify('1:N Identification', Icons.groups_rounded),
  gallery('Gallery', Icons.photo_library_rounded),
  liveness('Liveness', Icons.verified_user_rounded),
  active('Active Liveness', Icons.face_rounded),
  developer('Developer', Icons.code_rounded),
  license('License', Icons.vpn_key_rounded),
  settings('Settings', Icons.settings_rounded);

  const Feature(this.title, this.icon);
  final String title;
  final IconData icon;

  bool get available {
    final e = Engine.instance;
    return switch (this) {
      detect => e.has('detectFaces'),
      quality => e.has('assessFaceQuality'),
      attributes => e.has('analyzeFaces') || e.has('getFaceAttributes') || e.has('estimateAge'),
      age => e.has('estimateAge'),
      verify => e.has('verifyFace') || e.has('compareFaces'),
      tracker => e.has('startSession') && e.has('submitFrame'),
      identify => (e.has('identifyFace') || e.has('searchFaces')) && e.has('createGallery') || LocalGallery.active,
      gallery => e.has('enrollFace') && e.has('listEnrollments') || LocalGallery.active,
      liveness => e.has('detectPresentationAttack') || e.has('detectDeepfake') || e.has('assessLiveness'),
      active => ['liveness', 'full'].contains(e.feature) && e.has('estimateHeadPose') && e.has('detectPresentationAttack'),
      developer || settings => true,
      license => e.has('getLicenseStatus'),
    };
  }
}

/// The tabs of each product type, in the same order as native iOS.
const _order = {
  'recognition': [Feature.identify, Feature.gallery, Feature.verify, Feature.tracker, Feature.attributes, Feature.age, Feature.quality, Feature.detect],
  'liveness': [Feature.active, Feature.liveness, Feature.quality, Feature.detect],
  'full': [
    Feature.detect,
    Feature.tracker,
    Feature.quality,
    Feature.attributes,
    Feature.age,
    Feature.verify,
    Feature.identify,
    Feature.gallery,
    Feature.liveness,
    Feature.active,
  ],
};

class SplashGate extends StatefulWidget {
  const SplashGate({super.key});
  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  double progress = 0.08;
  String message = 'Starting Identixia…';
  String? error;
  bool ready = false;

  @override
  void initState() {
    super.initState();
    Engine.instance
        .prepare(
          onProgress: (value, text) {
            if (mounted)
              setState(() {
                progress = value;
                message = text;
              });
          },
        )
        .then((_) {
          if (mounted) setState(() => ready = true);
        })
        .catchError((Object e) {
          if (mounted) setState(() => error = asSDKError(e).display);
        });
  }

  @override
  Widget build(BuildContext context) {
    if (ready) return const Workspace();
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xff06143a), Color(0xff0a2466), Color(0xff0a2e8c)]),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 78,
                  height: 78,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [Color(0xff0036f0), Color(0xff00e5ff)]),
                  ),
                  child: const Icon(Icons.center_focus_strong_rounded, color: Colors.white, size: 34),
                ),
                const Gap(18),
                Image.asset('assets/logo-white.png', height: 28, errorBuilder: (_, __, ___) => const SizedBox()),
                const Gap(10),
                Text('Private face intelligence', style: style(15, color: Colors.white70)),
                const Gap(22),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(value: progress.clamp(0.04, 1), minHeight: 8, backgroundColor: Colors.white12, color: hex(0x00d4ff)),
                ),
                const Gap(10),
                Text(
                  error ?? message,
                  textAlign: TextAlign.center,
                  style: style(13, weight: FontWeight.w600, color: error == null ? Colors.white70 : hex(0xffb547)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class Workspace extends StatefulWidget {
  const Workspace({super.key});
  @override
  State<Workspace> createState() => _WorkspaceState();
}

/// How the home screen groups the features.
enum Group {
  liveness('Liveness', 'Prove a real person is present', [Color(0xff0ea371), Color(0xff00c2c7)]),
  recognition('Recognition', 'Match and identify people', [Color(0xff6a3df0), Color(0xff3d7bff)]),
  analysis('Face analysis', 'Read every face in a photo', [Color(0xff0036f0), Color(0xff00b8f0)]);

  const Group(this.title, this.caption, this.colors);
  final String title;
  final String caption;
  final List<Color> colors;
}

extension on Feature {
  String get subtitle => switch (this) {
    Feature.detect => 'Boxes, landmarks, and head pose',
    Feature.quality => 'Grade photos for enrollment',
    Feature.attributes => 'Age, gender, glasses, and more',
    Feature.age => 'Check a minimum age',
    Feature.tracker => 'Live camera tracking with IDs',
    Feature.verify => 'Is this the same person?',
    Feature.identify => 'Find a person in your gallery',
    Feature.gallery => 'Enroll and manage people',
    Feature.liveness => 'Spot photos, screens, and masks',
    Feature.active => 'Guided selfie with head turns',
    Feature.developer => 'Send any request',
    Feature.license => 'Status and activation',
    Feature.settings => 'Thresholds and fields',
  };

  Group? get group => switch (this) {
    Feature.detect || Feature.quality || Feature.attributes || Feature.age || Feature.tracker => Group.analysis,
    Feature.verify || Feature.identify || Feature.gallery => Group.recognition,
    Feature.liveness || Feature.active => Group.liveness,
    _ => null,
  };

  bool get isTool => group == null;
}

class _WorkspaceState extends State<Workspace> {
  final features = [
    ...(_order[Engine.instance.feature] ?? Feature.values.where((f) => f.index < Feature.developer.index)),
    Feature.developer,
    Feature.license,
    Feature.settings,
  ].where((f) => f.available).toList();
  final navigator = GlobalKey<NavigatorState>();
  int tab = 0;

  List<Feature> get tools => features.where((f) => f.isTool).toList();

  @override
  void initState() {
    super.initState();
    Engine.instance.call('getLicenseStatus').ignore();
  }

  void _open(Feature feature) {
    if (feature.isTool) {
      navigator.currentState?.popUntil((route) => route.isFirst);
      setState(() => tab = tools.indexOf(feature) + 1);
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => tab = 0);
    navigator.currentState?.push(
      MaterialPageRoute(
        builder: (_) => FeaturePage(feature: feature, child: _screen(feature, true)),
      ),
    );
  }

  Widget _screen(Feature feature, bool visible) {
    void openSettings() => _open(Feature.settings);
    return switch (feature) {
      Feature.detect => const DetectScreen(),
      Feature.quality => QualityScreen(openSettings: openSettings),
      Feature.attributes => AttributesScreen(openSettings: openSettings),
      Feature.age => const AgeScreen(),
      Feature.tracker => TrackerScreen(visible: visible),
      Feature.verify => const VerifyScreen(),
      Feature.identify => const IdentifyScreen(),
      Feature.gallery => GalleryScreen(visible: visible),
      Feature.liveness => const LivenessScreen(),
      Feature.active => ActiveLivenessScreen(visible: visible),
      Feature.developer => const DeveloperScreen(),
      Feature.license => const LicenseScreen(),
      Feature.settings => SettingsScreen(onChange: () => setState(() {})),
    };
  }

  @override
  Widget build(BuildContext context) {
    final home = Navigator(
      key: navigator,
      onGenerateRoute: (_) => MaterialPageRoute(
        builder: (_) => _Home(features: features.where((f) => !f.isTool).toList(), open: _open),
      ),
    );
    return PopScope(
      canPop: tab == 0 && !(navigator.currentState?.canPop() ?? false),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (tab != 0) {
          setState(() => tab = 0);
        } else {
          navigator.currentState?.maybePop();
        }
      },
      child: Scaffold(
        backgroundColor: Palette.ink,
        body: IndexedStack(
          index: tab,
          children: [
            home,
            for (final tool in tools) FeaturePage(feature: tool, child: _screen(tool, tab == tools.indexOf(tool) + 1)),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          indicatorColor: Palette.signal.withValues(alpha: 0.1),
          elevation: 8,
          shadowColor: Colors.black26,
          onDestinationSelected: (index) {
            if (index == 0 && tab == 0) navigator.currentState?.popUntil((route) => route.isFirst);
            setState(() => tab = index);
          },
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded, color: Palette.signal),
              label: 'Home',
            ),
            for (final tool in tools)
              NavigationDestination(
                icon: Icon(tool.icon),
                selectedIcon: Icon(tool.icon, color: Palette.signal),
                label: tool.title,
              ),
          ],
        ),
      ),
    );
  }
}

/// One feature, full screen, under a large title that collapses as the page scrolls.
class FeaturePage extends StatelessWidget {
  const FeaturePage({required this.feature, required this.child, super.key});
  final Feature feature;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      backgroundColor: Palette.ink,
      body: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverAppBar.large(
            backgroundColor: Palette.ink,
            surfaceTintColor: Colors.white,
            foregroundColor: Palette.paper,
            title: Text(feature.title, style: style(feature.title.length > 16 ? 26 : 30, weight: FontWeight.w700, spacing: -0.5)),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 28 + MediaQuery.paddingOf(context).bottom),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: child),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Home extends StatelessWidget {
  const _Home({required this.features, required this.open});
  final List<Feature> features;
  final void Function(Feature) open;

  @override
  Widget build(BuildContext context) {
    final engine = Engine.instance;
    final order = switch (engine.feature) {
      'recognition' => [Group.recognition, Group.analysis, Group.liveness],
      'liveness' => [Group.liveness, Group.analysis, Group.recognition],
      _ => [Group.liveness, Group.recognition, Group.analysis],
    };
    final groups = order.where((g) => features.any((f) => f.group == g));
    final preferred = engine.feature == 'recognition'
        ? [Feature.identify, Feature.verify, Feature.detect]
        : [Feature.active, Feature.verify, Feature.identify, Feature.liveness, Feature.detect];
    final featured = preferred.where(features.contains).firstOrNull ?? features.firstOrNull;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Palette.ink,
        body: Stack(
          children: [
            ListView(
              padding: EdgeInsets.zero,
              children: [
                _Hero(featured: featured, open: open),
                for (final group in groups) ...[const Gap(28), _Section(group: group, items: features.where((f) => f.group == group).toList(), open: open)],
                const Gap(24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_rounded, size: 16, color: Palette.pass),
                    const Gap(6),
                    Text(
                      engine.target.contains('server') ? 'Photos go only to the server set in Settings.' : 'Photos never leave this device.',
                      style: style(13, weight: FontWeight.w500, color: Palette.subtle),
                    ),
                  ],
                ),
                const Gap(24),
              ],
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: MediaQuery.paddingOf(context).top,
              child: const ColoredBox(color: Color(0xff06143a)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.featured, required this.open});
  final Feature? featured;
  final void Function(Feature) open;

  @override
  Widget build(BuildContext context) {
    final engine = Engine.instance;
    final title = engine.name.replaceFirst('Identixia ', '');
    final f = featured;
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xff06143a), Color(0xff0a2466), Color(0xff0a2e8c)]),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
      ),
      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 12, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Image.asset(
                'assets/logo-white.png',
                width: 108,
                height: 24,
                fit: BoxFit.contain,
                alignment: Alignment.centerLeft,
                errorBuilder: (_, __, ___) => const SizedBox(),
              ),
              const Gap(12),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ValueListenableBuilder<JSON>(valueListenable: engine.license, builder: (_, s, __) => _LicensePill(s)),
                ),
              ),
            ],
          ),
          const Gap(20),
          Text(
            title,
            style: style(32, weight: FontWeight.w700, spacing: -0.6, color: Colors.white),
          ),
          const Gap(6),
          Text(
            engine.target.contains('server') ? 'Faces found on this phone, checked by your server' : 'Private face intelligence, on this phone',
            style: style(15, color: Colors.white.withValues(alpha: 0.72)),
          ),
          if (f != null) ...[
            const Gap(20),
            Material(
              color: Colors.white.withValues(alpha: 0.12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
              ),
              child: MergeSemantics(
                child: Semantics(
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => open(f),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                            child: Icon(f.icon, color: Palette.signal, size: 26),
                          ),
                          const Gap(14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f == Feature.active ? 'Start a liveness check' : f.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: style(17, weight: FontWeight.w700, color: Colors.white),
                                ),
                                const Gap(2),
                                Text(
                                  f.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: style(13, color: Colors.white.withValues(alpha: 0.75)),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: 36,
                            height: 36,
                            decoration: const BoxDecoration(color: Color(0xff00d4ff), shape: BoxShape.circle),
                            child: const Icon(Icons.arrow_forward_rounded, color: Color(0xff06143a), size: 20),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.group, required this.items, required this.open});
  final Group group;
  final List<Feature> items;
  final void Function(Feature) open;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(group.title, style: style(22, weight: FontWeight.w700, spacing: -0.3)),
        const Gap(2),
        Text(group.caption, style: style(14, color: Palette.subtle)),
        const Gap(12),
        for (var i = 0; i < items.length; i += 2) ...[
          if (i > 0) const Gap(12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _Tile(feature: items[i], group: group, open: open),
                ),
                const Gap(12),
                Expanded(
                  child: i + 1 < items.length ? _Tile(feature: items[i + 1], group: group, open: open) : const SizedBox(),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.feature, required this.group, required this.open});
  final Feature feature;
  final Group group;
  final void Function(Feature) open;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      boxShadow: [BoxShadow(color: Palette.paper.withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, 8))],
    ),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      child: MergeSemantics(
        child: Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: () => open(feature),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.bottomLeft, end: Alignment.topRight, colors: group.colors),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(feature.icon, color: Colors.white, size: 22),
                  ),
                  const Gap(28),
                  Text(
                    feature.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(16, weight: FontWeight.w600),
                  ),
                  const Gap(3),
                  Text(feature.subtitle, maxLines: 2, style: style(13, color: Palette.subtle)),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _LicensePill extends StatelessWidget {
  const _LicensePill(this.s);
  final JSON s;
  @override
  Widget build(BuildContext context) {
    final state = text(s['state']) ?? '';
    final flag = s['active'] ?? s['activated'] ?? s['licensed'];
    final ok = flag is bool ? flag : RegExp('active|valid|licensed', caseSensitive: false).hasMatch(state);
    final expiry = text(s['expiry']);
    final tier = text(s['tier']);
    final label = s.isEmpty
        ? 'Checking…'
        : ok
        ? (expiry == 'PERPETUAL'
              ? 'Perpetual'
              : expiry == null
              ? 'Licensed${tier == null ? '' : ' · $tier'}'
              : 'Until $expiry')
        : (text(s['reason']) == 'expired' ? 'License expired' : 'Not activated');
    final dot = s.isEmpty
        ? hex(0x9fb3cc)
        : ok
        ? hex(0x2fd38a)
        : hex(0xffb547);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style(12, weight: FontWeight.w600, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
