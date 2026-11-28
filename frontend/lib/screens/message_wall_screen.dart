import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/auth.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/community.dart';
import '../widgets/more_menu.dart';

/// "Message Wall": a tree's guestbook. Everyone can read it; only people who
/// adopted the tree can write on it. Backend trees keep their wall on the
/// server (`/trees/<id>/messages`).
class MessageWallScreen extends StatefulWidget {
  const MessageWallScreen({super.key, required this.treeId, this.onBack});

  final String treeId;
  final VoidCallback? onBack;

  @override
  State<MessageWallScreen> createState() => _MessageWallScreenState();
}

class _MessageWallScreenState extends State<MessageWallScreen> {
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  bool _anonymous = false;
  bool _sending = false;
  bool _loading = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final store = RatschScope.read(context);
    if (!store.hasRemoteWall(store.tree(widget.treeId))) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      await store.loadWall(widget.treeId);
    } on ApiException catch (e) {
      _loadError = e.message;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _composer.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  Future<void> _send(RatschStore store) async {
    final text = _composer.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await store.postToWall(widget.treeId, text, anonymous: _anonymous);
      _composer.clear();
      _composerFocus.unfocus();
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    } on StateError catch (e) {
      if (mounted) showToast(context, e.message);
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _delete(RatschStore store, WallPost post) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this message?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await store.deleteWallPost(post);
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final t = store.tree(widget.treeId);
    final posts = store.wallFor(t.id);
    // New messages (from the nearby-wall check or a refresh) are seen now.
    if (store.newWallCount(t.id) > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) store.markWallSeen(t.id);
      });
    }
    final canPost = store.canPostOnWall(t);
    final remoteWall = store.hasRemoteWall(t);
    final user = AuthScope.of(context).user;
    bool canDelete(WallPost p) =>
        p.backendId != null &&
        user != null &&
        (p.authorId == user.id || user.isAdmin);

    return ColoredBox(
      color: const Color(0xFFEFF3E6),
      child: Column(
        children: [
          _WallHeader(
            tree: t,
            postCount: posts.length,
            members: t.communitySize,
            onBack: widget.onBack,
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                children: [
                  _SeedQuestion(
                    treeName: t.name,
                    onAnswer: canPost
                        ? () {
                            _composer.text = 'Dear ${t.name}, ';
                            _composerFocus.requestFocus();
                          }
                        : null,
                  ),
                  const SizedBox(height: 10),
                  if (canPost)
                    _Composer(
                      controller: _composer,
                      focusNode: _composerFocus,
                      anonymous: _anonymous,
                      // Backend messages always carry the author's name.
                      onToggleAnonymous: remoteWall
                          ? null
                          : () => setState(() => _anonymous = !_anonymous),
                      sending: _sending,
                      onSend: () => _send(store),
                    )
                  else
                    _LockedComposer(treeName: t.name),
                  const SizedBox(height: 14),
                  if (_loading && posts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_loadError != null && posts.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(
                        children: [
                          Text(
                            _loadError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: RatschColors.muted),
                          ),
                          TextButton(
                            onPressed: _load,
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    )
                  else if (posts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          'No stories yet. Be the first!',
                          style: TextStyle(color: RatschColors.muted),
                        ),
                      ),
                    ),
                  for (final p in posts) ...[
                    _PostCard(
                      post: p,
                      now: store.now,
                      // Likes only exist on the mock walls so far.
                      onLike: p.backendId == null
                          ? () => store.toggleLike(p)
                          : null,
                      onDelete: canDelete(p) ? () => _delete(store, p) : null,
                    ),
                    const SizedBox(height: 10),
                  ],
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: RatschColors.line),
                    ),
                    child: Text(
                      'The stories stay rooted. Only people who adopted '
                      '${t.name} can write on its wall.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11,
                        color: RatschColors.muted,
                      ),
                    ),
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

class _WallHeader extends StatelessWidget {
  const _WallHeader({
    required this.tree,
    required this.postCount,
    required this.members,
    this.onBack,
  });
  final RatschTree tree;
  final int postCount;
  final int members;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: RatschColors.forest,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
          child: Column(
            children: [
              Row(
                children: [
                  CircleIconButton(
                    icon: Icons.arrow_back,
                    tooltip: 'Back to tree',
                    onTap: onBack,
                    background: Colors.white.withValues(alpha: 0.15),
                    color: Colors.white,
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => showCommunitySheet(context, tree),
                    child: InfoChip(
                      icon: Icons.people_outline,
                      label: '$members ${members == 1 ? 'member' : 'members'}',
                      foreground: RatschColors.forest,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const MoreMenuButton(),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.park,
                      color: Colors.white,
                      size: 30,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'MESSAGE WALL',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                            letterSpacing: 1,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          tree.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '$postCount ${postCount == 1 ? 'story' : 'stories'} · '
                          '${tree.place ?? tree.district}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeedQuestion extends StatelessWidget {
  const _SeedQuestion({required this.treeName, this.onAnswer});
  final String treeName;
  final VoidCallback? onAnswer;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              color: Color(0xFFFBE3D6),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.spa_outlined,
              size: 17,
              color: Color(0xFFC0623A),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Today's seed question",
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                ),
                Text(
                  'What would you tell $treeName after a long day?',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: RatschColors.muted,
                  ),
                ),
              ],
            ),
          ),
          if (onAnswer != null) ...[
            const SizedBox(width: 8),
            SizedBox(
              height: 32,
              child: FilledButton(
                onPressed: onAnswer,
                style: FilledButton.styleFrom(
                  backgroundColor: RatschColors.forest,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('Answer'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.anonymous,
    required this.onToggleAnonymous,
    required this.onSend,
    this.sending = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool anonymous;

  /// Null hides the "Anonymous" chip.
  final VoidCallback? onToggleAnonymous;
  final VoidCallback onSend;
  final bool sending;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          Row(
            children: [
              Avatar(
                anonymous ? 'Anonymous' : 'You',
                size: 30,
                profilePicturePath: anonymous
                    ? null
                    : context
                          .dependOnInheritedWidgetOfExactType<AuthScope>()
                          ?.notifier
                          ?.user
                          ?.profilePicturePath,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  maxLength: 280,
                  buildCounter: _hideCounter,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Write on the wall…',
                    hintStyle: const TextStyle(
                      fontSize: 13,
                      color: RatschColors.muted,
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFFF6F7F2),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                onPressed: sending ? null : onSend,
                tooltip: 'Post',
                icon: sending
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send, size: 16),
                style: IconButton.styleFrom(
                  backgroundColor: RatschColors.forest,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
          if (onToggleAnonymous != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                avatar: Icon(
                  Icons.visibility_off_outlined,
                  size: 14,
                  color: anonymous ? Colors.white : RatschColors.forest,
                ),
                label: const Text('Anonymous'),
                selected: anonymous,
                showCheckmark: false,
                onSelected: (_) => onToggleAnonymous!(),
                backgroundColor: RatschColors.mint,
                selectedColor: RatschColors.forest,
                side: BorderSide.none,
                shape: const StadiumBorder(),
                labelStyle: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: anonymous ? Colors.white : RatschColors.forest,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The 280-character limit is enforced without showing a counter.
  static Widget? _hideCounter(
    BuildContext context, {
    required int currentLength,
    required bool isFocused,
    required int? maxLength,
  }) => null;
}

class _LockedComposer extends StatelessWidget {
  const _LockedComposer({required this.treeName});
  final String treeName;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: RatschColors.sand,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(Icons.lock_outline, size: 20, color: RatschColors.forest),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Only people who adopted $treeName can write here. '
              'Tap the heart on its profile to adopt it.',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _PostCard extends StatelessWidget {
  const _PostCard({
    required this.post,
    required this.now,
    this.onLike,
    this.onDelete,
  });
  final WallPost post;
  final DateTime now;

  /// Null hides the like button.
  final VoidCallback? onLike;

  /// Null hides the delete button (not your message).
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final pinned = post.pinned;
    final fg = pinned ? Colors.white : RatschColors.ink;
    final sub = pinned ? Colors.white70 : RatschColors.muted;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pinned ? RatschColors.forest : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: pinned ? null : Border.all(color: RatschColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Avatar(
                post.author,
                size: 30,
                profilePicturePath: post.authorProfilePicturePath,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      post.author,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: fg,
                      ),
                    ),
                    Text(
                      pinned
                          ? 'Pinned · house rules'
                          : timeAgo(post.createdAt, now),
                      style: TextStyle(fontSize: 11, color: sub),
                    ),
                  ],
                ),
              ),
              if (pinned)
                const Icon(Icons.push_pin, size: 16, color: RatschColors.gold),
              if (onDelete != null)
                IconButton(
                  onPressed: onDelete,
                  tooltip: 'Delete',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.delete_outline, size: 18, color: sub),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            post.text,
            style: TextStyle(fontSize: 13.5, height: 1.4, color: fg),
          ),
          if (onLike != null) ...[
            const SizedBox(height: 6),
            InkWell(
              onTap: onLike,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      post.likedByMe ? Icons.favorite : Icons.favorite_border,
                      size: 16,
                      color: post.likedByMe ? const Color(0xFFC0504D) : sub,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${post.likes}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: sub,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
