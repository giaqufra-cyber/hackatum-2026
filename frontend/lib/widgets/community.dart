import 'package:flutter/material.dart';

import '../data/auth.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import 'common.dart';

/// The tree's community: overlapping avatars and a short summary. Tap to see
/// everyone (`GET /trees/<id>/adopters` for backend trees).
class CommunityRow extends StatelessWidget {
  const CommunityRow({super.key, required this.tree});

  final RatschTree tree;

  static const _shown = 5;
  static const _avatar = 28.0;

  @override
  Widget build(BuildContext context) {
    final members = _membersOf(context, tree);
    final count = members?.length ?? tree.communitySize;
    final faces = members?.take(_shown).toList() ?? const <TreeMember>[];

    return InkWell(
      onTap: () => showCommunitySheet(context, tree),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            if (faces.isEmpty)
              Container(
                width: _avatar,
                height: _avatar,
                decoration: const BoxDecoration(
                  color: RatschColors.mint,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.people_outline,
                  size: 16,
                  color: RatschColors.forest,
                ),
              )
            else
              SizedBox(
                width: _avatar + (faces.length - 1) * (_avatar * 0.6),
                height: _avatar,
                child: Stack(
                  children: [
                    for (var i = 0; i < faces.length; i++)
                      Positioned(
                        left: i * _avatar * 0.6,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: RatschColors.cream,
                              width: 2,
                            ),
                          ),
                          child: Avatar(
                            faces[i].name,
                            size: _avatar - 4,
                            profilePicturePath: faces[i].profilePicturePath,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _summary(members, count),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, color: RatschColors.ink),
              ),
            ),
            const Icon(
              Icons.chevron_right,
              size: 18,
              color: RatschColors.muted,
            ),
          ],
        ),
      ),
    );
  }

  static String _summary(List<TreeMember>? members, int count) {
    if (members == null) {
      return count == 0
          ? 'No community yet'
          : '$count ${count == 1 ? 'member' : 'members'}';
    }
    if (members.isEmpty) return 'No community yet – be the first!';
    final names = members.map((m) => m.name).toList();
    return switch (names.length) {
      1 => '${names[0]} cares for this tree',
      2 => '${names[0]} and ${names[1]} care for this tree',
      _ => '${names[0]}, ${names[1]} and ${names.length - 2} more',
    };
  }
}

/// The current community of [tree], with the logged-in user shown as "You".
List<TreeMember>? _membersOf(BuildContext context, RatschTree tree) =>
    RatschScope.of(context).communityOf(
      tree,
      myUsername: context
          .dependOnInheritedWidgetOfExactType<AuthScope>()
          ?.notifier
          ?.user
          ?.username,
    );

/// Bottom sheet listing everyone who adopted [tree].
Future<void> showCommunitySheet(BuildContext context, RatschTree tree) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: RatschColors.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CommunitySheet(tree: tree),
    );

class _CommunitySheet extends StatelessWidget {
  const _CommunitySheet({required this.tree});

  final RatschTree tree;

  @override
  Widget build(BuildContext context) {
    final members = _membersOf(context, tree);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      maxChildSize: 0.9,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: RatschColors.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            "${tree.name}'s community",
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            members == null
                ? 'Loading…'
                : '${members.length} '
                      '${members.length == 1 ? 'person has' : 'people have'} '
                      'adopted ${tree.name}',
            style: const TextStyle(fontSize: 12.5, color: RatschColors.muted),
          ),
          const SizedBox(height: 12),
          if (members == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (members.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Nobody has adopted ${tree.name} yet.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: RatschColors.muted),
              ),
            )
          else
            for (final m in members)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Avatar(
                  m.name,
                  size: 36,
                  profilePicturePath: m.profilePicturePath,
                ),
                title: Text(
                  m.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: m.since == null
                    ? null
                    : Text(
                        'Since ${_date(m.since!)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: RatschColors.muted,
                        ),
                      ),
              ),
        ],
      ),
    );
  }

  static String _date(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final l = d.toLocal();
    return '${l.day} ${months[l.month - 1]} ${l.year}';
  }
}
