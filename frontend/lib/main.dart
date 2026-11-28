import 'package:flutter/material.dart';

import 'data/store.dart';
import 'screens/map_screen.dart';
import 'screens/merchant_screen.dart';
import 'screens/message_wall_screen.dart';
import 'screens/tree_profile_screen.dart';
import 'theme.dart';
import 'widgets/bottom_nav.dart';

void main() {
  runApp(RatschApp(store: RatschStore()));
}

class RatschApp extends StatelessWidget {
  const RatschApp({super.key, required this.store, this.playActivation = true});

  final RatschStore store;

  /// Animate the map filling with trees on start (off in tests).
  final bool playActivation;

  @override
  Widget build(BuildContext context) {
    return RatschScope(
      store: store,
      child: MaterialApp(
        title: 'Ratsch-Baum',
        debugShowCheckedModeBanner: false,
        theme: buildRatschTheme(),
        scrollBehavior: const _NoStretchScrollBehavior(),
        home: HomeShell(playActivation: playActivation),
      ),
    );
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

/// Bottom-nav shell: Map, Tree, Wall and Shop (merchant view). The City
/// dashboard lives in the "⋮" menu.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.playActivation = true});

  final bool playActivation;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _map = 0;
  static const _tree = 1;
  static const _wall = 2;

  int _index = _map;
  String? _selectedId;
  String? _treeId;

  void _go(int i) => setState(() => _index = i);

  void _openTree(String id) => setState(() {
    _treeId = id;
    _selectedId = id;
    _index = _tree;
  });

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final treeId = _treeId ?? store.adoptedTreeId ?? store.demoTree.id;
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          MapScreen(
            selectedId: _selectedId,
            onSelect: (id) => setState(() => _selectedId = id),
            onOpenTree: _openTree,
            playActivation: widget.playActivation,
          ),
          TreeProfileScreen(
            key: ValueKey('tree-$treeId'),
            treeId: treeId,
            onBack: () => _go(_map),
            onOpenWall: () => _go(_wall),
          ),
          MessageWallScreen(
            key: ValueKey('wall-$treeId'),
            treeId: treeId,
            onBack: () => _go(_tree),
          ),
          const MerchantScreen(),
        ],
      ),
      bottomNavigationBar: RatschBottomNav(currentIndex: _index, onTap: _go),
    );
  }
}
