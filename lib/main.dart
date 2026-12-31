import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'core/firebase_phone_auth.dart';
import 'core/i18n.dart';
import 'core/phone_auth.dart';
import 'core/store.dart';
import 'core/update.dart';
import 'ui/customer_project_page.dart';
import 'ui/app_nav.dart';
import 'ui/appliance_page.dart';
import 'ui/employee_home.dart';
import 'ui/estimator_page.dart';
import 'ui/home_page.dart';
import 'ui/inverter_tab.dart';
import 'ui/login_page.dart';
import 'ui/permissions.dart';
import 'ui/service_page.dart';
import 'ui/sun_scene.dart';
import 'ui/theme.dart';
import 'ui/update_dialog.dart';
import 'ui/veera_ball.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SunScenePainter.preload();
  // A live build carries the Firebase keys (GitHub secrets). Without them this is the demo build.
  final liveBuild = kFirebaseConfigured && !kIsWeb;
  PhoneAuth? auth;
  var liveError = '';
  if (liveBuild) {
    try {
      await FirebasePhoneAuth.init();
      auth = FirebasePhoneAuth();
    } catch (e) {
      liveError = '$e';
    }
  }
  runApp(SolarApp(phoneAuth: auth, liveConfigured: liveBuild, liveError: liveError));
}

class SolarApp extends StatefulWidget {
  /// Firebase phone sign-in (live build). Null in the demo build and in tests.
  final PhoneAuth? phoneAuth;
  final bool liveConfigured;
  final String liveError;
  const SolarApp({super.key, this.phoneAuth, this.liveConfigured = false, this.liveError = ''});
  @override
  State<SolarApp> createState() => _SolarAppState();
}

class _SolarAppState extends State<SolarApp> with WidgetsBindingObserver {
  bool _updateOpen = false;
  DateTime _lastCheck = DateTime.fromMillisecondsSinceEpoch(0);
  final AppState state = AppState();
  Timer? _clock;
  Timer? _live;
  Timer? _syncTick;
  final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    state.liveConfigured = widget.liveConfigured;
    state.liveError = widget.liveError;
    final auth = widget.phoneAuth;
    if (auth != null) state.attachLive(auth);
    state.load().then((_) async {
      _autoUpdateCheck();
      await state.sync();
      if (state.site.auto) state.locate(); // refreshes place, state and sun data from GPS when allowed
      state.refreshInverters(force: true); // real inverter values as soon as the app opens
    });
    // day/night auto mode re-evaluates every minute
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && state.prefs.dark == null) setState(() {});
    });
    // live inverter values: a fresh portal read about every 10 minutes while the app is open
    _live = Timer.periodic(const Duration(minutes: 5), (_) => state.refreshInverters());
    // shared records (attendance, leaves, bills, leads, quotations) are exchanged with the office server
    _syncTick = Timer.periodic(const Duration(minutes: 2), (_) => state.syncNow());
  }

  Future<void> _autoUpdateCheck() async {
    if (_updateOpen) return;
    _lastCheck = DateTime.now();
    final res = await checkForUpdate();
    final u = res.update;
    final ctx = navKey.currentContext;
    if (u == null || ctx == null || !ctx.mounted || _updateOpen) return;
    _updateOpen = true;
    await showUpdateDialog(ctx, u, res.currentLabel);
    _updateOpen = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState st) {
    if (st != AppLifecycleState.resumed) return;
    state.refreshInverters();
    if (state.live && state.role != null) {
      unawaited(state.refreshSession());
      unawaited(state.syncNow());
    }
    if (DateTime.now().difference(_lastCheck) > const Duration(minutes: 20)) _autoUpdateCheck();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _live?.cancel();
    _syncTick?.cancel();
    state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final dark = state.isDark(DateTime.now());
        final theme = buildTheme(dark);
        return MaterialApp(
          navigatorKey: navKey,
          title: 'Gen Solar - Solar Plant',
          debugShowCheckedModeBanner: false,
          theme: theme.copyWith(
            navigationBarTheme: NavigationBarThemeData(
              labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 11.5, height: 1.1, fontWeight: FontWeight.w600, color: theme.colorScheme.onSurfaceVariant)),
            ),
          ),
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(autoTextScale(mq) * state.prefs.textScale)),
              child: child!,
            );
          },
          home: !state.loaded
              ? const Scaffold(body: Center(child: CircularProgressIndicator()))
              : (state.role == null ? LoginPage(state: state) : Shell(state: state)),
        );
      },
    );
  }
}

class Shell extends StatefulWidget {
  final AppState state;

  /// Shows Veera's floating ball over the pages.
  final bool veera;
  const Shell({super.key, required this.state, this.veera = true});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  /// The bottom bar steps aside while a page is scrolled down (and while the keyboard is open).
  bool _barShown = true;
  // Tabler line icons: one stroke weight and rounded ends across the whole bar.
  static const _icons = <int, IconData>{
    0: TablerIcons.home,
    1: TablerIcons.calculator,
    2: TablerIcons.fridge,
    3: TablerIcons.bolt,
    4: TablerIcons.tool,
    5: TablerIcons.clipboardCheck,
  };
  static const _keys = <int, String>{0: 'home', 1: 'estimator', 2: 'appliance', 3: 'inv_tab', 4: 'service', 5: 'project'};

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await askPermissionsFirstRun(context);
      if (mounted && state.site.auto) state.locate();
    });
  }

  Widget _page(int i) {
    switch (i) {
      case 0:
        return state.isEmployee ? EmployeeHomePage(state: state) : HomePage(state: state);
      case 1:
        return EstimatorPage(state: state);
      case 2:
        return AppliancePage(state: state);
      case 3:
        return InverterTab(state: state);
      case 5:
        return CustomerProjectPage(state: state);
      default:
        return ServicePage(state: state);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final vis = state.visibleTabs;
        final idx = vis.indexOf(state.tab).clamp(0, vis.length - 1);
        final pages = SafeArea(
            child: Center(
              child: ConstrainedBox(
                // Phones and tablets keep a readable column; desktop windows use the full width.
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width >= 900 ? double.infinity : 760),
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    // scrolling a page down hides the bar, scrolling up (or being back at the top) shows it
                    if (n is! ScrollUpdateNotification || n.metrics.axis != Axis.vertical) return false;
                    final d = n.scrollDelta ?? 0;
                    final top = n.metrics.pixels <= 24;
                    final show = top || d < -1;
                    // a page that scrolls only a little keeps its bar: hiding it would leave nothing to scroll back with
                    final hide = !top && d > 1 && n.metrics.maxScrollExtent > 160;
                    if ((show && !_barShown) || (hide && _barShown)) setState(() => _barShown = show);
                    return false;
                  },
                  child: TabStack(index: idx, children: [for (final i in vis) _page(i)]),
                ),
              ),
            ),
          );
        return Scaffold(
          body: widget.veera ? VeeraOverlay(state: state, child: pages) : pages,
          bottomNavigationBar: AutoHideBar(
            visible: _barShown,
            child: AppNavBar(
              index: idx,
              onTap: (i) {
                if (!_barShown) setState(() => _barShown = true);
                state.setTab(vis[i]);
              },
              items: [for (final i in vis) NavItem(_icons[i]!, tr(state.lang, _keys[i]!), ring: i == 1)],
            ),
          ),
        );
      },
    );
  }
}
