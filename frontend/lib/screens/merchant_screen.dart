import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/geo.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Screen 5 — Merchant view: enter or scan a code, mark it redeemed, see the
/// week's suspended items.
class MerchantScreen extends StatefulWidget {
  const MerchantScreen({super.key});

  @override
  State<MerchantScreen> createState() => _MerchantScreenState();
}

class _MerchantScreenState extends State<MerchantScreen> {
  final _code = TextEditingController();
  String _shopId = 's1';
  (RedeemStatus, Claim?)? _result;

  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadWeek());
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// The shops nearest to you (there are hundreds), and the one picked.
  List<PartnerShop> _nearby(RatschStore store) {
    final u = store.userLocation;
    double d(PartnerShop s) => haversineM(u.lat, u.lon, s.lat, s.lon);
    final near = (store.shops.toList()..sort((a, b) => d(a).compareTo(d(b))))
        .take(30)
        .toList();
    if (!near.any((s) => s.id == _shopId)) near.insert(0, store.shop(_shopId));
    return near;
  }

  /// Logged in: this week's things hung at the shop, from the backend.
  Future<void> _loadWeek() async {
    if (!mounted) return;
    try {
      await RatschScope.read(context).loadShopGifts(_shopId);
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    }
  }

  Future<void> _redeem(RatschStore store) async {
    if (_code.text.trim().isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final result = await store.redeem(_code.text, _shopId);
      if (!mounted) return;
      setState(() => _result = result);
      if (result.$1 == RedeemStatus.ok) _code.clear();
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Mock scanner: picks up the newest active code for this shop.
  void _scan(RatschStore store) {
    Claim? found;
    for (final g in store.weekGiftsForShop(_shopId)) {
      final c = g.claim;
      // Only codes on this phone can be "seen" by the mock scanner.
      if (c != null && c.code.isNotEmpty && c.isActive(store.now)) {
        if (found == null || c.createdAt.isAfter(found.createdAt)) found = c;
      }
    }
    if (found == null) {
      showToast(context, 'No customer code in view');
      return;
    }
    _code.text = found.code;
    _redeem(store);
  }

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final shop = store.shop(_shopId);
    final week = store.weekGiftsForShop(_shopId);
    final hanging = week.where((g) => g.isHanging).length;
    final active = week
        .where((g) => g.claim?.isActive(store.now) ?? false)
        .length;
    final redeemed = week.where((g) => g.claim?.redeemed ?? false).length;
    final prepaid = week.fold<double>(
      0,
      (sum, g) => sum + (g.item?.price ?? 0),
    );

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          const Text(
            'Partner shop',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _shopId,
            isExpanded: true,
            decoration: InputDecoration(
              filled: true,
              fillColor: RatschColors.card,
              prefixIcon: Icon(shop.kind.icon, color: RatschColors.forest),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            items: [
              for (final s in _nearby(store))
                DropdownMenuItem(
                  value: s.id,
                  child: Text(s.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              setState(() {
                _shopId = v!;
                _result = null;
              });
              _loadWeek();
            },
          ),
          const SizedBox(height: 16),
          Panel(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Redeem a code',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _code,
                        textCapitalization: TextCapitalization.characters,
                        onSubmitted: (_) => _redeem(store),
                        style: const TextStyle(
                          fontSize: 20,
                          letterSpacing: 2,
                          fontWeight: FontWeight.w800,
                        ),
                        decoration: InputDecoration(
                          hintText: 'RB-XXX-XXX',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      onPressed: () => _scan(store),
                      tooltip: 'Scan QR',
                      icon: const Icon(Icons.qr_code_scanner),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: _busy ? null : () => _redeem(store),
                  style: pillButton(),
                  child: const Text('Mark redeemed'),
                ),
                if (_result != null) ...[
                  const SizedBox(height: 12),
                  _ResultBanner(result: _result!, store: store),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _Stat(value: '$hanging', label: 'Hanging'),
              const SizedBox(width: 8),
              _Stat(value: '$active', label: 'Codes active'),
              const SizedBox(width: 8),
              _Stat(value: '$redeemed', label: 'Redeemed'),
              const SizedBox(width: 8),
              _Stat(value: '€${prepaid.toStringAsFixed(0)}', label: 'Prepaid'),
            ],
          ),
          const SizedBox(height: 16),
          const SectionHeader(
            "This week's suspended items",
            icon: Icons.receipt_long,
          ),
          const SizedBox(height: 8),
          if (week.isEmpty)
            Text(
              'No gifts hung at your shop this week yet.',
              style: TextStyle(color: RatschColors.muted),
            ),
          for (final g in week) ...[
            _WeekRow(gift: g, store: store),
            const SizedBox(height: 6),
          ],
          const SizedBox(height: 12),
          Text(
            'Payments are mocked for the MVP. Gifts are prepaid when hung; you '
            'hand them out when a valid code is shown.',
            style: TextStyle(fontSize: 13.5, color: RatschColors.muted),
          ),
        ],
      ),
    );
  }
}

class _ResultBanner extends StatelessWidget {
  const _ResultBanner({required this.result, required this.store});
  final (RedeemStatus, Claim?) result;
  final RatschStore store;

  @override
  Widget build(BuildContext context) {
    final (status, claim) = result;
    final ok = status == RedeemStatus.ok;
    final text = switch (status) {
      RedeemStatus.ok when claim == null => 'Hand over the item.',
      RedeemStatus.ok =>
        'Hand over 1 × ${claim!.gift.item!.label}. From ${claim.gift.author} at '
            '${store.tree(claim.gift.treeId).name}.',
      RedeemStatus.unknown => 'Unknown code. Check the letters and try again.',
      RedeemStatus.wrongShop when claim == null =>
        'This code belongs to another shop.',
      RedeemStatus.wrongShop =>
        'This code belongs to ${store.shop(claim!.gift.shopId!).name}.',
      RedeemStatus.alreadyRedeemed => 'Already redeemed.',
      RedeemStatus.expired => 'Code expired (valid for 30 minutes).',
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ok
            ? RatschColors.mint
            : RatschColors.soft(const Color(0xFFF8E1DA)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.error_outline,
            color: ok ? RatschColors.leaf : GiftTier.thing.color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ok ? 'Redeemed' : 'Not redeemed',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(text, style: const TextStyle(fontSize: 13.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: RatschColors.mint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            Text(
              label,
              style: TextStyle(fontSize: 13, color: RatschColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({required this.gift, required this.store});
  final Gift gift;
  final RatschStore store;

  @override
  Widget build(BuildContext context) {
    final c = gift.claim;
    final (label, bg, fg) = c == null
        ? (
            'Hanging',
            RatschColors.soft(const Color(0xFFF8E1DA)),
            GiftTier.thing.color,
          )
        : c.redeemed
        ? ('Redeemed', RatschColors.mint, RatschColors.forest)
        : c.isExpired(store.now)
        ? ('Expired', RatschColors.line, RatschColors.muted)
        : (
            'Code active',
            RatschColors.soft(const Color(0xFFFFF4D6)),
            RatschColors.warn,
          );
    return Panel(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          TierBadge(gift, size: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${gift.item!.label} · ${gift.item!.priceLabel}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  '${store.tree(gift.treeId).name} · ${timeAgo(gift.createdAt, store.now)}'
                  '${c != null && c.code.isNotEmpty ? ' · ${c.code}' : ''}',
                  style: TextStyle(fontSize: 13.5, color: RatschColors.muted),
                ),
              ],
            ),
          ),
          InfoChip(label: label, background: bg, foreground: fg),
        ],
      ),
    );
  }
}
