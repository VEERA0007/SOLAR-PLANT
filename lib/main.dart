import 'package:flutter/material.dart';
import 'screens/appliances_screen.dart';
import 'screens/employee_inverters_screen.dart';
import 'screens/estimator_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/service_screen.dart';
import 'state/app_state.dart';
import 'widgets/settings_and_profile_dialogs.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GenSolarPlannerApp());
}

class GenSolarPlannerApp extends StatefulWidget {
  const GenSolarPlannerApp({super.key});

  @override
  State<GenSolarPlannerApp> createState() => _GenSolarPlannerAppState();
}

class _GenSolarPlannerAppState extends State<GenSolarPlannerApp> {
  final AppState _state = AppState();

  @override
  void initState() {
    super.initState();
    _state.init();
  }

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _state,
      builder: (context, _) {
        return MaterialApp(
          title: 'Gen Solar Planner & Calculator',
          debugShowCheckedModeBanner: false,
          themeMode: _state.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF059669),
              primary: const Color(0xFF059669),
              secondary: const Color(0xFF0F2942),
              brightness: Brightness.light,
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF10B981),
              primary: const Color(0xFF10B981),
              secondary: const Color(0xFF38BDF8),
              brightness: Brightness.dark,
            ),
          ),
          // Auto-Fit responsive scaling controlled by Settings -> Display -> Text Size
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(_state.textScale)),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: !_state.initialized
              ? const Scaffold(body: Center(child: CircularProgressIndicator()))
              : (!_state.isLoggedIn
                  ? LoginScreen(state: _state)
                  : _MainNavigationShell(state: _state)),
        );
      },
    );
  }
}

class _MainNavigationShell extends StatefulWidget {
  final AppState state;
  const _MainNavigationShell({required this.state});

  @override
  State<_MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<_MainNavigationShell> {
  int _tabIndex = 0;
  bool _checkedPermissionsPrompt = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_checkedPermissionsPrompt && !widget.state.permissionsOnboardingDone) {
      _checkedPermissionsPrompt = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          showDialog<void>(
            context: context,
            builder: (_) => PermissionsOnboardingDialog(state: widget.state),
          );
        }
      });
    }
  }

  void _openInverterSync() {
    showDialog<void>(
      context: context,
      builder: (_) => InverterSyncDialog(state: widget.state),
    );
  }

  void _openProfile() {
    showDialog<void>(
      context: context,
      builder: (_) => widget.state.isEmployee
          ? EmployeeProfileDialog(state: widget.state)
          : CustomerProfileDialog(state: widget.state),
    );
  }

  void _openSettings({int initialTab = 0}) {
    showDialog<void>(
      context: context,
      builder: (_) => SettingsDialog(
        state: widget.state,
        initialTab: initialTab,
        onOpenInverterConnect: _openInverterSync,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final isEmp = state.isEmployee;

    // Customer: 3 tabs (Home, Load, Service — Estimator & Inverters hidden, NO Alerts tab)
    // Employee: 5 tabs (Home, Inverters, Estimator, Load, Service — NO Alerts tab; O&M Alerts in Home Popup & Settings -> Alerts)
    final pages = isEmp
        ? [
            HomeScreen(
              state: state,
              onOpenInverterSync: _openInverterSync,
              onSwitchToInvertersTab: () => setState(() => _tabIndex = 1),
            ),
            EmployeeInvertersScreen(
              state: state,
              onOpenInverterConnect: _openInverterSync,
            ),
            EstimatorScreen(state: state),
            AppliancesScreen(state: state),
            ServiceScreen(state: state),
          ]
        : [
            HomeScreen(
              state: state,
              onOpenInverterSync: _openInverterSync,
            ),
            AppliancesScreen(state: state),
            ServiceScreen(state: state),
          ];

    final navItems = isEmp
        ? const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.electric_bolt_outlined), selectedIcon: Icon(Icons.electric_bolt_rounded), label: 'Inverters'),
            NavigationDestination(icon: Icon(Icons.calculate_outlined), selectedIcon: Icon(Icons.calculate_rounded), label: 'Estimator'),
            NavigationDestination(icon: Icon(Icons.devices_other_outlined), selectedIcon: Icon(Icons.devices_other_rounded), label: 'Load'),
            NavigationDestination(icon: Icon(Icons.build_outlined), selectedIcon: Icon(Icons.build_rounded), label: 'Service'),
          ]
        : const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.devices_other_outlined), selectedIcon: Icon(Icons.devices_other_rounded), label: 'Load'),
            NavigationDestination(icon: Icon(Icons.build_outlined), selectedIcon: Icon(Icons.build_rounded), label: 'Service'),
          ];

    final safeIdx = _tabIndex.clamp(0, pages.length - 1);
    final activeAlertsCount = state.buildLiveOmAlerts().length;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFF059669).withOpacity(0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.wb_sunny_rounded, color: Color(0xFF059669), size: 20),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Gen Solar', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                Text(
                  isEmp ? 'Employee · ${state.employeeProfile.designation}' : 'Customer Portal',
                  style: const TextStyle(fontSize: 10.5, color: Colors.grey),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Read-Only Profile',
            onPressed: _openProfile,
            icon: Icon(isEmp ? Icons.badge_rounded : Icons.account_circle_rounded),
          ),
          IconButton(
            tooltip: 'Settings & Live Alerts',
            onPressed: () => _openSettings(initialTab: 0),
            icon: Badge(
              isLabelVisible: activeAlertsCount > 0,
              label: Text('$activeAlertsCount'),
              child: const Icon(Icons.settings_rounded),
            ),
          ),
          IconButton(
            tooltip: 'Sign Out',
            onPressed: () async {
              await state.logout();
              if (mounted) setState(() => _tabIndex = 0);
            },
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: pages[safeIdx],
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeIdx,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: navItems,
      ),
    );
  }
}
