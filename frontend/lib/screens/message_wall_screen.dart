import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/auth.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/community.dart';
import '../widgets/more_menu.dart';

/// "Message Wall": messages that hang at a tree, each left by one of its
/// adopters for another. Only the two of them see it. A message waits sealed
/// until its recipient opens it; after reading it is gone
/// (`/trees/<id>/messages`).
class MessageWallScreen extends StatefulWidget {
  const MessageWallScreen({
    super.key,
    required this.treeId,
    this.onBack,
    this.recipient,
    this.hint,
  });

  final String treeId;
  final VoidCallback? onBack;

  /// Opens with a message for this person started (keyboard up), e.g. when
  /// the tree suggested writing to them.
  final TreeMember? recipient;

  /// What the empty message field suggests writing.
  final String? hint;

  @override
  State<MessageWallScreen> createState() => _MessageWallScreenState();
}

class _MessageWallScreenState extends State<MessageWallScreen> {
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  TreeMember? _recipient;
  bool _sending = false;
  bool _loading = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _recipient = widget.recipient;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      if (widget.recipient != null) _composerFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _composer.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final store = RatschScope.read(context);
    final t = store.tree(widget.treeId);
    if (!store.hasRemoteWall(t)) return;
    store.refreshCommunity(t);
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

  /// The tree's other adopters (null while loading).
  List<TreeMember>? _members(RatschStore store, ApiUser? user) {
    final community = store.communityOf(
      store.tree(widget.treeId),
      myUsername: user?.username,
    );
    return community == null
        ? null
        : [
            for (final m in community)
              if (m.userId != null && m.userId != user?.id) m,
          ];
  }

  Future<void> _pickRecipient(List<TreeMember>? members) async {
    final picked = await showModalBottomSheet<TreeMember>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Who is this message for?',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
            if (members == null)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (members.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No one else adopted this tree yet.',
                  style: TextStyle(color: RatschColors.muted),
                ),
              ),
            for (final m in members ?? const <TreeMember>[])
              ListTile(
                visualDensity: const VisualDensity(vertical: -2),
                minVerticalPadding: 6,
                horizontalTitleGap: 12,
                leading: Avatar(m.name, size: 36),
                title: Text(m.name, style: const TextStyle(fontSize: 16)),
                selected: _recipient?.userId == m.userId,
                onTap: () => Navigator.pop(ctx, m),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _recipient = picked);
  }

  Future<void> _send(RatschStore store, List<TreeMember>? members) async {
    final text = _composer.text.trim();
    if (text.isEmpty || _sending) return;
    if (_recipient == null) {
      await _pickRecipient(members);
      if (_recipient == null) return;
    }
    setState(() => _sending = true);
    try {
      await store.postToWall(
        widget.treeId,
        text,
        recipientId: _recipient!.userId!,
      );
      _composer.clear();
      _composerFocus.unfocus();
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    } on StateError catch (e) {
      if (mounted) showToast(context, e.message);
    }
    if (mounted) setState(() => _sending = false);
  }

  /// Opens a sealed message for you, standing at the tree. Once you close
  /// it, it is gone.
  Future<void> _open(RatschStore store, WallPost post) async {
    final t = store.tree(widget.treeId);
    if (!store.inReach(t)) {
      showToast(
        context,
        'Walk to ${t.name} (within ${RatschStore.reachM.round()} m) '
        'to read it',
      );
      return;
    }
    if (post.locked) {
      // Fetched away from the tree: now that you're here, get its text
      try {
        await store.loadWall(t.id);
      } on ApiException catch (e) {
        if (mounted) showToast(context, e.message);
        return;
      }
      final fresh = store
          .wallFor(t.id)
          .where((p) => p.backendId == post.backendId && !p.locked);
      if (!mounted || fresh.isEmpty) return;
      post = fresh.first;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _OpenedMessage(post: post, now: store.now),
    );
    try {
      await store.readWallPost(post);
      if (mounted) showToast(context, 'The message has let go of the tree.');
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    } on StateError catch (e) {
      if (mounted) showToast(context, e.message);
    }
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
    final user = AuthScope.of(context).user;
    final members = _members(store, user);
    final posts = store.wallFor(t.id);
    // New messages (from the nearby-wall check or a refresh) are seen now.
    if (store.newWallCount(t.id) > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) store.markWallSeen(t.id);
      });
    }
    final canPost = store.canPostOnWall(t);
    // Leaving and reading messages only works standing at the tree
    final here = store.inReach(t);
    bool forMe(WallPost p) => user != null && p.recipientId == user.id;
    final waiting = posts.where(forMe).length;

    return ColoredBox(
      color: RatschColors.soft(const Color(0xFFEFF3E6)),
      child: Column(
        children: [
          _WallHeader(
            tree: t,
            waiting: waiting,
            sent: posts.length - waiting,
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
                  if (!store.hasRemoteWall(t))
                    const _Notice(
                      icon: Icons.login,
                      text:
                          'Log in to leave messages for the other people '
                          'who adopted this tree.',
                    )
                  else if (canPost && !here)
                    _Notice(
                      icon: Icons.near_me_outlined,
                      text:
                          'Walk to ${t.name} (within '
                          '${RatschStore.reachM.round()} m) to leave a '
                          'message or read the ones waiting for you.',
                    )
                  else if (canPost)
                    _Composer(
                      controller: _composer,
                      focusNode: _composerFocus,
                      recipient: _recipient,
                      hint: widget.hint,
                      onPickRecipient: () => _pickRecipient(members),
                      sending: _sending,
                      onSend: () => _send(store, members),
                    )
                  else
                    _Notice(
                      icon: Icons.lock_outline,
                      text:
                          'Only people who adopted ${t.name} can leave '
                          'messages here. Tap the heart on its profile to '
                          'adopt it.',
                    ),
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
                            style: TextStyle(color: RatschColors.muted),
                          ),
                          TextButton(
                            onPressed: _load,
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    )
                  else if (posts.isEmpty && store.hasRemoteWall(t))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          'No messages hanging here for you.',
                          style: TextStyle(color: RatschColors.muted),
                        ),
                      ),
                    ),
                  for (final p in posts) ...[
                    if (forMe(p))
                      _SealedCard(
                        post: p,
                        now: store.now,
                        here: here,
                        onOpen: () => _open(store, p),
                      )
                    else
                      _MessageCard(
                        post: p,
                        now: store.now,
                        onDelete:
                            user != null &&
                                (p.authorId == user.id || user.isAdmin)
                            ? () => _delete(store, p)
                            : null,
                      ),
                    const SizedBox(height: 10),
                  ],
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: RatschColors.card.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: RatschColors.line),
                    ),
                    child: Text(
                      'Messages hang here for one person and let go of the '
                      'tree once they are read.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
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
    required this.waiting,
    required this.sent,
    required this.members,
    this.onBack,
  });
  final RatschTree tree;
  final int waiting;
  final int sent;
  final int members;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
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
                            fontSize: 12.5,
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
                          '$waiting waiting for you · $sent sent · '
                          '${tree.place ?? tree.district}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13.5,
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
            decoration: BoxDecoration(
              color: RatschColors.soft(const Color(0xFFFBE3D6)),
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
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
                Text(
                  'What would you tell $treeName after a long day?',
                  style: TextStyle(fontSize: 14, color: RatschColors.muted),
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
                    fontSize: 14,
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
    required this.recipient,
    required this.onPickRecipient,
    required this.onSend,
    this.sending = false,
    this.hint,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final TreeMember? recipient;
  final String? hint;
  final VoidCallback onPickRecipient;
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
              Avatar('You', size: 30),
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
                  style: const TextStyle(fontSize: 14.5),
                  decoration: InputDecoration(
                    hintText: hint ?? 'Write on the wall…',
                    hintStyle: TextStyle(
                      fontSize: 14.5,
                      color: RatschColors.muted,
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: RatschColors.soft(const Color(0xFFF6F7F2)),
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
                tooltip: 'Hang it at the tree',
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
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: _ComposerChip(
              icon: recipient == null
                  ? Icons.person_add_alt
                  : Icons.person_outline,
              label: recipient == null
                  ? 'Choose recipient'
                  : 'For ${recipient!.name}',
              selected: recipient != null,
              trailing: Icons.arrow_drop_down,
              onTap: onPickRecipient,
            ),
          ),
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

class _ComposerChip extends StatelessWidget {
  const _ComposerChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.trailing,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : RatschColors.forest;
    return ActionChip(
      onPressed: onTap,
      avatar: Icon(icon, size: 14, color: fg),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          if (trailing != null) Icon(trailing, size: 16, color: fg),
        ],
      ),
      backgroundColor: selected ? RatschColors.forest : RatschColors.mint,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: fg,
      ),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});
  final IconData icon;
  final String text;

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
          Icon(icon, size: 20, color: RatschColors.forest),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14.5))),
        ],
      ),
    );
  }
}

/// A message waiting for you, still sealed: tap to read it.
class _SealedCard extends StatelessWidget {
  const _SealedCard({
    required this.post,
    required this.now,
    required this.here,
    required this.onOpen,
  });
  final WallPost post;
  final DateTime now;

  /// You stand at the tree (else it can't be opened yet).
  final bool here;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: RatschColors.forest,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: here ? onOpen : null,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Avatar(post.author, size: 34),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${post.author} left you a message',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${timeAgo(post.createdAt, now)} · '
                      '${here ? 'tap to read, then it lets go' : 'walk to the tree to read it'}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                here ? Icons.mail_outline : Icons.near_me_outlined,
                color: RatschColors.gold,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The opened message; closing it lets it go.
class _OpenedMessage extends StatelessWidget {
  const _OpenedMessage({required this.post, required this.now});
  final WallPost post;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Avatar(post.author, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  post.author,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  timeAgo(post.createdAt, now),
                  style: TextStyle(fontSize: 13.5, color: RatschColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(post.text, style: const TextStyle(fontSize: 16, height: 1.4)),
          const SizedBox(height: 14),
          Text(
            'Once you close it, it lets go of the tree.',
            style: TextStyle(fontSize: 14, color: RatschColors.muted),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// A message you left, waiting to be read.
class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.post, required this.now, this.onDelete});
  final WallPost post;
  final DateTime now;

  /// Null hides the delete button.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: RatschColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: RatschColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Avatar(post.author, size: 30),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'For ${post.recipient ?? 'a neighbour'} · '
                      'waiting to be read',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: RatschColors.ink,
                      ),
                    ),
                    Text(
                      timeAgo(post.createdAt, now),
                      style: TextStyle(
                        fontSize: 13.5,
                        color: RatschColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (onDelete != null)
                IconButton(
                  onPressed: onDelete,
                  tooltip: 'Delete',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: RatschColors.muted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            post.text,
            style: TextStyle(
              fontSize: 15,
              height: 1.4,
              color: RatschColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}
