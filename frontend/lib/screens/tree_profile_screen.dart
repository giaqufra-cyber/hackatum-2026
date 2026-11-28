import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/auth.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/more_menu.dart';
import '../widgets/tree_illustration.dart';
import '../widgets/tree_weather_view.dart';
import 'give_flow_screen.dart';
import 'take_flow_screen.dart';

/// Screen 2 — Tree profile: the tree's 3D model (`GET /trees/<id>/model`),
/// a few facts and the Adopt / Give / Take actions.
class TreeProfileScreen extends StatelessWidget {
  const TreeProfileScreen({super.key, required this.treeId, this.onBack});

  final String treeId;
  final VoidCallback? onBack;

  void _give(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => GiveFlowScreen(treeId: treeId)),
  );

  void _take(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => TakeFlowScreen(treeId: treeId)),
  );

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final t = store.tree(treeId);
    final adopted = store.adoptedTreeId == t.id;
    final hanging = store.hangingFor(t.id);
    final illustration = TreeIllustration(
      key: ValueKey('tree-${t.id}-${store.ornaments(t)}'),
      ornamentColors: store.ornamentColors(t),
      threshold: RatschStore.lightUpThreshold,
    );

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                CircleIconButton(
                  icon: Icons.map_outlined,
                  tooltip: 'Back to map',
                  onTap: onBack,
                ),
                const Spacer(),
                const MoreMenuButton(),
              ],
            ),
          ),
          Expanded(
            child: t.backendId != null
                ? TreeWeatherView(
                    key: ValueKey('weather-${t.backendId}'),
                    backendId: t.backendId!,
                    lat: t.lat,
                    lon: t.lon,
                    fallback: illustration,
                  )
                : illustration,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        t.title,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: adopted ? 'Leave ${t.name}' : 'Adopt',
                      onPressed: () => adopted
                          ? _confirmLeave(context, store, t)
                          : _confirmAdopt(context, store, t),
                      icon: Icon(
                        adopted ? Icons.favorite : Icons.favorite_border,
                        color: adopted
                            ? const Color(0xFFC0504D)
                            : RatschColors.forest,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${t.species} · ~${t.ageYears} years · ${t.heightM} m · '
                  '${t.place ?? t.district}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: RatschColors.muted,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _give(context),
                        style: pillButton(),
                        child: const Text('Give'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: hanging.isEmpty
                            ? null
                            : () => _take(context),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: RatschColors.forest,
                          side: const BorderSide(color: RatschColors.line),
                          shape: const StadiumBorder(),
                          minimumSize: const Size.fromHeight(48),
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: Text(
                          hanging.isEmpty
                              ? 'Nothing hanging'
                              : 'Take a gift (${hanging.length})',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _confirmAdopt(BuildContext context, RatschStore store, RatschTree t) {
    final current = store.adoptedTree;
    if (current != null) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('You already adopted ${current.name}'),
          content: Text(
            'One person, one tree. Open ${current.name} and leave it first, '
            'then you can adopt ${t.name}.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Adopt ${t.name}?'),
        content: Text(
          'One person, one tree. ${t.name} becomes your tree until you leave it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await store.adopt(t.id);
                if (context.mounted) {
                  showToast(context, '${t.name} is now your tree');
                }
              } on ApiException catch (e) {
                // 409: adopted another tree elsewhere (e.g. on another
                // device), so pick up the backend state.
                if (e.statusCode == 409) _resync(context, store);
                if (context.mounted) showToast(context, e.message);
              }
            },
            child: const Text('Adopt'),
          ),
        ],
      ),
    );
  }

  /// Reloads the user's adoption from `GET /auth/me`.
  void _resync(BuildContext context, RatschStore store) {
    final api = AuthScope.read(context).api;
    api
        .me()
        .then((u) => store.syncAdoption(u.adoptedTreeId))
        .catchError((Object _) {});
  }

  void _confirmLeave(BuildContext context, RatschStore store, RatschTree t) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Leave ${t.name}?'),
        content: Text(
          '${t.name} will no longer be your tree. You can adopt another one '
          'afterwards.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await store.leave();
                if (context.mounted) showToast(context, 'You left ${t.name}');
              } on ApiException catch (e) {
                if (e.statusCode == 404) _resync(context, store);
                if (context.mounted) showToast(context, e.message);
              }
            },
            child: const Text('Leave'),
          ),
        ],
      ),
    );
  }
}
