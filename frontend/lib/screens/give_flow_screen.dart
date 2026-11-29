import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/proximity.dart';
import '../widgets/tree_illustration.dart';

/// Screen 3 — Give flow: pick Words, Time or Thing → details → review &
/// confirm → an ornament drops onto the tree.
class GiveFlowScreen extends StatefulWidget {
  const GiveFlowScreen({
    super.key,
    required this.treeId,
    this.payForwardShopId,
    this.payForwardItem,
  });
  final String treeId;

  /// "Pay it forward": skip the tier choice and preselect this shop and item.
  final String? payForwardShopId;
  final ThingItem? payForwardItem;

  @override
  State<GiveFlowScreen> createState() => _GiveFlowScreenState();
}

enum _TimeMode { care, report }

class _GiveFlowScreenState extends State<GiveFlowScreen> {
  int _step = 0;
  GiftTier? _tier;
  final _note = TextEditingController();
  bool _anonymous = false;

  /// Notes: pinned ones stay after they were read.
  bool _pinned = false;

  // Time
  _TimeMode _timeMode = _TimeMode.care;
  CareAction _care = CareAction.water;
  ReportType? _report;

  /// The panel opens at the tree; walking away again stops hanging things.
  bool get _atTree {
    final store = RatschScope.read(context);
    return store.inReach(store.tree(widget.treeId));
  }

  bool _photo = false;

  // Thing
  String? _shopId;
  ThingItem? _item;

  // Result
  bool _sending = false;
  Gift? _gift;
  bool _litNow = false;

  @override
  void initState() {
    super.initState();
    _note.addListener(() => setState(() {}));
    if (widget.payForwardShopId != null && widget.payForwardItem != null) {
      _tier = GiftTier.thing;
      _step = 1;
      _shopId = widget.payForwardShopId;
      _item = widget.payForwardItem;
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// Anything is only hung standing at the tree ([_atTree]).
  bool get _detailsValid =>
      _atTree &&
      switch (_tier) {
        GiftTier.words => _note.text.trim().isNotEmpty,
        GiftTier.time => _timeMode == _TimeMode.care ? _photo : _report != null,
        GiftTier.thing =>
          _shopId != null && _item != null && _note.text.trim().isNotEmpty,
        null => false,
      };

  void _pickTier(GiftTier tier, RatschTree t, RatschStore store) {
    setState(() {
      _tier = tier;
      _step = 1;
      if (tier == GiftTier.thing) {
        _shopId ??= t.shopIds.first;
        _item ??= store.shop(_shopId!).items.first;
      }
    });
  }

  Future<void> _confirm(RatschStore store, RatschTree t) async {
    if (_sending) return;
    final wasLit = store.isLit(t);
    final isCare = _tier == GiftTier.time && _timeMode == _TimeMode.care;
    setState(() => _sending = true);
    final Gift gift;
    try {
      gift = await store.give(
        treeId: t.id,
        tier: _tier!,
        note: _note.text,
        anonymous: _anonymous,
        item: _tier == GiftTier.thing ? _item : null,
        shopId: _tier == GiftTier.thing ? _shopId : null,
        care: isCare ? _care : null,
        report: _tier == GiftTier.time && !isCare ? _report : null,
        hasPhoto: isCare && _photo,
        pinned: _tier == GiftTier.words && _pinned,
      );
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        showToast(context, e.message);
      }
      return;
    } on StateError catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        showToast(context, e.message);
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      _gift = gift;
      _litNow = !wasLit && store.isLit(t);
      _step = 3;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final t = store.tree(widget.treeId);
    return PopScope(
      canPop: _step == 0 || _step == 3,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _step--);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_step == 3 ? 'Danke!' : 'Give to ${t.name}'),
          leading: IconButton(
            icon: Icon(
              _step == 0 || _step == 3 ? Icons.close : Icons.arrow_back,
            ),
            onPressed: () => _step == 0 || _step == 3
                ? Navigator.of(context).pop()
                : setState(() => _step--),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (_step < 3) _Steps(step: _step),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: switch (_step) {
                    0 => _chooseTier(t, store),
                    1 => _details(t, store),
                    2 => _review(t, store),
                    _ => _done(t, store),
                  },
                ),
              ),
              if (_step == 1 || _step == 2)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _step == 1
                          ? (_detailsValid
                                ? () => setState(() => _step = 2)
                                : null)
                          : _sending
                          ? null
                          : () => _confirm(store, t),
                      style: pillButton(),
                      child: Text(
                        _step == 1
                            ? 'Review'
                            : _tier == GiftTier.thing
                            ? 'Pay ${_item!.priceLabel} & hang it'
                            : 'Confirm gift',
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // Step 0 -------------------------------------------------------------------

  List<Widget> _chooseTier(RatschTree t, RatschStore store) => [
    Text(
      'Everything you do is a gift to ${t.name}. Each one hangs an ornament.',
      style: TextStyle(fontSize: 14, color: RatschColors.muted),
    ),
    const SizedBox(height: 12),
    for (final tier in GiftTier.values) ...[
      _TierCard(
        tier: tier,
        disabledReason: tier == GiftTier.thing && !t.hasPartner
            ? '${t.name} is still looking for a partner shop'
            : null,
        onTap: () => _pickTier(tier, t, store),
      ),
      const SizedBox(height: 10),
    ],
  ];

  // Step 1 -------------------------------------------------------------------

  List<Widget> _details(RatschTree t, RatschStore store) => switch (_tier!) {
    GiftTier.words => [
      _heading(GiftTier.words, 'A few words for the next visitor'),
      _noteField('Dear neighbour …', required: true),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _pinned,
        onChanged: (v) => setState(() => _pinned = v),
        secondary: Icon(
          _pinned ? Icons.push_pin : Icons.push_pin_outlined,
          color: RatschColors.forest,
        ),
        title: const Text('Pin to the tree', style: TextStyle(fontSize: 14.5)),
        subtitle: Text(
          _pinned
              ? 'Stays on the tree for everyone to read.'
              : 'Everyone reads it once, then it is gone for them.',
          style: const TextStyle(fontSize: 14),
        ),
      ),
      _anonymousSwitch(),
    ],
    GiftTier.time => [
      _heading(GiftTier.time, 'Care for ${t.name} or report a problem'),
      SegmentedButton<_TimeMode>(
        segments: const [
          ButtonSegment(
            value: _TimeMode.care,
            icon: Icon(Icons.spa_outlined),
            label: Text('Care action'),
          ),
          ButtonSegment(
            value: _TimeMode.report,
            icon: Icon(Icons.flag_outlined),
            label: Text('Report'),
          ),
        ],
        selected: {_timeMode},
        onSelectionChanged: (s) => setState(() => _timeMode = s.first),
      ),
      const SizedBox(height: 12),
      if (_timeMode == _TimeMode.care) ...[
        Wrap(
          spacing: 8,
          children: [
            for (final c in CareAction.values)
              ChoiceChip(
                avatar: Icon(c.icon, size: 16),
                label: Text(c.label),
                selected: _care == c,
                onSelected: (_) => setState(() => _care = c),
              ),
          ],
        ),
        const SizedBox(height: 10),
        InAppCamera(
          taken: _photo,
          enabled: _atTree,
          onCapture: () => setState(() => _photo = true),
        ),
        const SizedBox(height: 6),
        Text(
          'Photos come from the in-app camera only — no gallery uploads. '
          'Neighbours can confirm your photo.',
          style: TextStyle(fontSize: 13.5, color: RatschColors.muted),
        ),
      ] else ...[
        const Text(
          'One tap — what is wrong near the tree?',
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.6,
          children: [
            for (final r in ReportType.values)
              _SelectTile(
                icon: r.icon,
                label: r.label,
                selected: _report == r,
                onTap: () => setState(() => _report = r),
              ),
          ],
        ),
      ],
      const SizedBox(height: 12),
      _noteField('Add a note (optional)', required: false),
    ],
    GiftTier.thing => _thingDetails(t, store),
  };

  List<Widget> _thingDetails(RatschTree t, RatschStore store) {
    final shops = store.shopsFor(t);
    final shop = store.shop(_shopId!);
    return [
      _heading(GiftTier.thing, 'Prepay something and hang it on ${t.name}'),
      const Text(
        'Partner shop',
        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      for (final s in shops)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _SelectTile(
            icon: s.kind.icon,
            label: s.name,
            subtitle: '${s.kind.label} · ${s.address}',
            selected: _shopId == s.id,
            onTap: () => setState(() {
              _shopId = s.id;
              if (!s.items.contains(_item)) _item = s.items.first;
            }),
          ),
        ),
      const SizedBox(height: 8),
      const Text(
        'What do you hang?',
        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          for (final item in ThingItem.values) ...[
            Expanded(
              child: _ItemTile(
                item: item,
                available: shop.items.contains(item),
                selected: _item == item,
                onTap: () => setState(() => _item = item),
              ),
            ),
            if (item != ThingItem.values.last) const SizedBox(width: 6),
          ],
        ],
      ),
      const SizedBox(height: 12),
      _noteField('A note always comes with it …', required: true),
      _anonymousSwitch(),
    ];
  }

  Widget _heading(GiftTier tier, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Icon(tier.icon, color: tier.color, size: 28),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );

  Widget _noteField(String hint, {required bool required}) => TextField(
    controller: _note,
    maxLength: 200,
    minLines: 3,
    maxLines: 5,
    decoration: InputDecoration(
      hintText: hint,
      helperText: required ? 'Required' : null,
      filled: true,
      fillColor: RatschColors.card,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );

  Widget _anonymousSwitch() => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    value: _anonymous,
    onChanged: (v) => setState(() => _anonymous = v),
    title: const Text('Give anonymously', style: TextStyle(fontSize: 14.5)),
  );

  // Step 2 -------------------------------------------------------------------

  List<Widget> _review(RatschTree t, RatschStore store) {
    final isCare = _tier == GiftTier.time && _timeMode == _TimeMode.care;
    final what = switch (_tier!) {
      GiftTier.words => 'A note for the next visitor',
      GiftTier.time => isCare ? _care.label : 'Report: ${_report!.label}',
      GiftTier.thing => '${_item!.label} at ${store.shop(_shopId!).name}',
    };
    return [
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_tier!.icon, color: _tier!.color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${_tier!.label} gift for ${t.name}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 22),
            _ReviewLine('What', what),
            if (_note.text.trim().isNotEmpty)
              _ReviewLine('Note', '“${_note.text.trim()}”'),
            _ReviewLine('From', _anonymous ? 'Anonymous' : store.me),
            if (isCare)
              _ReviewLine(
                'Proof',
                'In-app photo · GPS ≤ ${RatschStore.proximityM.round()} m',
              ),
            if (_tier == GiftTier.thing) ...[
              _ReviewLine(
                'Price',
                '${_item!.priceLabel} (prepaid, mock payment)',
              ),
              const _ReviewLine(
                'Who gets it',
                'Anyone at the tree. No questions asked.',
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      Panel(
        color: RatschColors.mint,
        borderColor: RatschColors.mint,
        child: Row(
          children: [
            Icon(Icons.auto_awesome, color: RatschColors.forest),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _willLight(store, t)
                    ? 'This gift makes ${t.name} light up!'
                    : 'This hangs ornament #${store.ornaments(t) + 1} on ${t.name}.',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  bool _willLight(RatschStore store, RatschTree t) =>
      store.ornaments(t) + 1 == RatschStore.lightUpThreshold;

  // Step 3 -------------------------------------------------------------------

  List<Widget> _done(RatschTree t, RatschStore store) {
    final gatherings = store.gatheringsFor(t.id);
    return [
      Container(
        height: 280,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: store.isLit(t)
                ? const [Color(0xFF1E3A2A), Color(0xFF3B5E3A)]
                : const [Color(0xFFDCE9F2), Color(0xFFEFF3E2)],
          ),
        ),
        child: TreeIllustration(
          ornamentColors: store.ornamentColors(t),
          threshold: RatschStore.lightUpThreshold,
          animateLast: true,
          celebrate: _litNow,
        ),
      ),
      const SizedBox(height: 16),
      Text(
        _litNow ? '${t.name} lights up!' : 'Your ornament is on ${t.name}',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 6),
      Text(
        switch (_gift!.tier) {
          GiftTier.thing =>
            'Your ${_gift!.item!.label} is hanging. The next person under the tree can take it.',
          GiftTier.time =>
            _gift!.isReport
                ? 'Thanks for reporting. Neighbours and the city can see it.'
                : 'Neighbours can confirm your photo for a bonus ornament.',
          GiftTier.words =>
            _gift!.pinned
                ? 'Your note is pinned: everyone who comes by can read it.'
                : 'Your neighbours will each read your note once.',
        },
        textAlign: TextAlign.center,
        style: TextStyle(color: RatschColors.muted),
      ),
      if (_litNow) ...[
        const SizedBox(height: 16),
        Panel(
          color: RatschColors.soft(const Color(0xFFFFF4D6)),
          borderColor: RatschColors.gold,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.celebration, color: RatschColors.amber),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Unterm Baum unlocked',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                gatherings.isEmpty
                    ? "${t.name}'s community can now meet at the tree."
                    : 'First session: ${gatherings.first.title} · ${gatherings.first.when}',
                style: const TextStyle(fontSize: 14),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 20),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        style: pillButton(),
        child: Text('Back to ${t.name}'),
      ),
    ];
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.step});
  final int step;

  @override
  Widget build(BuildContext context) {
    const labels = ['Choose', 'Details', 'Confirm'];
    Widget dot(int i) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(
          radius: 17,
          backgroundColor: i <= step ? RatschColors.forest : RatschColors.line,
          child: Text(
            '${i + 1}',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: i <= step ? Colors.white : RatschColors.muted,
            ),
          ),
        ),
        const SizedBox(height: 4),
        // Shrinks a little rather than crowd a narrow phone
        SizedBox(
          width: 76,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              labels[i],
              style: TextStyle(
                fontSize: 16,
                fontWeight: i == step ? FontWeight.w800 : FontWeight.w600,
                color: i <= step ? RatschColors.ink : RatschColors.muted,
              ),
            ),
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Container(
                  // Level with the middle of the circles
                  margin: const EdgeInsets.fromLTRB(0, 16, 0, 0),
                  height: 3,
                  color: i <= step ? RatschColors.forest : RatschColors.line,
                ),
              ),
            dot(i),
          ],
        ],
      ),
    );
  }
}

class _TierCard extends StatelessWidget {
  const _TierCard({
    required this.tier,
    required this.onTap,
    this.disabledReason,
  });
  final GiftTier tier;
  final VoidCallback onTap;
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final disabled = disabledReason != null;
    return Opacity(
      opacity: disabled ? 0.55 : 1,
      child: Material(
        color: RatschColors.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: disabled ? null : onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: RatschColors.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: tier.color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(tier.icon, color: tier.color, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Wraps on narrow phones instead of overflowing
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            tier.label,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          InfoChip(
                            label: tier.price,
                            background: tier.color.withValues(alpha: 0.12),
                            foreground: tier.color,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        disabledReason ?? tier.description,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: disabled
                              ? RatschColors.warn
                              : RatschColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: RatschColors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectTile extends StatelessWidget {
  const _SelectTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });
  final IconData icon;
  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? RatschColors.mint : RatschColors.card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? RatschColors.forest : RatschColors.line,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: RatschColors.forest),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: RatschColors.muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (selected)
                Icon(Icons.check_circle, size: 18, color: RatschColors.forest),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({
    required this.item,
    required this.available,
    required this.selected,
    required this.onTap,
  });
  final ThingItem item;
  final bool available;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: available ? 1 : 0.35,
      child: Material(
        color: selected ? RatschColors.mint : RatschColors.card,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: available ? onTap : null,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? RatschColors.forest : RatschColors.line,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              children: [
                Icon(item.icon, color: GiftTier.thing.color),
                const SizedBox(height: 4),
                Text(
                  item.label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  item.priceLabel,
                  style: TextStyle(fontSize: 13.5, color: RatschColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewLine extends StatelessWidget {
  const _ReviewLine(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(
              label,
              style: TextStyle(fontSize: 13.5, color: RatschColors.muted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
