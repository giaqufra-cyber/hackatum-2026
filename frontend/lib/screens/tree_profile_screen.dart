import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// "Tree Profile": hero photo, stats, story, people rooted here and the
/// latest wall post.
class TreeProfileScreen extends StatefulWidget {
  const TreeProfileScreen({
    super.key,
    required this.tree,
    required this.rooted,
    required this.wall,
    this.onBack,
    this.onOpenWall,
    this.onConnect,
  });

  final TreeInfo tree;
  final bool rooted;
  final WallStore wall;
  final VoidCallback? onBack;
  final VoidCallback? onOpenWall;
  final VoidCallback? onConnect;

  @override
  State<TreeProfileScreen> createState() => _TreeProfileScreenState();
}

class _TreeProfileScreenState extends State<TreeProfileScreen> {
  bool _favorite = false;

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tree;
    return CustomScrollView(
      slivers: [
        SliverAppBar(
          expandedHeight: 250,
          pinned: true,
          backgroundColor: WurzelColors.forest,
          foregroundColor: Colors.white,
          automaticallyImplyLeading: false,
          titleSpacing: 12,
          title: Row(
            children: [
              CircleIconButton(
                icon: Icons.arrow_back,
                tooltip: 'Back',
                onTap: widget.onBack,
              ),
              const Spacer(),
              CircleIconButton(
                icon: Icons.ios_share,
                tooltip: 'Share',
                onTap: () => _toast('Link to ${t.title} copied'),
              ),
              const SizedBox(width: 8),
              CircleIconButton(
                icon: _favorite ? Icons.favorite : Icons.favorite_border,
                tooltip: 'Favourite',
                color: _favorite ? const Color(0xFFC0504D) : WurzelColors.ink,
                onTap: () => setState(() => _favorite = !_favorite),
              ),
            ],
          ),
          flexibleSpace: FlexibleSpaceBar(
            background: Stack(
              fit: StackFit.expand,
              children: [
                PhotoPlaceholder(colors: t.photo, radius: 0),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xB3102A14)],
                      stops: [0.45, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          const InfoChip(
                            icon: Icons.favorite,
                            label: 'Alive & thriving',
                            foreground: WurzelColors.forest,
                          ),
                          InfoChip(
                            label: 'ID ${t.id}',
                            background: Colors.white.withValues(alpha: 0.2),
                            foreground: Colors.white,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        t.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${t.latin} • ${t.location}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            child: ListenableBuilder(
              listenable: widget.wall,
              builder: (context, _) => _content(t),
            ),
          ),
        ),
      ],
    );
  }

  Widget _content(TreeInfo t) {
    final posts = widget.wall.postsFor(t.id);
    final latest = posts.isEmpty ? null : posts.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            InfoChip(
              icon: Icons.directions_walk,
              label: '${t.distanceM}m away • ${t.walkMinutes} min walk',
              background: WurzelColors.mint,
              foreground: WurzelColors.forest,
            ),
            InfoChip(
              icon: Icons.people_outline,
              label: '${t.rootedCount} rooted',
              background: WurzelColors.mint,
              foreground: WurzelColors.forest,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _StatTile(icon: Icons.height, value: '${t.heightM} m', label: 'Height'),
            const SizedBox(width: 8),
            _StatTile(icon: Icons.history, value: '~${t.ageYears}', label: 'Age (yrs)'),
            const SizedBox(width: 8),
            _StatTile(icon: Icons.eco_outlined, value: t.health, label: 'Health'),
            const SizedBox(width: 8),
            _StatTile(icon: Icons.co2, value: '${t.co2Kg}kg', label: 'CO₂ / yr'),
          ],
        ),
        const SizedBox(height: 14),
        Text(t.story, style: const TextStyle(fontSize: 13.5, height: 1.45)),
        const SizedBox(height: 8),
        Row(
          children: [
            const Icon(Icons.info_outline, size: 13, color: WurzelColors.muted),
            const SizedBox(width: 4),
            const Expanded(
              child: Text(
                'Source: Munich open tree cadastre • Last synced 3d ago',
                style: TextStyle(fontSize: 10.5, color: WurzelColors.muted),
              ),
            ),
            GestureDetector(
              onTap: () => _toast('Thanks — we will check this tree'),
              child: const Text(
                'Report',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: WurzelColors.ink,
                ),
              ),
            ),
          ],
        ),
        const Divider(height: 28, color: WurzelColors.line),
        SectionHeader('Rooted here', action: 'View all', onAction: () {}),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: VisitorStack(
            count: t.rootedCount,
            label: 'people connected here',
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _PersonCard(
                  person: people[i],
                  onSayHi: () => _toast('You waved at ${people[i].name} 👋'),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 18),
        SectionHeader(
          'Latest from the wall',
          action: 'Open wall »',
          onAction: widget.onOpenWall,
        ),
        const SizedBox(height: 8),
        if (latest != null)
          MessageCard(
            post: latest,
            onLike: () => widget.wall.toggleLike(latest),
            onJoin: () => widget.wall.toggleJoin(latest),
            onReply: widget.onOpenWall,
          )
        else
          const Text(
            'No stories yet — be the first to leave one.',
            style: TextStyle(fontSize: 12, color: WurzelColors.muted),
          ),
        const SizedBox(height: 14),
        SizedBox(
          height: 46,
          child: FilledButton.icon(
            onPressed: widget.rooted ? widget.onOpenWall : widget.onConnect,
            icon: Icon(
              widget.rooted ? Icons.edit_outlined : Icons.lock_outline,
              size: 18,
            ),
            label: Text(
              widget.rooted
                  ? 'Leave a message for ${t.name}'
                  : 'Walk to ${t.name} to unlock',
            ),
            style: FilledButton.styleFrom(
              backgroundColor: WurzelColors.forest,
              foregroundColor: Colors.white,
              textStyle: const TextStyle(fontWeight: FontWeight.w700),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(23),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          widget.rooted
              ? 'You are rooted here — messages unlocked'
              : 'Messages unlock within 25m of the tree',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, color: WurzelColors.muted),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.icon, required this.value, required this.label});
  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: WurzelColors.mint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Icon(icon, size: 18, color: WurzelColors.forest),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: WurzelColors.ink,
              ),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 10, color: WurzelColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({required this.person, required this.onSayHi});
  final Person person;
  final VoidCallback onSayHi;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFBF6E6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: WurzelColors.sandDark),
      ),
      child: Column(
        children: [
          Avatar(person, size: 40),
          const SizedBox(height: 6),
          Text(
            person.name,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: WurzelColors.ink,
            ),
          ),
          Text(
            person.role,
            style: const TextStyle(fontSize: 10.5, color: WurzelColors.muted),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 28,
            child: FilledButton(
              onPressed: onSayHi,
              style: FilledButton.styleFrom(
                backgroundColor: WurzelColors.forest,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
              child: const Text('Say hi'),
            ),
          ),
        ],
      ),
    );
  }
}
