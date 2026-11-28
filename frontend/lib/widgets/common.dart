import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../theme.dart';

/// Round avatar with an initial (photo placeholder).
class Avatar extends StatelessWidget {
  const Avatar(this.person, {super.key, this.size = 32, this.border = false});

  final Person person;
  final double size;
  final bool border;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: person.color,
        shape: BoxShape.circle,
        border: border ? Border.all(color: Colors.white, width: 2) : null,
      ),
      child: Text(
        person.initial,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.42,
        ),
      ),
    );
  }
}

/// Overlapping avatars + "+N" bubble + label ("128 connected here").
class VisitorStack extends StatelessWidget {
  const VisitorStack({
    super.key,
    required this.count,
    this.label = 'connected here',
    this.size = 24,
    this.dark = false,
  });

  final int count;
  final String label;
  final double size;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    const shown = 3;
    final overlap = size * 0.62;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: overlap * shown + size,
          height: size,
          child: Stack(
            children: [
              for (var i = 0; i < shown; i++)
                Positioned(
                  left: i * overlap,
                  child: Avatar(people[i], size: size, border: true),
                ),
              Positioned(
                left: shown * overlap,
                child: Container(
                  width: size,
                  height: size,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: dark ? Colors.white : WurzelColors.forest,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: Text(
                    '+${(count - shown).clamp(0, 999)}',
                    style: TextStyle(
                      fontSize: size * 0.3,
                      fontWeight: FontWeight.w800,
                      color: dark ? WurzelColors.forest : Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            '$count $label',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: dark ? Colors.white70 : WurzelColors.muted,
            ),
          ),
        ),
      ],
    );
  }
}

/// Small pill with icon + text.
class InfoChip extends StatelessWidget {
  const InfoChip({
    super.key,
    required this.label,
    this.icon,
    this.background = Colors.white,
    this.foreground = WurzelColors.ink,
  });

  final String label;
  final IconData? icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tree marker for maps, optionally with a dark label above it.
class TreePin extends StatelessWidget {
  const TreePin({super.key, this.label, this.size = 28, this.muted = false});

  final String? label;
  final double size;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: WurzelColors.forestDark,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              label!,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 3),
        ],
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: muted ? Colors.white : WurzelColors.forest,
            shape: BoxShape.circle,
            border: Border.all(
              color: muted ? WurzelColors.line : Colors.white,
              width: 2,
            ),
            boxShadow: const [
              BoxShadow(color: Color(0x26000000), blurRadius: 5),
            ],
          ),
          child: Icon(
            Icons.park,
            size: size * 0.55,
            color: muted ? WurzelColors.forest : Colors.white,
          ),
        ),
      ],
    );
  }
}

/// Gradient "photo" placeholder until real images exist.
class PhotoPlaceholder extends StatelessWidget {
  const PhotoPlaceholder({
    super.key,
    required this.colors,
    this.icon = Icons.park,
    this.radius = 12,
    this.width,
    this.height,
  });

  final List<Color> colors;
  final IconData icon;
  final double radius;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: colors,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, c) {
            final s = (c.biggest.shortestSide * 0.45).clamp(14.0, 120.0);
            return Center(
              child: Icon(icon, size: s, color: Colors.white.withValues(alpha: 0.35)),
            );
          },
        ),
      ),
    );
  }
}

/// "Title ........ Action »" row.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: WurzelColors.ink,
            ),
          ),
        ),
        if (action != null)
          InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Text(
                action!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: WurzelColors.forest,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A post on a tree's wall.
class MessageCard extends StatelessWidget {
  const MessageCard({
    super.key,
    required this.post,
    required this.onLike,
    this.onJoin,
    this.onReply,
  });

  final Post post;
  final VoidCallback onLike;
  final VoidCallback? onJoin;
  final VoidCallback? onReply;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: WurzelColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (post.photo != null)
            PhotoPlaceholder(
              colors: post.photo!,
              icon: Icons.local_cafe_outlined,
              radius: 0,
              height: 120,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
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
                            post.author.name,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: WurzelColors.ink,
                            ),
                          ),
                          Text(
                            post.meta,
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: WurzelColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!post.isMeetup) _LikeIcon(post: post, onTap: onLike),
                  ],
                ),
                const SizedBox(height: 8),
                Text(post.text, style: const TextStyle(fontSize: 13, height: 1.4)),
                const SizedBox(height: 8),
                if (post.isMeetup)
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 34,
                          child: FilledButton.icon(
                            onPressed: onJoin,
                            icon: Icon(
                              post.joined ? Icons.check : Icons.event_outlined,
                              size: 16,
                            ),
                            label: Text(post.joined ? 'Joined' : 'Join meetup'),
                            style: FilledButton.styleFrom(
                              backgroundColor: post.joined
                                  ? WurzelColors.forest
                                  : WurzelColors.mint,
                              foregroundColor: post.joined
                                  ? Colors.white
                                  : WurzelColors.forest,
                              textStyle: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: WurzelColors.line),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: _LikeIcon(post: post, onTap: onLike),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Icon(
                        post.liked ? Icons.favorite : Icons.favorite_border,
                        size: 14,
                        color: post.liked ? const Color(0xFFC0504D) : WurzelColors.muted,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '${post.likes}',
                        style: const TextStyle(fontSize: 11, color: WurzelColors.muted),
                      ),
                      const SizedBox(width: 14),
                      InkWell(
                        onTap: onReply,
                        child: Row(
                          children: [
                            const Icon(Icons.chat_bubble_outline,
                                size: 13, color: WurzelColors.muted),
                            const SizedBox(width: 3),
                            Text(
                              post.replies > 0 ? 'Reply · ${post.replies}' : 'Reply',
                              style: const TextStyle(
                                fontSize: 11,
                                color: WurzelColors.muted,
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
        ],
      ),
    );
  }
}

class _LikeIcon extends StatelessWidget {
  const _LikeIcon({required this.post, required this.onTap});
  final Post post;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      tooltip: post.liked ? 'Unlike' : 'Like',
      icon: Icon(
        post.liked ? Icons.favorite : Icons.favorite_border,
        color: post.liked ? const Color(0xFFC0504D) : WurzelColors.muted,
      ),
    );
  }
}

/// White circular icon button used on photo headers and maps.
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.color = WurzelColors.ink,
    this.background = Colors.white,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: background,
      shape: const CircleBorder(),
      elevation: 1,
      shadowColor: const Color(0x33000000),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
