import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'data/auth.dart';
import 'data/data_trees.dart';
import 'data/location.dart';
import 'data/store.dart';
import 'screens/login_screen.dart';
import 'screens/map_screen.dart';
import 'screens/tree_profile_screen.dart';
import 'theme.dart';
import 'widgets/bottom_nav.dart';
import 'widgets/tree_chat.dart';
import 'widgets/splash.dart';
import 'widgets/tree_alert_banner.dart';

void main() {
  final auth = AuthStore()..restore();
  // Logged in, the map shows the real trees from the backend (loaded per
  // visible area); as guest it shows the mock trees.
  final store = RatschStore(
    remote: DataTreeStore(auth.api),
    allowSimulatedAlerts:
        kDebugMode && const bool.fromEnvironment('SIMULATE_TREE_ALERTS'),
  );
  connectAuth(auth, store);
  final theme = ThemeController()..restore();
  runApp(
    RatschApp(
      store: store,
      auth: auth,
      theme: theme,
      splashDuration: const Duration(milliseconds: 1500),
    ),
  );
  // Use the phone's real GPS position (falls back to the demo position).
  GpsTracker(store).start();
  // While you stand at a tree, check its message wall for new messages.
  store.watchNearbyWalls();
}

/// After login (or a restored session) the store takes over the user's
/// backend state; signing out forgets it.
void connectAuth(AuthStore auth, RatschStore store) {
  int? userId;
  auth.addListener(() {
    // What you have seen and unread is per user, not per phone
    final current = auth.isSignedIn ? auth.user?.id : null;
    if (current != userId) {
      TreeChat.forgetAll(); // first: the screens rebuild with a fresh chat
      store.forgetUser();
    }
    userId = current;
    store
        .syncAdoption(auth.isSignedIn ? auth.user?.adoptedTreeId : null)
        .catchError((Object _) {}); // offline: keep the local state
    // The gift you last took (weekly limit, your code).
    if (auth.isSignedIn) store.syncClaims().catchError((Object _) {});
    // Profile stats belong to the user: fetch them again for the new one.
    store.clearStats();
  });
}

class RatschApp extends StatelessWidget {
  RatschApp({
    super.key,
    required this.store,
    AuthStore? auth,
    ThemeController? theme,
    this.playActivation = true,
    this.splashDuration = Duration.zero,
  }) : auth = auth ?? AuthStore.guest(),
       theme = theme ?? ThemeController();

  final RatschStore store;

  /// Login state. Defaults to guest mode (no login screen), used by tests.
  final AuthStore auth;

  /// Light or dark look.
  final ThemeController theme;

  /// Animate the map filling with trees on start (off in tests).
  final bool playActivation;

  /// How long the full-screen logo shows at least on start (zero in tests).
  final Duration splashDuration;

  @override
  Widget build(BuildContext context) {
    return AuthScope(
      auth: auth,
      child: RatschScope(
        store: store,
        child: ThemeScope(
          controller: theme,
          child: RestyleOnThemeChange(
            controller: theme,
            builder: (context) => MaterialApp(
              title: 'Unterm Baum',
              debugShowCheckedModeBanner: false,
              theme: buildRatschTheme(),
              scrollBehavior: const _NoStretchScrollBehavior(),
              home: StartupSplash(
                minDuration: splashDuration,
                child: AuthGate(playActivation: playActivation),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows the login screen until the user signs in or continues as guest.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, this.playActivation = true});

  final bool playActivation;

  @override
  Widget build(BuildContext context) {
    return switch (AuthScope.of(context).status) {
      AuthStatus.restoring => const SplashView(),
      AuthStatus.signedOut => const LoginScreen(),
      AuthStatus.guest || AuthStatus.signedIn => HomeShell(
        key: ValueKey(AuthScope.of(context).user?.id),
        playActivation: playActivation,
      ),
    };
  }
}

/// No stretch/glow overscroll and no bounce.
class _NoStretchScrollBehavior extends MaterialScrollBehavior {
  const _NoStretchScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();
}

/// Bottom-nav shell: Map and My tree (the adopted tree). Other trees open as
/// an overlay over the map. Profile and the City dashboard live in the "⋮"
/// menu.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.playActivation = true});

  final bool playActivation;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _map = 0;
  static const _myTree = 1;

  int _index = _map;
  String? _selectedId;

  void _go(int i) => setState(() => _index = i);

  /// Your own tree opens in its tab, every other one over the map.
  void _openTree(String id) {
    setState(() => _selectedId = id);
    if (id == RatschScope.read(context).adoptedTreeId) {
      _go(_myTree);
    } else {
      TreeProfileScreen.openOverlay(context, id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          IndexedStack(
            index: _index,
            children: [
              // Animations only run in the tab that is showing
              TickerMode(
                enabled: _index == _map,
                child: MapScreen(
                  selectedId: _selectedId,
                  onSelect: (id) => setState(() => _selectedId = id),
                  onOpenTree: _openTree,
                  playActivation: widget.playActivation,
                ),
              ),
              TickerMode(
                enabled: _index == _myTree,
                child: MyTreeScreen(onFindTree: () => _go(_map)),
              ),
            ],
          ),
          if (AuthScope.of(context).isSignedIn)
            Positioned(
              top: 0,
              left: 14,
              right: 14,
              child: TreeAlertBanner(
                store: RatschScope.read(context),
                onOpenTree: () => _go(_myTree),
              ),
            ),
        ],
      ),
      bottomNavigationBar: RatschBottomNav(currentIndex: _index, onTap: _go),
    );
  }
}
