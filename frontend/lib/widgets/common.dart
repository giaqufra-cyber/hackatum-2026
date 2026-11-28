import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/auth.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';

/// Round user photo with an initial or anonymous icon as a fallback.
class Avatar extends StatelessWidget {
  const Avatar(
    this.name, {
    super.key,
    this.size = 32,
    this.profilePicturePath,
    this.backgroundColor,
  });

  final String name;
  final double size;
  final String? profilePicturePath;
  final Color? backgroundColor;

  static const _palette = [
    Color(0xFF8A6D4B),
    Color(0xFFB0735A),
    Color(0xFF5E7C55),
    Color(0xFF6B7F99),
    Color(0xFF9A6E8F),
    Color(0xFFC08A3E),
  ];

  @override
  Widget build(BuildContext context) {
    final anonymous = name == 'Anonymous';
    final color = name == 'You'
        ? RatschColors.forest
        : anonymous
        ? const Color(0xFF9A9A8E)
        : _palette[name.codeUnits.fold(0, (a, b) => a + b) % _palette.length];
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: backgroundColor ?? color,
        shape: BoxShape.circle,
      ),
      child: anonymous
          ? Icon(Icons.person_outline, size: size * 0.55, color: Colors.white)
          : Text(
              name.isEmpty ? '?' : name[0].toUpperCase(),
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: size * 0.42,
              ),
            ),
    );
    final path = profilePicturePath;
    if (anonymous || path == null || path.isEmpty) return fallback;
    final baseUrl = context
        .dependOnInheritedWidgetOfExactType<AuthScope>()
        ?.notifier
        ?.api
        .baseUrl;
    final url = Uri.parse(baseUrl ?? apiBaseUrl).resolve(path);
    return ClipOval(
      child: Image.network(
        url.toString(),
        width: size,
        height: size,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        frameBuilder: (context, child, frame, synchronous) =>
            synchronous || frame != null ? child : fallback,
        errorBuilder: (context, error, stackTrace) => fallback,
      ),
    );
  }
}

/// Small pill with icon + text.
class InfoChip extends StatelessWidget {
  const InfoChip({
    super.key,
    required this.label,
    this.icon,
    this.background,
    this.foreground,
  });

  final String label;
  final IconData? icon;

  /// Defaults to [RatschColors.card] and [RatschColors.ink].
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final background = this.background ?? RatschColors.card;
    final foreground = this.foreground ?? RatschColors.ink;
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
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Gradient "photo" placeholder (mock in-app camera shots).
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
              child: Icon(
                icon,
                size: s,
                color: Colors.white.withValues(alpha: 0.4),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// "Title ........ Action" row.
class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.title, {
    super.key,
    this.action,
    this.onAction,
    this.icon,
  });

  final String title;
  final String? action;
  final VoidCallback? onAction;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: RatschColors.forest),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: RatschColors.ink,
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
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: RatschColors.forest,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Card ([RatschColors.card]) with a thin border.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Defaults to [RatschColors.card] and [RatschColors.line].
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? RatschColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor ?? RatschColors.line),
      ),
      child: child,
    );
  }
}

/// Round icon button ([RatschColors.card]) used on headers and maps.
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.color,
    this.background,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;

  /// Defaults to [RatschColors.ink] on [RatschColors.card].
  final Color? color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: background ?? RatschColors.card,
      shape: const CircleBorder(),
      elevation: 1,
      shadowColor: const Color(0x33000000),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 38,
          height: 38,
          child: Icon(icon, size: 19, color: color ?? RatschColors.ink),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Round icon in the gift tier's colour.
class TierBadge extends StatelessWidget {
  const TierBadge(this.gift, {super.key, this.size = 30});

  final Gift gift;
  final double size;

  @override
  Widget build(BuildContext context) {
    final icon =
        gift.item?.icon ??
        gift.care?.icon ??
        gift.report?.icon ??
        gift.tier.icon;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: gift.tier.color.withValues(alpha: 0.15),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: size * 0.55, color: gift.tier.color),
    );
  }
}

/// A note (or care action / report) left at a tree. Care actions show their
/// in-app photo and can be confirmed or flagged by neighbours.
class NoteCard extends StatelessWidget {
  const NoteCard({super.key, required this.gift, this.onReview});

  final Gift gift;
  final void Function(bool confirm)? onReview;

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (gift.hasPhoto)
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(13),
              ),
              child: Stack(
                children: [
                  PhotoPlaceholder(
                    colors: gift.care == CareAction.water
                        ? const [
                            Color(0xFF9FC8E8),
                            Color(0xFF4E7A3A),
                            Color(0xFF2B4A22),
                          ]
                        : const [
                            Color(0xFFD8C6A0),
                            Color(0xFF8A7650),
                            Color(0xFF4E7A3A),
                          ],
                    icon: gift.care?.icon ?? Icons.photo_camera,
                    radius: 0,
                    height: 96,
                  ),
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: InfoChip(
                      icon: Icons.photo_camera,
                      label: 'In-app photo · GPS verified',
                      background: RatschColors.card.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Avatar(
                      gift.author,
                      size: 30,
                      profilePicturePath: gift.authorProfilePicturePath,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            gift.author,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${gift.headline} · ${timeAgo(gift.createdAt, store.now)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: RatschColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TierBadge(gift, size: 28),
                  ],
                ),
                if (gift.note.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    gift.note,
                    style: const TextStyle(fontSize: 13.5, height: 1.4),
                  ),
                ],
                if (gift.isCare) ...[
                  const SizedBox(height: 8),
                  _ReviewRow(gift: gift, onReview: onReview),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({required this.gift, this.onReview});
  final Gift gift;
  final void Function(bool confirm)? onReview;

  @override
  Widget build(BuildContext context) {
    final bonus = gift.confirmations >= RatschStore.confirmationsForBonus;
    return Row(
      children: [
        Icon(
          bonus ? Icons.verified : Icons.verified_outlined,
          size: 15,
          color: bonus ? RatschColors.leaf : RatschColors.muted,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            bonus
                ? 'Confirmed by ${gift.confirmations} neighbours · +1 bonus ornament'
                : 'Confirmed by ${gift.confirmations} · bonus at '
                      '${RatschStore.confirmationsForBonus}',
            style: TextStyle(fontSize: 11, color: RatschColors.muted),
          ),
        ),
        if (gift.author != 'You' && !gift.reviewedByMe && onReview != null) ...[
          TextButton(
            onPressed: () => onReview!(true),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: RatschColors.forest,
            ),
            child: const Text('Confirm'),
          ),
          TextButton(
            onPressed: () => onReview!(false),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: RatschColors.muted,
            ),
            child: const Text('Flag'),
          ),
        ] else if (gift.reviewedByMe)
          Text(
            'Thanks!',
            style: TextStyle(fontSize: 11, color: RatschColors.forest),
          ),
      ],
    );
  }
}

void showToast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

ButtonStyle pillButton({Color? background, Color? foreground}) =>
    FilledButton.styleFrom(
      backgroundColor: background ?? RatschColors.forest,
      foregroundColor: foreground ?? Colors.white,
      minimumSize: const Size(0, 48),
      textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    );
