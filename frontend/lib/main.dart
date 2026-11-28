import 'package:flutter/material.dart';

import 'data/mock_data.dart';
import 'screens/connect_unlock_screen.dart';
import 'screens/explore_map_screen.dart';
import 'screens/message_wall_screen.dart';
import 'screens/tree_profile_screen.dart';
import 'theme.dart';
import 'widgets/bottom_nav.dart';

void main() {
  runApp(const WurzelApp());
}

class WurzelApp extends StatelessWidget {
  const WurzelApp({super.key, this.simulateWalk = true});

  /// Disable in tests so no periodic timer is left running.
  final bool simulateWalk;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wurzel',
      debugShowCheckedModeBanner: false,
      theme: buildWurzelTheme(),
      scrollBehavior: const _NoStretchScrollBehavior(),
      home: HomeShell(simulateWalk: simulateWalk),
    );
  }
}

/// App-wide scrolling: no Android stretch/glow overscroll effect and no
/// iOS bounce. Content stops hard at the edges instead of being stretched.
class _NoStretchScrollBehavior extends MaterialScrollBehavior {
  const _NoStretchScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) =>
      child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();
}

/// Bottom-nav shell. Holds app state shared by the tabs: the selected tree,
/// which trees the user has rooted at, and the wall posts.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.simulateWalk = true});

  final bool simulateWalk;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _explore = 0;
  static const _treeTab = 1;
  static const _connect = 2;
  static const _wallTab = 3;

  int _index = _explore;
  TreeInfo _tree = stina;
  final Set<String> _rooted = {};
  final WallStore _wall = WallStore();

  @override
  void dispose() {
    _wall.dispose();
    super.dispose();
  }

  void _go(int i) => setState(() => _index = i);

  void _openTree(TreeInfo tree) => setState(() {
        _tree = tree;
        _index = _treeTab;
      });

  @override
  Widget build(BuildContext context) {
    final rooted = _rooted.contains(_tree.id);
    final Widget body = switch (_index) {
      _explore => ExploreMapScreen(
          rootedTreeIds: _rooted,
          onOpenTree: _openTree,
        ),
      _treeTab => TreeProfileScreen(
          key: ValueKey('tree-${_tree.id}'),
          tree: _tree,
          rooted: rooted,
          wall: _wall,
          onBack: () => _go(_explore),
          onOpenWall: () => _go(_wallTab),
          onConnect: () => _go(_connect),
        ),
      _connect => ConnectUnlockScreen(
          key: ValueKey('connect-${_tree.id}'),
          treeName: _tree.name,
          visitorsNearby: _tree.nearbyNow,
          simulateWalk: widget.simulateWalk,
          initiallyRooted: rooted,
          onRooted: () => setState(() => _rooted.add(_tree.id)),
          onClose: () => _go(_treeTab),
          onUnlocked: () => _go(_wallTab),
          onSuggestTree: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Suggest a tree — coming soon')),
          ),
        ),
      _ => MessageWallScreen(
          key: ValueKey('wall-${_tree.id}'),
          tree: _tree,
          rooted: rooted,
          wall: _wall,
          onBack: () => _go(_treeTab),
          onConnect: () => _go(_connect),
        ),
    };

    return Scaffold(
      body: body,
      bottomNavigationBar: WurzelBottomNav(currentIndex: _index, onTap: _go),
    );
  }
}
