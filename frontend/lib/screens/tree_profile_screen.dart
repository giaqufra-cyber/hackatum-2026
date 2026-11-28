import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/more_menu.dart';
import '../widgets/munich_map.dart';
import '../widgets/tree_illustration.dart';
import '../widgets/tree_model_view.dart';
import '../widgets/tree_scene.dart';
import 'give_flow_screen.dart';
import 'take_flow_screen.dart';

/// Screen 2 — Tree profile: illustration with ornaments, facts, thirst,
/// community, hanging gifts, partner shop, latest notes and "Unterm Baum".
class TreeProfileScreen extends StatelessWidget {
  const TreeProfileScreen({
    super.key,
    required this.treeId,
    this.onBack,
    this.onOpenWall,
  });

  final String treeId;
  final VoidCallback? onBack;
  final VoidCallback? onOpenWall;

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
    final ornaments = store.ornaments(t);
    final lit = store.isLit(t);
    final adopted = store.adoptedTreeId == t.id;
    final hanging = store.hangingFor(t.id);
    final notes = store.notesFor(t.id);
    final dist = store.distanceToM(t);
    final illustration = TreeIllustration(
      key: ValueKey('tree-${t.id}-$ornaments'),
      ornamentColors: store.ornamentColors(t),
      threshold: RatschStore.lightUpThreshold,
    );

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: lit
                    ? const [Color(0xFF1E3A2A), Color(0xFF3B5E3A)]
                    : const [Color(0xFFDCE9F2), Color(0xFFEFF3E2)],
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Column(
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
                        InfoChip(
                          icon: lit ? Icons.auto_awesome : Icons.park,
                          label: lit
                              ? 'Lit up'
                              : '$ornaments / ${RatschStore.lightUpThreshold} ornaments',
                          background: lit ? RatschColors.gold : Colors.white,
                          foreground: RatschColors.forestDark,
                        ),
                        const SizedBox(width: 8),
                        const MoreMenuButton(),
                      ],
                    ),
                  ),
                  if (t.hasModel && t.backendId != null) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                      child: SizedBox(
                        height: 320,
                        child: TreeScene(
                          lat: t.lat,
                          lon: t.lon,
                          child: TreeModelView(
                            key: ValueKey('model-${t.backendId}'),
                            backendId: t.backendId!,
                            fallback: illustration,
                          ),
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Text(
                        '3D laser scan · drag to look around',
                        style: TextStyle(
                          fontSize: 11,
                          color: RatschColors.muted,
                        ),
                      ),
                    ),
                  ] else
                    SizedBox(height: 230, child: illustration),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.title,
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              height: 1.1,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${t.latin} · ${t.place ?? t.district} · ${t.id}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: RatschColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _AdoptButton(
                      adopted: adopted,
                      onTap: adopted
                          ? null
                          : () => _confirmAdopt(context, store, t),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    InfoChip(
                      icon: Icons.directions_walk,
                      label:
                          '${formatDistance(dist)} · ${walkMinutes(dist)} min walk',
                      background: RatschColors.mint,
                      foreground: RatschColors.forest,
                    ),
                    InfoChip(
                      icon: Icons.people_outline,
                      label: '${t.communitySize} neighbours adopted ${t.name}',
                      background: RatschColors.mint,
                      foreground: RatschColors.forest,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _StatTile(
                      icon: Icons.park_outlined,
                      value: t.species,
                      label: 'Species',
                    ),
                    const SizedBox(width: 8),
                    _StatTile(
                      icon: Icons.history,
                      value: '~${t.ageYears}',
                      label: 'Years',
                    ),
                    const SizedBox(width: 8),
                    _StatTile(
                      icon: Icons.height,
                      value: '${t.heightM} m',
                      label: 'Height',
                    ),
                    const SizedBox(width: 8),
                    _StatTile(
                      icon: t.thirsty
                          ? Icons.water_drop
                          : Icons.water_drop_outlined,
                      value: t.thirsty ? 'Thirsty' : 'Fine',
                      label: 'Water',
                      highlight: t.thirsty,
                    ),
                  ],
                ),
                if (t.thirsty) ...[
                  const SizedBox(height: 8),
                  const Panel(
                    color: Color(0xFFE8F1F9),
                    borderColor: Color(0xFFC7DDF0),
                    padding: EdgeInsets.all(10),
                    child: Row(
                      children: [
                        Icon(
                          Icons.water_drop,
                          size: 16,
                          color: Color(0xFF2F74C0),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'No rain for 8 days. Watering is a Time gift — bring a can!',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                _ThresholdBar(ornaments: ornaments, name: t.name),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _give(context),
                        icon: const Icon(Icons.volunteer_activism, size: 18),
                        label: const Text('Give'),
                        style: pillButton(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: hanging.isEmpty
                            ? null
                            : () => _take(context),
                        icon: const Icon(Icons.redeem, size: 18),
                        label: Text(
                          hanging.isEmpty
                              ? 'Nothing hanging'
                              : 'Take a gift (${hanging.length})',
                        ),
                        style: pillButton(background: GiftTier.thing.color),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                _Community(
                  tree: t,
                  members: store.membersFor(t),
                  wallPosts: store.wallFor(t.id).length,
                  onOpenWall: onOpenWall,
                ),
                const SizedBox(height: 22),
                SectionHeader('Hanging gifts', icon: Icons.redeem),
                const SizedBox(height: 8),
                if (!t.hasPartner)
                  const Text(
                    'Thing gifts need a partner shop nearby. Words and Time gifts '
                    'always work.',
                    style: TextStyle(fontSize: 12, color: RatschColors.muted),
                  )
                else if (hanging.isEmpty)
                  const Text(
                    'Nothing hanging right now. Hang a Brezn for a stranger?',
                    style: TextStyle(fontSize: 12, color: RatschColors.muted),
                  )
                else
                  for (final g in hanging) ...[
                    _HangingTile(
                      gift: g,
                      shop: store.shop(g.shopId!),
                      now: store.now,
                    ),
                    const SizedBox(height: 8),
                  ],
                const SizedBox(height: 14),
                SectionHeader('Partner shop', icon: Icons.storefront),
                const SizedBox(height: 8),
                if (t.hasPartner)
                  for (final s in store.shopsFor(t).take(2)) ...[
                    _ShopTile(shop: s, distanceM: store.shopDistanceM(t, s)),
                    const SizedBox(height: 8),
                  ]
                else
                  _NoPartnerCard(
                    treeName: t.name,
                    onTap: () => showToast(
                      context,
                      'Thanks! We will reach out to shops near ${t.name}.',
                    ),
                  ),
                const SizedBox(height: 14),
                _UntermBaum(
                  tree: t,
                  lit: lit,
                  missing: RatschStore.lightUpThreshold - ornaments,
                ),
                const SizedBox(height: 22),
                SectionHeader('Latest notes', icon: Icons.chat_bubble_outline),
                const SizedBox(height: 8),
                if (notes.isEmpty)
                  Text(
                    'No notes yet — be the first to leave ${t.name} a few words.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: RatschColors.muted,
                    ),
                  ),
                for (final g in notes.take(8)) ...[
                  NoteCard(
                    gift: g.isHanging ? _hiddenNote(g) : g,
                    onReview: (confirm) {
                      store.review(g, confirm: confirm);
                      showToast(
                        context,
                        confirm
                            ? 'Confirmed — thanks, neighbour!'
                            : 'Flagged for review',
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                ],
                if (t.story != null) ...[
                  const SizedBox(height: 14),
                  SectionHeader(
                    'About ${t.name}',
                    icon: Icons.menu_book_outlined,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t.story!,
                    style: const TextStyle(fontSize: 13.5, height: 1.45),
                  ),
                ],
                const SizedBox(height: 12),
                const Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 13,
                      color: RatschColors.muted,
                    ),
                    SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        'Tree data: OpenStreetMap / city tree register (species, age and height partly estimated)',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: RatschColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Hanging gifts keep their note secret until someone takes them.
  Gift _hiddenNote(Gift g) => Gift(
    id: g.id,
    treeId: g.treeId,
    tier: g.tier,
    author: g.author,
    note: 'The note is revealed to whoever takes this gift.',
    createdAt: g.createdAt,
    item: g.item,
    shopId: g.shopId,
  );

  void _confirmAdopt(BuildContext context, RatschStore store, RatschTree t) {
    final current = store.adoptedTree;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Adopt ${t.name}?'),
        content: Text(
          current == null
              ? 'One person, one tree. ${t.name} becomes your tree and you join '
                    'a community of ${t.communitySize} neighbours.'
              : 'One person, one tree. You will leave ${current.name} and join '
                    "${t.name}'s community.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () {
              store.adopt(t.id);
              Navigator.pop(ctx);
              showToast(context, '${t.name} is now your tree');
            },
            child: const Text('Adopt'),
          ),
        ],
      ),
    );
  }
}

/// Who is already part of the tree (everyone who adopted it).
class _Community extends StatelessWidget {
  const _Community({
    required this.tree,
    required this.members,
    required this.wallPosts,
    this.onOpenWall,
  });
  final RatschTree tree;
  final List<String> members;
  final int wallPosts;
  final VoidCallback? onOpenWall;

  static const _shown = 8;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Community · ${members.length}',
          icon: Icons.people_outline,
          action: members.length > _shown ? 'See all' : null,
          onAction: () => _showAll(context),
        ),
        const SizedBox(height: 8),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (members.isEmpty)
                Text(
                  'Nobody has adopted ${tree.name} yet. Be the first!',
                  style: const TextStyle(fontSize: 12, color: RatschColors.muted),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final m in members.take(_shown)) _Member(name: m),
                    if (members.length > _shown)
                      InkWell(
                        onTap: () => _showAll(context),
                        borderRadius: BorderRadius.circular(20),
                        child: _Member(
                          name: '+${members.length - _shown}',
                          more: true,
                        ),
                      ),
                  ],
                ),
              if (onOpenWall != null) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: onOpenWall,
                  icon: const Icon(Icons.chat_bubble_outline, size: 16),
                  label: Text(
                    'Message wall · $wallPosts '
                    '${wallPosts == 1 ? 'story' : 'stories'}',
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: RatschColors.forest,
                    side: const BorderSide(color: RatschColors.line),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  void _showAll(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: RatschColors.cream,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Text(
              "${tree.name}'s community",
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            Text(
              '${members.length} neighbours adopted ${tree.name}',
              style: const TextStyle(fontSize: 12, color: RatschColors.muted),
            ),
            const SizedBox(height: 8),
            for (final m in members)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Avatar(m, size: 34),
                title: Text(
                  m == 'You' ? 'You' : m,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: m == 'You' ? const Text('Your tree') : null,
              ),
          ],
        ),
      ),
    );
  }
}

class _Member extends StatelessWidget {
  const _Member({required this.name, this.more = false});
  final String name;
  final bool more;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      child: Column(
        children: [
          more
              ? Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: RatschColors.mint,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    name,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: RatschColors.forest,
                    ),
                  ),
                )
              : Avatar(name, size: 36),
          const SizedBox(height: 4),
          Text(
            more ? 'more' : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: RatschColors.muted),
          ),
        ],
      ),
    );
  }
}

class _AdoptButton extends StatelessWidget {
  const _AdoptButton({required this.adopted, this.onTap});
  final bool adopted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap ?? () {},
      icon: Icon(
        adopted ? Icons.favorite : Icons.favorite_border,
        size: 16,
        color: adopted ? const Color(0xFFC0504D) : RatschColors.forest,
      ),
      label: Text(adopted ? 'Your tree' : 'Adopt'),
      style: OutlinedButton.styleFrom(
        foregroundColor: RatschColors.forest,
        side: const BorderSide(color: RatschColors.line),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _ThresholdBar extends StatelessWidget {
  const _ThresholdBar({required this.ornaments, required this.name});
  final int ornaments;
  final String name;

  @override
  Widget build(BuildContext context) {
    const threshold = RatschStore.lightUpThreshold;
    final missing = threshold - ornaments;
    return Panel(
      color: missing <= 0 ? const Color(0xFFFFF4D6) : Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            missing <= 0
                ? '$name is lit up! Unterm Baum sessions are unlocked.'
                : missing == 1
                ? '1 more gift and $name lights up'
                : '$missing more gifts until $name lights up',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (ornaments / threshold).clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: RatschColors.line,
              color: missing <= 0 ? RatschColors.gold : RatschColors.leaf,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Every gift — words, time or a thing — hangs one ornament on the tree.',
            style: TextStyle(fontSize: 11, color: RatschColors.muted),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.value,
    required this.label,
    this.highlight = false,
  });
  final IconData icon;
  final String value;
  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final fg = highlight ? const Color(0xFF2F74C0) : RatschColors.forest;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: highlight ? const Color(0xFFDDEBF6) : RatschColors.mint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 10, color: RatschColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _HangingTile extends StatelessWidget {
  const _HangingTile({
    required this.gift,
    required this.shop,
    required this.now,
  });
  final Gift gift;
  final PartnerShop shop;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          TierBadge(gift, size: 38),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${gift.item!.label} at ${shop.name}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'From ${gift.author} · ${timeAgo(gift.createdAt, now)} · with a note',
                  style: const TextStyle(
                    fontSize: 11,
                    color: RatschColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.mail_outline, size: 18, color: RatschColors.muted),
        ],
      ),
    );
  }
}

class _ShopTile extends StatelessWidget {
  const _ShopTile({required this.shop, required this.distanceM});
  final PartnerShop shop;
  final double distanceM;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: RatschColors.mint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(shop.kind.icon, size: 20, color: RatschColors.forest),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  shop.name,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '${shop.kind.label} · ${formatDistance(distanceM)} · ${shop.address}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: RatschColors.muted,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  shop.items
                      .map((i) => '${i.label} ${i.priceLabel}')
                      .join('  ·  '),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NoPartnerCard extends StatelessWidget {
  const _NoPartnerCard({required this.treeName, required this.onTap});
  final String treeName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Panel(
      color: const Color(0xFFFBEBD3),
      borderColor: const Color(0xFFF0D3A6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.search, size: 16, color: RatschColors.warn),
              SizedBox(width: 6),
              Text(
                'Looking for a partner shop',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: RatschColors.warn,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'No bakery, café or kiosk within 300 m of $treeName has joined yet.',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              foregroundColor: RatschColors.warn,
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('I know a shop nearby →'),
          ),
        ],
      ),
    );
  }
}

class _UntermBaum extends StatelessWidget {
  const _UntermBaum({
    required this.tree,
    required this.lit,
    required this.missing,
  });
  final RatschTree tree;
  final bool lit;
  final int missing;

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final sessions = store.gatheringsFor(tree.id);
    return Panel(
      color: lit ? const Color(0xFFFFF8E6) : Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                lit ? Icons.celebration : Icons.lock_outline,
                size: 18,
                color: lit ? RatschColors.amber : RatschColors.muted,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Unterm Baum',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              if (lit)
                TextButton.icon(
                  onPressed: () => _newSession(context, store),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Post a session'),
                  style: TextButton.styleFrom(
                    foregroundColor: RatschColors.forest,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (!lit)
            Text(
              'Small community sessions at the tree — tea, guitar, yoga. Unlocks '
              'when ${tree.name} lights up ($missing more '
              '${missing == 1 ? 'gift' : 'gifts'}).',
              style: const TextStyle(fontSize: 12, color: RatschColors.muted),
            )
          else if (sessions.isEmpty)
            const Text(
              'No sessions yet. Invite your neighbours for tea!',
              style: TextStyle(fontSize: 12, color: RatschColors.muted),
            )
          else
            for (final g in sessions)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: RatschColors.mint,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        g.kind.icon,
                        size: 19,
                        color: RatschColors.forest,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            g.title,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '${g.when} · by ${g.host} · ${g.going} going',
                            style: const TextStyle(
                              fontSize: 11,
                              color: RatschColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton(
                      onPressed: () => store.toggleJoin(g),
                      style: FilledButton.styleFrom(
                        backgroundColor: g.joined
                            ? RatschColors.forest
                            : RatschColors.mint,
                        foregroundColor: g.joined
                            ? Colors.white
                            : RatschColors.forest,
                        visualDensity: VisualDensity.compact,
                        shape: const StadiumBorder(),
                      ),
                      child: Text(g.joined ? 'Going' : 'Join'),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  void _newSession(BuildContext context, RatschStore store) {
    var kind = GatheringKind.tea;
    final when = TextEditingController(text: 'Saturday · 15:00');
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Session under ${tree.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  for (final k in GatheringKind.values)
                    ChoiceChip(
                      label: Text(k.label),
                      avatar: Icon(k.icon, size: 16),
                      selected: kind == k,
                      onSelected: (_) => setLocal(() => kind = k),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: when,
                decoration: const InputDecoration(labelText: 'When'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                store.addGathering(
                  tree.id,
                  Gathering(
                    kind: kind,
                    title: '${kind.label} under ${tree.name}',
                    when: when.text.trim().isEmpty ? 'Soon' : when.text.trim(),
                    host: store.me,
                  ),
                );
                Navigator.pop(ctx);
              },
              child: const Text('Post'),
            ),
          ],
        ),
      ),
    );
  }
}
