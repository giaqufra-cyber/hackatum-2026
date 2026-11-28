import 'package:flutter/material.dart';

/// Domain model for Ratsch-Baum. Mirrors what the backend should eventually
/// serve (see BACKEND_PROPOSAL.md); for now everything lives in [RatschStore].

/// The three gift levels. Everything you do is a gift to the tree.
enum GiftTier {
  words(
    'Words',
    'A short note for the next visitor',
    'Free',
    Icons.edit_note,
    Color(0xFFE0A93B),
  ),
  time(
    'Time',
    'Water it, clean the pit, or report a problem',
    'Free',
    Icons.water_drop_outlined,
    Color(0xFF4A8FC9),
  ),
  thing(
    'Thing',
    'Hang a prepaid Brezn, coffee or drink',
    'from €1.50',
    Icons.redeem,
    Color(0xFFC8553D),
  );

  const GiftTier(
    this.label,
    this.description,
    this.price,
    this.icon,
    this.color,
  );
  final String label;
  final String description;
  final String price;
  final IconData icon;
  final Color color;
}

/// Things that can be prepaid at a partner shop and "hung" on a tree.
enum ThingItem {
  brezn('Brezn', 1.50, Icons.bakery_dining),
  coffee('Coffee', 2.80, Icons.local_cafe),
  water('Water', 1.50, Icons.local_drink),
  beer('Beer', 3.50, Icons.sports_bar);

  const ThingItem(this.label, this.price, this.icon);
  final String label;
  final double price;
  final IconData icon;

  String get priceLabel => '€${price.toStringAsFixed(2)}';
}

enum CareAction {
  water('Water it', Icons.water_drop),
  cleanPit('Clean the tree pit', Icons.cleaning_services);

  const CareAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum ReportType {
  fullBin('Full bin', Icons.delete_outline),
  noise('Noise', Icons.volume_up_outlined),
  crowding('Crowding', Icons.groups_outlined),
  damage('Damage', Icons.warning_amber_rounded);

  const ReportType(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum ShopKind {
  bakery('Bakery', Icons.bakery_dining),
  cafe('Café', Icons.local_cafe),
  kiosk('Kiosk', Icons.storefront);

  const ShopKind(this.label, this.icon);
  final String label;
  final IconData icon;
}

class PartnerShop {
  const PartnerShop({
    required this.id,
    required this.name,
    required this.kind,
    required this.address,
    required this.lat,
    required this.lon,
    required this.items,
  });

  final String id;
  final String name;
  final ShopKind kind;
  final String address;
  final double lat;
  final double lon;
  final List<ThingItem> items;
}

class RatschTree {
  RatschTree({
    required this.id,
    required this.name,
    required this.species,
    required this.latin,
    required this.lat,
    required this.lon,
    required this.district,
    required this.ageYears,
    required this.heightM,
    required this.communitySize,
    required this.baseOrnaments,
    required this.thirsty,
    this.story,
    this.place,
    this.backendId,
    this.hasModel = false,
    this.introduction,
  });

  final String id;

  /// Id in the backend (`/trees/<id>`); null for mock trees.
  final int? backendId;

  /// Whether `GET /trees/<backendId>/model` has a 3D scan of this tree.
  final bool hasModel;

  /// A few sentences in which the tree introduces itself (from the backend).
  final String? introduction;
  String name;
  String species;
  String latin;
  final double lat;
  final double lon;
  final String district;
  int ageYears;
  int heightM;

  /// People who adopted this tree (1 person = 1 tree, 1 tree = many people).
  int communitySize;

  /// Ornaments from gifts given before this session (mock history).
  int baseOrnaments;
  bool thirsty;
  String? story;
  String? place;

  /// Partner shops within ~300 m. Empty → only Words and Time gifts.
  final List<String> shopIds = [];

  bool get hasPartner => shopIds.isNotEmpty;
  String get title => '$name the $species';
}

class Gift {
  Gift({
    required this.id,
    required this.treeId,
    required this.tier,
    required this.author,
    required this.note,
    required this.createdAt,
    this.item,
    this.shopId,
    this.care,
    this.report,
    this.hasPhoto = false,
  });

  final String id;
  final String treeId;
  final GiftTier tier;
  final String author;
  final String note;
  final DateTime createdAt;

  /// Thing gifts.
  final ThingItem? item;
  final String? shopId;

  /// Time gifts: either a care action (with in-app photo) or a report.
  final CareAction? care;
  final ReportType? report;
  final bool hasPhoto;

  /// Peer validation of care photos.
  int confirmations = 0;
  int flags = 0;
  bool reviewedByMe = false;

  /// Set when someone takes a hanging Thing gift.
  Claim? claim;

  bool get isHanging => tier == GiftTier.thing && claim == null;
  bool get isCare => tier == GiftTier.time && care != null;
  bool get isReport => tier == GiftTier.time && report != null;

  String get headline => switch (tier) {
    GiftTier.words => 'Left a note',
    GiftTier.time =>
      care != null ? care!.label : 'Reported: ${report?.label ?? 'problem'}',
    GiftTier.thing => 'Hung a ${item?.label ?? 'gift'}',
  };
}

class Claim {
  Claim({required this.code, required this.gift, required this.createdAt});

  static const validity = Duration(minutes: 30);

  final String code;
  final Gift gift;
  final DateTime createdAt;
  DateTime? redeemedAt;

  DateTime get expiresAt => createdAt.add(validity);
  bool get redeemed => redeemedAt != null;
  bool isExpired(DateTime now) => !redeemed && now.isAfter(expiresAt);
  bool isActive(DateTime now) => !redeemed && !isExpired(now);
}

/// A post on a tree's message wall (its guestbook).
class WallPost {
  WallPost({
    required this.id,
    required this.treeId,
    required this.author,
    required this.text,
    required this.createdAt,
    this.likes = 0,
    this.pinned = false,
  });

  final String id;
  final String treeId;
  final String author;
  final String text;
  final DateTime createdAt;
  int likes;
  bool likedByMe = false;

  /// Pinned by a long-time member (house rules, welcome note).
  final bool pinned;
}

enum GatheringKind {
  tea('Tea', Icons.emoji_food_beverage_outlined),
  guitar('Guitar', Icons.music_note_outlined),
  meditation('Meditation', Icons.self_improvement),
  yoga('Yoga', Icons.accessibility_new);

  const GatheringKind(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// "Unterm Baum": small community sessions, unlocked once a tree is decorated.
class Gathering {
  Gathering({
    required this.kind,
    required this.title,
    required this.when,
    required this.host,
    this.going = 0,
  });

  final GatheringKind kind;
  final String title;
  final String when;
  final String host;
  int going;
  bool joined = false;
}
