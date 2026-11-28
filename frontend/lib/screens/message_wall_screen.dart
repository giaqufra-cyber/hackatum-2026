import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// "Message Wall": a tree's guestbook. Posting needs the tree to be rooted
/// (you were within 25m).
class MessageWallScreen extends StatefulWidget {
  const MessageWallScreen({
    super.key,
    required this.tree,
    required this.rooted,
    required this.wall,
    this.onBack,
    this.onConnect,
  });

  final TreeInfo tree;
  final bool rooted;
  final WallStore wall;
  final VoidCallback? onBack;
  final VoidCallback? onConnect;

  @override
  State<MessageWallScreen> createState() => _MessageWallScreenState();
}

class _MessageWallScreenState extends State<MessageWallScreen> {
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  bool _anonymous = false;

  @override
  void dispose() {
    _composer.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _send() {
    final text = _composer.text.trim();
    if (text.isEmpty) return;
    widget.wall.add(widget.tree.id, text, anonymous: _anonymous);
    _composer.clear();
    _composerFocus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tree;
    return ColoredBox(
      color: const Color(0xFFEFF3E6),
      child: Column(
        children: [
          _WallHeader(tree: t, onBack: widget.onBack),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.wall,
              builder: (context, _) {
                final posts = widget.wall.postsFor(t.id);
                return ListView(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                  children: [
                    _SeedQuestion(
                      treeName: t.name,
                      onAnswer: widget.rooted
                          ? () {
                              _composer.text = 'Dear ${t.name}, ';
                              _composerFocus.requestFocus();
                            }
                          : widget.onConnect,
                    ),
                    const SizedBox(height: 10),
                    if (widget.rooted)
                      _Composer(
                        controller: _composer,
                        focusNode: _composerFocus,
                        anonymous: _anonymous,
                        onToggleAnonymous: () =>
                            setState(() => _anonymous = !_anonymous),
                        onPhoto: () => _toast('Photos — coming soon'),
                        onVoice: () => _toast('Voice notes — coming soon'),
                        onSend: _send,
                      )
                    else
                      _LockedComposer(treeName: t.name, onConnect: widget.onConnect),
                    const SizedBox(height: 14),
                    const Row(
                      children: [
                        Icon(Icons.push_pin_outlined,
                            size: 12, color: WurzelColors.muted),
                        SizedBox(width: 4),
                        Text(
                          'PINNED BY TREE ELDER',
                          style: TextStyle(
                            fontSize: 10,
                            letterSpacing: 0.8,
                            fontWeight: FontWeight.w700,
                            color: WurzelColors.muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _PinnedCard(treeName: t.name),
                    const SizedBox(height: 12),
                    if (posts.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            'No stories yet. Be the first!',
                            style: TextStyle(color: WurzelColors.muted),
                          ),
                        ),
                      ),
                    for (final p in posts) ...[
                      MessageCard(
                        post: p,
                        onLike: () => widget.wall.toggleLike(p),
                        onJoin: () => widget.wall.toggleJoin(p),
                        onReply: () => _toast('Replies — coming soon'),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: WurzelColors.line),
                      ),
                      child: const Text(
                        'The stories stay rooted. Messages can only be posted '
                        'within 25m to keep it real.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, color: WurzelColors.muted),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _WallHeader extends StatelessWidget {
  const _WallHeader({required this.tree, this.onBack});
  final TreeInfo tree;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: WurzelColors.forest,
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
                    tooltip: 'Back',
                    onTap: onBack,
                    background: Colors.white.withValues(alpha: 0.15),
                    color: Colors.white,
                  ),
                  const Spacer(),
                  InfoChip(
                    icon: Icons.circle,
                    label: 'Live • ${tree.nearbyNow} here now',
                    foreground: WurzelColors.forest,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  PhotoPlaceholder(colors: tree.photo, width: 54, height: 54),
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
                          '${tree.storiesCount} stories • Shared roots since 2024',
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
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
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: WurzelColors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              color: Color(0xFFFBE3D6),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.spa_outlined, size: 17, color: Color(0xFFC0623A)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Today's seed question",
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: WurzelColors.ink,
                  ),
                ),
                Text(
                  'What would you tell $treeName after a long day?',
                  style: const TextStyle(fontSize: 11.5, color: WurzelColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 32,
            child: FilledButton(
              onPressed: onAnswer,
              style: FilledButton.styleFrom(
                backgroundColor: WurzelColors.forest,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              child: const Text('Answer'),
            ),
          ),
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
    required this.onPhoto,
    required this.onVoice,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool anonymous;
  final VoidCallback onToggleAnonymous;
  final VoidCallback onPhoto;
  final VoidCallback onVoice;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: WurzelColors.line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Avatar(anonymous ? anonymousPerson : you, size: 30),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Leave a trace note…',
                    hintStyle:
                        const TextStyle(fontSize: 13, color: WurzelColors.muted),
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFFF6F7F2),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                onPressed: onSend,
                tooltip: 'Post',
                icon: const Icon(Icons.send, size: 16),
                style: IconButton.styleFrom(
                  backgroundColor: WurzelColors.forest,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _ComposerChip(icon: Icons.photo_outlined, label: 'Photo', onTap: onPhoto),
              const SizedBox(width: 6),
              _ComposerChip(icon: Icons.mic_none, label: 'Voice', onTap: onVoice),
              const SizedBox(width: 6),
              _ComposerChip(
                icon: Icons.visibility_off_outlined,
                label: 'Anonymous',
                selected: anonymous,
                onTap: onToggleAnonymous,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ComposerChip extends StatelessWidget {
  const _ComposerChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? WurzelColors.forest : WurzelColors.mint,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: selected ? Colors.white : WurzelColors.forest),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : WurzelColors.forest,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LockedComposer extends StatelessWidget {
  const _LockedComposer({required this.treeName, this.onConnect});
  final String treeName;
  final VoidCallback? onConnect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: WurzelColors.sand,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(Icons.lock_outline, size: 20, color: WurzelColors.forest),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Get within 25m of $treeName to leave a note.',
              style: const TextStyle(fontSize: 12, color: WurzelColors.ink),
            ),
          ),
          TextButton(
            onPressed: onConnect,
            child: const Text(
              'Connect',
              style: TextStyle(fontWeight: FontWeight.w700, color: WurzelColors.forest),
            ),
          ),
        ],
      ),
    );
  }
}

class _PinnedCard extends StatelessWidget {
  const _PinnedCard({required this.treeName});
  final String treeName;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: WurzelColors.forest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.campaign_outlined, size: 14, color: Color(0xFFF2C76E)),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'House rules: be kind, no spam, care for nature.',
                  style: TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Welcome to $treeName! Picnics yes, carving no. Take your trash, '
            'leave a story. — Sepp',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
