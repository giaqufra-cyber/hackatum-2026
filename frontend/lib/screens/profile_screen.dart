import 'package:flutter/material.dart';

import '../data/auth.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// The signed-in user's profile: profile card plus account actions.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  static void open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const ProfileScreen()));

  /// Closes every pushed page, then signs out so AuthGate shows the login.
  static Future<void> _leave(BuildContext context) async {
    final auth = AuthScope.read(context);
    Navigator.of(context).popUntil((r) => r.isFirst);
    await auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        backgroundColor: RatschColors.cream,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const ProfileCard(),
          const SizedBox(height: 16),
          if (auth.isSignedIn)
            OutlinedButton.icon(
              onPressed: () => _leave(context),
              icon: const Icon(Icons.logout, size: 18),
              label: const Text('Sign out'),
              style: OutlinedButton.styleFrom(
                foregroundColor: RatschColors.warn,
                side: const BorderSide(color: RatschColors.line),
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
            )
          else
            FilledButton.icon(
              onPressed: () => _leave(context),
              icon: const Icon(Icons.login, size: 18),
              label: const Text('Sign in or create account'),
              style: pillButton(),
            ),
        ],
      ),
    );
  }
}

/// Card with who you are, your tree and what you have given.
class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final store = RatschScope.of(context);
    final user = auth.user;
    final name = user?.username ?? 'Guest';

    final myGifts = [
      for (final t in store.trees)
        ...store.giftsFor(t.id).where((g) => g.author == store.me),
    ];
    final myPosts = [
      for (final t in store.trees)
        ...store.wallFor(t.id).where((p) => p.author == store.me),
    ];
    final tree = store.adoptedTree;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: RatschColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header band with avatar and name.
          Container(
            color: RatschColors.forest,
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: user == null
                      ? const Avatar('Anonymous', size: 58)
                      : _UserAvatar(name, size: 58),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (user == null)
                            const _Badge('Not signed in')
                          else ...[
                            _Badge('Member #${user.id}'),
                            if (user.isAdmin)
                              const _Badge('Admin', highlight: true),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Adopted tree.
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: RatschColors.mint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.park_outlined,
                    color: RatschColors.forest,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'MY TREE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: RatschColors.muted,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tree == null
                            ? 'No tree adopted yet'
                            : '${tree.name} · ${tree.district}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: tree == null
                              ? RatschColors.muted
                              : RatschColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Divider(height: 1, color: RatschColors.line),
          ),
          // Stats.
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            child: Row(
              children: [
                _Stat(value: myGifts.length, label: 'Gifts given'),
                _Stat(
                  value: myGifts.where((g) => g.isCare).length,
                  label: 'Care actions',
                ),
                _Stat(value: myPosts.length, label: 'Wall posts'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Like [Avatar], but always forest green: the profile owner's colour.
class _UserAvatar extends StatelessWidget {
  const _UserAvatar(this.name, {required this.size});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: RatschColors.leaf,
        shape: BoxShape.circle,
      ),
      child: Text(
        name.isEmpty ? '?' : name[0].toUpperCase(),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.42,
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {this.highlight = false});

  final String text;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlight ? RatschColors.gold : const Color(0x33FFFFFF),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: highlight ? RatschColors.ink : Colors.white,
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            '$value',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: RatschColors.forest,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: RatschColors.muted),
          ),
        ],
      ),
    );
  }
}
