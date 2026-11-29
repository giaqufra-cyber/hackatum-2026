import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/auth.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/envelope.dart';
import '../widgets/community.dart';
import '../widgets/more_menu.dart';
import '../widgets/tree_chat.dart';
import '../widgets/tree_illustration.dart';
import '../widgets/tree_weather_view.dart';
import 'give_flow_screen.dart';
import 'message_wall_screen.dart';
import 'report_problem_screen.dart';
import 'take_flow_screen.dart';

/// Screen 2 — Tree profile: the tree's 3D model (`GET /trees/<id>/model`),
/// a few facts, the Adopt / Give / Take actions and, on your adopted tree, a
/// chat bar at the bottom: the tree answers in a speech bubble above its crown. Shown in the "My tree"
/// tab for the adopted tree and as an overlay over the map for all others.
class TreeProfileScreen extends StatelessWidget {
  const TreeProfileScreen({super.key, required this.treeId, this.onClose});

  final String treeId;

  /// Shows a close button (in the map overlay).
  final VoidCallback? onClose;

  /// For trees without a chat.
  static final _notTyping = ValueNotifier(false);

  /// Opens [treeId] as an overlay over the current screen.
  static Future<void> openOverlay(BuildContext context, String treeId) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: RatschColors.cream,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        clipBehavior: Clip.antiAlias,
        builder: (ctx) => Padding(
          // Keep the chat bar above the keyboard.
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: FractionallySizedBox(
            heightFactor: 0.94,
            child: SafeArea(
              top: false,
              child: TreeProfileScreen(
                treeId: treeId,
                onClose: () => Navigator.pop(ctx),
              ),
            ),
          ),
        ),
      );

  void _give(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => GiveFlowScreen(treeId: treeId)),
  );

  void _take(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => TakeFlowScreen(treeId: treeId)),
  );

  /// Tell the city's tree care about a problem at the tree (a mockup).
  void _report(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ReportProblemScreen(treeId: treeId),
    ),
  );

  /// The tree's message wall: messages its adopters leave for each other.
  void _openWall(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (ctx) => Scaffold(
        body: MessageWallScreen(
          treeId: treeId,
          onBack: () => Navigator.pop(ctx),
        ),
      ),
    ),
  );

  /// The tree suggested writing to [n]: opens the message wall with a
  /// message for them started; afterwards the tree checks whom to suggest
  /// next (the one you wrote to is done).
  Future<void> _writeTo(BuildContext context, TreeChat chat, Nudge n) async {
    final api = AuthScope.read(context).api;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          body: MessageWallScreen(
            treeId: treeId,
            onBack: () => Navigator.pop(ctx),
            recipient: n.member,
            hint: n.positive
                ? 'Congratulate ${n.name}…'
                : 'A few kind words for ${n.name}…',
          ),
        ),
      ),
    );
    await chat.loadNudges(api);
  }

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final t = store.tree(treeId);
    final adopted = store.adoptedTreeId == t.id;
    // Hanging, taking and reading only work standing at the tree
    final here = store.inReach(t);
    final envelopes = store.envelopesFor(t.id);
    final personalUnread = adopted ? store.unreadPersonalMessages(t.id) : 0;
    // Prepaid things first, then the notes everyone can read.
    final hanging = [...store.hangingFor(t.id), ...store.notesFor(t.id)];
    final illustration = TreeIllustration(
      key: ValueKey('tree-${t.id}-${store.ornaments(t)}'),
      ornamentColors: store.ornamentColors(t),
      threshold: RatschStore.lightUpThreshold,
    );
    // Only your adopted tree talks to you (and only backend trees can: the
    // chat needs a login).
    final chat = adopted && t.backendId != null ? TreeChat.of(t) : null;

    return _GiftPoller(
      key: ValueKey('gifts-${t.id}'),
      treeId: t.id,
      child: SafeArea(
        bottom: false,
        // Fills the screen when everything fits; scrolls on short screens
        // (or with many things hanging) instead of overflowing.
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Row(
                      children: [
                        if (onClose != null)
                          CircleIconButton(
                            icon: Icons.close,
                            tooltip: 'Close',
                            onTap: onClose,
                          ),
                        const Spacer(),
                      ],
                    ),
                  ),
                  Expanded(
                    // Keeps the tree visible when the screen is too short.
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 340),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (t.backendId != null)
                            TreeWeatherView(
                              key: ValueKey('weather-${t.backendId}'),
                              backendId: t.backendId!,
                              // Envelopes on the trunk: cream for unread
                              // notes, red for personal messages
                              envelopes: envelopes.notes,
                              personal: envelopes.personal,
                              // green for what the tree itself posted
                              treePosts: envelopes.tree,
                              // …and the gifts waiting on it, from the crown
                              gifts: store.hangingItemsFor(t.id),
                              fallback: illustration,
                            )
                          else
                            illustration,
                          if (chat != null)
                            // Lets you see the whole tree first.
                            Positioned.fill(
                              child: _DelayedFadeIn(
                                // A new chat (another tree, or someone else
                                // signed in) starts with a fresh chat bar.
                                key: ObjectKey(chat),
                                child: Stack(
                                  children: [
                                    // Below the weather chip, above the crown.
                                    Positioned(
                                      left: 28,
                                      right: 28,
                                      top: 48,
                                      // Lets touches through, but for the
                                      // buttons of a suggestion.
                                      child: TreeChatBubble(
                                        chat: chat,
                                        api: AuthScope.of(context).api,
                                        onWrite: (n) =>
                                            _writeTo(context, chat, n),
                                      ),
                                    ),
                                    Positioned(
                                      right: 28,
                                      bottom: 74,
                                      child: IgnorePointer(
                                        child: TreeChatQuestion(chat: chat),
                                      ),
                                    ),
                                    // Show / hide the speech bubbles (top right; the weather
                                    // chip is top left).
                                    const Positioned(
                                      top: 8,
                                      right: 20,
                                      child: TreeChatBubbleToggle(),
                                    ),
                                    // The chat bar, at the bottom of the tree view.
                                    Positioned(
                                      left: 22,
                                      right: 22,
                                      bottom: 8,
                                      child: TreeChatInput(
                                        chat: chat,
                                        api: AuthScope.of(context).api,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  // While typing, make room for the tree and its answer.
                  ValueListenableBuilder<bool>(
                    valueListenable: chat?.typing ?? _notTyping,
                    builder: (context, typing, _) => typing
                        ? const SizedBox(height: 8)
                        : Padding(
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
                                      tooltip: 'Report a problem',
                                      onPressed: () => _report(context),
                                      icon: Icon(
                                        Icons.build_outlined,
                                        color: RatschColors.forest,
                                      ),
                                    ),
                                    // Messages are between the tree's
                                    // adopters: only on your own tree
                                    if (adopted)
                                      IconButton(
                                        tooltip: personalUnread > 0
                                            ? '$personalUnread unread personal messages'
                                            : 'Messages at ${t.name}',
                                        onPressed: () => _openWall(context),
                                        icon: Badge.count(
                                          count: personalUnread,
                                          isLabelVisible: personalUnread > 0,
                                          child: Icon(
                                            Icons.forum_outlined,
                                            color: RatschColors.forest,
                                          ),
                                        ),
                                      ),
                                    IconButton(
                                      tooltip: adopted
                                          ? 'Leave ${t.name}'
                                          : 'Adopt',
                                      onPressed: () => adopted
                                          ? _confirmLeave(context, store, t)
                                          : _confirmAdopt(context, store, t),
                                      icon: Icon(
                                        adopted
                                            ? Icons.favorite
                                            : Icons.favorite_border,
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
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: RatschColors.muted,
                                  ),
                                ),
                                if (t.introduction?.trim().isNotEmpty ??
                                    false) ...[
                                  const SizedBox(height: 8),
                                  _Introduction(
                                    key: ValueKey('intro-${t.id}'),
                                    text: t.introduction!.trim(),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                CommunityRow(tree: t),
                                if (hanging.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  _HangingStrip(
                                    tree: t,
                                    gifts: hanging,
                                    onTap: here ? () => _take(context) : null,
                                  ),
                                ],
                                const SizedBox(height: 10),
                                // Away from the tree: "Walk there" next to it
                                Row(
                                  children: [
                                    Expanded(
                                      child: FilledButton(
                                        onPressed: here
                                            ? () => _give(context)
                                            : null,
                                        style: pillButton(),
                                        child: const Text('Hang something'),
                                      ),
                                    ),
                                    if (!here) ...[
                                      const SizedBox(width: 8),
                                      Expanded(child: _WalkThere(tree: t)),
                                    ],
                                  ],
                                ),
                                if (!here) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    '${formatDistance(store.distanceToM(t))} '
                                    'away · be within '
                                    '${RatschStore.reachM.round()} m to hang, '
                                    'take or read messages.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: RatschColors.muted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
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

/// Shows [child] [delay] after it comes on screen, fading it in; until then
/// it can't be tapped. In a tab that is not showing (TickerMode off) it waits
/// and starts over when the tab is opened, so the delay plays every time.
class _DelayedFadeIn extends StatefulWidget {
  const _DelayedFadeIn({super.key, required this.child});

  static const delay = Duration(milliseconds: 750);

  final Widget child;

  @override
  State<_DelayedFadeIn> createState() => _DelayedFadeInState();
}

class _DelayedFadeInState extends State<_DelayedFadeIn> {
  Timer? _timer;
  bool _shown = false;
  bool? _onScreen;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onScreen = TickerMode.valuesOf(context).enabled;
    if (onScreen == _onScreen) return;
    _onScreen = onScreen;
    _timer?.cancel();
    _shown = false;
    if (onScreen) {
      _timer = Timer(_DelayedFadeIn.delay, () => setState(() => _shown = true));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !_shown,
    child: AnimatedOpacity(
      opacity: _shown ? 1 : 0,
      // Hidden at once when leaving, faded in when coming back
      duration: _shown ? const Duration(milliseconds: 300) : Duration.zero,
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

/// The tree introducing itself (from the backend's `introduction`): three
/// lines, tap to read all of it.
class _Introduction extends StatefulWidget {
  const _Introduction({super.key, required this.text});

  final String text;

  @override
  State<_Introduction> createState() => _IntroductionState();
}

class _IntroductionState extends State<_Introduction> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() => _expanded = !_expanded),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        alignment: Alignment.topCenter,
        child: Text(
          widget.text,
          maxLines: _expanded ? null : 3,
          overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15.5,
            height: 1.4,
            fontStyle: FontStyle.italic,
            color: RatschColors.ink,
          ),
        ),
      ),
    );
  }
}

/// The "My tree" tab: always the adopted tree, or a hint to find one.
class MyTreeScreen extends StatelessWidget {
  const MyTreeScreen({super.key, required this.onFindTree});

  /// Switches to the map.
  final VoidCallback onFindTree;

  @override
  Widget build(BuildContext context) {
    final id = RatschScope.of(context).adoptedTreeId;
    if (id != null) {
      return TreeProfileScreen(key: ValueKey('my-tree-$id'), treeId: id);
    }
    return SafeArea(
      child: Stack(
        children: [
          const Positioned(top: 8, right: 12, child: MoreMenuButton()),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.park_outlined,
                    size: 56,
                    color: RatschColors.forest,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'No tree adopted yet',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Open a tree on the map and tap the heart to make it yours.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: RatschColors.muted),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: onFindTree,
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: const Text('Find a tree'),
                    style: pillButton(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps [treeId]'s gifts fresh while its profile is on screen: loads them
/// when it opens and every [interval] after, so things hung from another
/// phone show up (and the "Nothing hanging" button turns into "See what's hanging").
class _GiftPoller extends StatefulWidget {
  const _GiftPoller({super.key, required this.treeId, required this.child});

  final String treeId;
  final Widget child;

  static const interval = Duration(seconds: 15);

  @override
  State<_GiftPoller> createState() => _GiftPollerState();
}

class _GiftPollerState extends State<_GiftPoller> {
  Timer? _timer;
  RatschStore? _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = RatschScope.of(context);
    if (identical(store, _store)) return;
    _store = store;
    _refresh();
    _timer?.cancel();
    _timer = Timer.periodic(_GiftPoller.interval, (_) => _refresh());
  }

  void _refresh() {
    final store = _store;
    if (store == null || !store.hasRemoteGifts(store.tree(widget.treeId))) {
      return;
    }
    store
        .loadGifts(widget.treeId)
        .catchError((Object _) {}); // offline: keep what we have
    // What the tree itself posted (a green envelope while unread)
    store.loadTreePosts(widget.treeId).catchError((Object _) {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// What is hanging on the tree right now: one chip per prepaid thing, with
/// its shop and age. Tapping one opens the Take flow.
class _HangingStrip extends StatefulWidget {
  const _HangingStrip({
    required this.tree,
    required this.gifts,
    required this.onTap,
  });

  final RatschTree tree;
  final List<Gift> gifts;

  /// Null away from the tree: shown, but nothing can be taken or read.
  final VoidCallback? onTap;

  @override
  State<_HangingStrip> createState() => _HangingStripState();
}

class _HangingStripState extends State<_HangingStrip> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final tree = widget.tree;
    final gifts = widget.gifts;
    final onTap = widget.onTap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Hanging on ${tree.name}',
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        // Horizontally scrollable; mouse/trackpad drag enabled too, since the
        // app-wide scroll behaviour only drags with touch.
        ScrollConfiguration(
          behavior: ScrollConfiguration.of(context)
              .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: gifts.length > 1,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SizedBox(
                height: 52,
                child: ListView.separated(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  itemCount: gifts.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final g = gifts[i];
                    final isNote = g.item == null;
                    final shop = g.shopId == null
                        ? null
                        : store.shop(g.shopId!);
                    final color = g.tier.color;
                    return Semantics(
                      button: true,
                      excludeSemantics: true,
                      label: isNote
                          ? 'Note from ${g.author}'
                          : 'Hanging ${g.item!.label} from '
                                '${shop?.name ?? 'a partner shop'}',
                      child: Material(
                        color: color.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: onTap,
                          child: Tooltip(
                            message: isNote
                                ? 'Note from ${g.author}'
                                : '${g.item!.label} · ${shop?.name ?? 'Partner shop'}',
                            child: Container(
                              width: 52,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: color.withValues(alpha: 0.3),
                                ),
                              ),
                              // Notes look like the envelopes on the tree
                              child: isNote
                                  ? const EnvelopeIcon(size: 32)
                                  : Icon(g.item!.icon, color: color),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Away from the tree: walks you there (debug, smoothly; see
/// [RatschStore.walkToTree]).
class _WalkThere extends StatelessWidget {
  const _WalkThere({required this.tree});
  final RatschTree tree;

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final walking = store.walking;
    return OutlinedButton.icon(
      onPressed: walking ? null : () => store.walkToTree(tree),
      style: OutlinedButton.styleFrom(
        foregroundColor: RatschColors.forest,
        minimumSize: const Size(0, 48),
        side: BorderSide(color: RatschColors.forest),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
      ),
      icon: walking
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.directions_walk, size: 18),
      label: Text(
        walking ? 'Walking…' : 'Walk there',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
