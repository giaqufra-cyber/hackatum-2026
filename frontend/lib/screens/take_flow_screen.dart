import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/geo.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/proximity.dart';
import '../widgets/tree_illustration.dart';
import 'give_flow_screen.dart';

/// Screen 4 — Take flow: GPS check → pick a hanging gift → read the donor's
/// note and get a 30-minute code for the partner shop.
class TakeFlowScreen extends StatefulWidget {
  const TakeFlowScreen({super.key, required this.treeId});
  final String treeId;

  @override
  State<TakeFlowScreen> createState() => _TakeFlowScreenState();
}

class _TakeFlowScreenState extends State<TakeFlowScreen> {
  bool _atTree = false;
  String? _giftId;
  Claim? _claim;

  bool _taking = false;

  /// Opens a note. Unless it is pinned, it is gone for you afterwards.
  Future<void> _readNote(RatschStore store, Gift g) async {
    final String text;
    try {
      text = await store.readNote(g);
    } on StateError catch (e) {
      if (mounted) showToast(context, e.message);
      return;
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('A note from ${g.author}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '“$text”',
              style: const TextStyle(
                fontSize: 16,
                height: 1.4,
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              g.noteOpen
                  ? 'This note is pinned: it stays on the tree.'
                  : 'Now that you read it, it is gone from the tree for you. '
                        'Your neighbours can still find it.',
              style: TextStyle(fontSize: 11.5, color: RatschColors.muted),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _togglePin(RatschStore store, Gift g) async {
    try {
      await store.pinNote(g, !g.pinned);
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    }
  }

  Future<void> _take(RatschStore store) async {
    if (_taking) return;
    setState(() => _taking = true);
    try {
      final claim = await store.take(_giftId!);
      if (mounted) setState(() => _claim = claim);
    } on StateError catch (e) {
      if (mounted) showToast(context, e.message);
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  Future<void> _resetLimit(RatschStore store) async {
    try {
      await store.resetWeeklyLimit();
      if (mounted) showToast(context, 'Weekly limit reset');
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final t = store.tree(widget.treeId);
    final claim = _claim;
    return Scaffold(
      appBar: AppBar(
        title: Text(claim == null ? 'Take a gift from ${t.name}' : 'Your gift'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: claim != null
            ? _Ticket(
                claim: claim,
                shop: store.shop(claim.gift.shopId!),
                treeName: t.name,
              )
            : _chooser(store, t),
      ),
    );
  }

  Widget _chooser(RatschStore store, RatschTree t) {
    final cooldown = store.claimCooldownLeft;
    final hanging = store.hangingFor(t.id);
    final notes = store.notesFor(t.id);
    final adopted = store.canTakeFrom(t.id);
    final canTake = adopted && _atTree;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Text(
          'Hanging gifts are for the people who adopted this tree. No '
          'questions asked, no proof of need. One per person per week.',
          style: TextStyle(fontSize: 13, color: RatschColors.muted),
        ),
        const SizedBox(height: 12),
        if (!adopted) ...[
          Panel(
            color: RatschColors.soft(const Color(0xFFFBEBD3)),
            borderColor: RatschColors.soft(const Color(0xFFF0D3A6)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Adopt ${t.name} first',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: RatschColors.warn,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Only people who adopted this tree can take its gifts and '
                  'read its notes. You can still hang a gift for them!',
                  style: TextStyle(fontSize: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (cooldown != null) ...[
          Panel(
            color: RatschColors.soft(const Color(0xFFFBEBD3)),
            borderColor: RatschColors.soft(const Color(0xFFF0D3A6)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Demo: long-press unlocks the next gift.
                GestureDetector(
                  onLongPress: () => _resetLimit(store),
                  child: Text(
                    'You already took a gift this week',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: RatschColors.warn,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Next one in ${cooldown.inDays > 0 ? '${cooldown.inDays} days' : '${cooldown.inHours} hours'}. '
                  'Leave some for your neighbours — or hang one yourself!',
                  style: const TextStyle(fontSize: 12.5),
                ),
                // The backend enforces the limit itself.
                if (!store.usesRemote)
                  TextButton(
                    onPressed: () => _resetLimit(store),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: RatschColors.warn,
                    ),
                    child: const Text('Demo: reset weekly limit'),
                  ),
              ],
            ),
          ),
        ] else ...[
          ProximityGate(
            treeName: t.name,
            treeLocation: LatLon(t.lat, t.lon),
            onChanged: (inside) => setState(() => _atTree = inside),
          ),
          const SizedBox(height: 16),
          SectionHeader('Hanging on ${t.name}', icon: Icons.redeem),
          const SizedBox(height: 8),
          if (hanging.isEmpty)
            Text(
              notes.isEmpty
                  ? 'Someone was faster — nothing is hanging right now.'
                  : 'No prepaid gifts right now — but there are notes below.',
              style: TextStyle(color: RatschColors.muted),
            ),
          for (final g in hanging) ...[
            _GiftOption(
              gift: g,
              shop: store.shop(g.shopId!),
              selected: _giftId == g.id,
              enabled: canTake,
              onTap: () => setState(() => _giftId = g.id),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed:
                canTake &&
                    !_taking &&
                    _giftId != null &&
                    hanging.any((g) => g.id == _giftId)
                ? () => _take(store)
                : null,
            icon: const Icon(Icons.redeem),
            label: Text(
              !adopted
                  ? 'Adopt this tree first'
                  : _atTree
                  ? 'Take it & read the note'
                  : 'Get within ${RatschStore.proximityM.round()} m first',
            ),
            style: pillButton(background: GiftTier.thing.color),
          ),
        ],
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 24),
          SectionHeader('Notes on ${t.name}', icon: GiftTier.words.icon),
          const SizedBox(height: 8),
          Text(
            'You read each note once, then it is gone for you. Your '
            'neighbours still find it until they read it too. Pinned notes '
            'stay.',
            style: TextStyle(fontSize: 12, color: RatschColors.muted),
          ),
          const SizedBox(height: 8),
          for (final g in notes) ...[
            _NoteCard(
              gift: g,
              now: store.now,
              onRead: adopted ? () => _readNote(store, g) : null,
              onTogglePin: g.mine ? () => _togglePin(store, g) : null,
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

/// A note hanging on the tree. Sealed until you read it (then it is gone
/// for you); open if it is pinned.
class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.gift,
    required this.now,
    required this.onRead,
    this.onTogglePin,
  });
  final Gift gift;
  final DateTime now;

  /// Opens the note. Null: you cannot read it (you did not adopt the tree).
  final VoidCallback? onRead;

  /// Your own note: pin or unpin it. Null hides the button.
  final VoidCallback? onTogglePin;

  @override
  Widget build(BuildContext context) {
    final open = gift.noteOpen;
    return Material(
      color: RatschColors.soft(const Color(0xFFFFF8E6)),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: open ? null : onRead,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: gift.pinned ? RatschColors.forest : RatschColors.sandDark,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Avatar(
                    gift.author,
                    size: 24,
                    profilePicturePath: gift.authorProfilePicturePath,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      gift.author,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (gift.pinned)
                    Padding(
                      padding: EdgeInsets.only(right: 4),
                      child: Icon(
                        Icons.push_pin,
                        size: 16,
                        color: RatschColors.forest,
                      ),
                    ),
                  Text(
                    timeAgo(gift.createdAt, now),
                    style: TextStyle(
                      fontSize: 11,
                      color: RatschColors.muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (open)
                Text(
                  '“${gift.note}”',
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    fontStyle: FontStyle.italic,
                  ),
                )
              else
                Row(
                  children: [
                    Icon(
                      Icons.mail_outline,
                      size: 18,
                      color: RatschColors.forest,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        onRead == null
                            ? 'Sealed. Adopt this tree to read it.'
                            : 'Tap to read. Then it is gone for you.',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: RatschColors.forest,
                        ),
                      ),
                    ),
                  ],
                ),
              if (onTogglePin != null) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: onTogglePin,
                    icon: Icon(
                      gift.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                      size: 16,
                    ),
                    label: Text(
                      gift.pinned
                          ? 'Pinned: stays on the tree · unpin'
                          : 'Pin to the tree',
                    ),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: RatschColors.forest,
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GiftOption extends StatelessWidget {
  const _GiftOption({
    required this.gift,
    required this.shop,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });
  final Gift gift;
  final PartnerShop shop;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Material(
        color: selected
            ? RatschColors.soft(const Color(0xFFF8E1DA))
            : RatschColors.card,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: enabled ? onTap : null,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? GiftTier.thing.color : RatschColors.line,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                TierBadge(gift, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        gift.item!.label,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'at ${shop.name} · ${shop.address}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: RatschColors.muted,
                        ),
                      ),
                      Text(
                        'Comes with a sealed note',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: RatschColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: selected ? GiftTier.thing.color : RatschColors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The donor's note plus the code to show at the shop, with a live countdown.
class _Ticket extends StatefulWidget {
  const _Ticket({
    required this.claim,
    required this.shop,
    required this.treeName,
  });
  final Claim claim;
  final PartnerShop shop;
  final String treeName;

  @override
  State<_Ticket> createState() => _TicketState();
}

class _TicketState extends State<_Ticket> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() {});
      // Backend codes: notice when the shop redeems it on its own phone.
      final c = widget.claim;
      if (timer.tick % 5 == 0 && c.isActive(DateTime.now())) {
        RatschScope.read(context)
            .refreshClaim(c)
            .catchError((Object _) {}); // offline: try again
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final c = widget.claim;
    final g = c.gift;
    final left = c.expiresAt.difference(store.now);
    final expired = c.isExpired(store.now);
    final mm = left.inMinutes.clamp(0, 99).toString().padLeft(2, '0');
    final ss = (left.inSeconds % 60).clamp(0, 59).toString().padLeft(2, '0');

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // Donor's note.
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: RatschColors.soft(const Color(0xFFFFF8E6)),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: RatschColors.sandDark),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Avatar(
                    g.author,
                    size: 28,
                    profilePicturePath: g.authorProfilePicturePath,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${g.author} left you a ${g.item!.label} at ${widget.treeName}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '“${g.note}”',
                style: const TextStyle(
                  fontSize: 18,
                  height: 1.4,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // Code.
        Panel(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              if (c.redeemed) ...[
                Icon(Icons.check_circle, size: 56, color: RatschColors.leaf),
                const SizedBox(height: 6),
                const Text(
                  'Redeemed — enjoy!',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Why not leave a few words for the next person?',
                  style: TextStyle(color: RatschColors.muted),
                ),
              ] else ...[
                Opacity(
                  opacity: expired ? 0.2 : 1,
                  child: PseudoQr(c.code, size: 150),
                ),
                const SizedBox(height: 12),
                SelectableText(
                  c.code,
                  style: TextStyle(
                    fontSize: 30,
                    letterSpacing: 2,
                    fontWeight: FontWeight.w900,
                    color: expired ? RatschColors.muted : RatschColors.ink,
                    decoration: expired ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 6),
                InfoChip(
                  icon: expired
                      ? Icons.timer_off_outlined
                      : Icons.timer_outlined,
                  label: expired ? 'Code expired' : 'Valid for $mm:$ss',
                  background: expired
                      ? RatschColors.soft(const Color(0xFFF3D9D3))
                      : RatschColors.mint,
                  foreground: expired
                      ? GiftTier.thing.color
                      : RatschColors.forest,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Row(
            children: [
              Icon(widget.shop.kind.icon, color: RatschColors.forest),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Show this code at ${widget.shop.name}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      widget.shop.address,
                      style: TextStyle(fontSize: 12, color: RatschColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          style: pillButton(),
          child: const Text('Done'),
        ),
        const SizedBox(height: 16),
        // Pay it forward: hang the same thing for the next person.
        Panel(
          color: const Color(0xFFF8E1DA),
          borderColor: GiftTier.thing.color.withValues(alpha: 0.4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.volunteer_activism, color: GiftTier.thing.color),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Pay it forward',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Hang a ${g.item!.label} (${g.item!.priceLabel}) at '
                '${widget.shop.name} on ${widget.treeName} for the next person.',
                style: const TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => GiveFlowScreen(
                        treeId: g.treeId,
                        payForwardShopId: g.shopId,
                        payForwardItem: g.item,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.volunteer_activism),
                  label: const Text('Pay it forward'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: GiftTier.thing.color,
                    side: BorderSide(color: GiftTier.thing.color),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
