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
    'Attention',
    'Water it, clean the pit, or report a problem',
    'Free',
    Icons.water_drop_outlined,
    Color(0xFF4A8FC9),
  ),
  thing(
    'Present',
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

  /// A shop from `GET /shops`; null for a kind or item this app doesn't know.
  static PartnerShop? fromJson(Map<String, dynamic> json) {
    final kind = ShopKind.values.asNameMap()[json['kind']];
    final names = ThingItem.values.asNameMap();
    final items = [
      for (final i in json['items'] as List<dynamic>? ?? const []) ?names[i],
    ];
    if (kind == null || items.isEmpty) return null;
    return PartnerShop(
      id: json['id'] as String,
      name: json['name'] as String,
      kind: kind,
      address: json['address'] as String? ?? '',
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      items: items,
    );
  }

  final String id;
  final String name;
  final ShopKind kind;
  final String address;
  final double lat;
  final double lon;
  final List<ThingItem> items;
}

/// Someone in a tree's community (a user who adopted it).
class TreeMember {
  const TreeMember(
    this.name, {
    this.since,
    this.profilePicturePath,
    this.userId,
  });

  final String name;

  /// Backend user id; null for mock members.
  final int? userId;

  final String? profilePicturePath;

  /// When they adopted the tree; null for mock members.
  final DateTime? since;
}

/// The tree suggests writing to a fellow adopter who told it something good
/// or bad in the last day (`GET /trees/<id>/nudges`).
class Nudge {
  const Nudge({
    required this.memoryId,
    required this.userId,
    required this.name,
    required this.summary,
    required this.positive,
    this.profilePicturePath,
  });

  factory Nudge.fromJson(Map<String, dynamic> json) => Nudge(
    memoryId: json['id'] as int,
    userId: json['user_id'] as int,
    name: json['username'] as String,
    summary: json['summary'] as String,
    positive: json['mood'] == 'positive',
    profilePicturePath: json['profile_picture_path'] as String?,
  );

  final int memoryId;
  final int userId;
  final String name;

  /// What happened, in a few words ("job lost", "passed exam").
  final String summary;

  /// Good news (congratulate) rather than bad (a few kind words).
  final bool positive;
  final String? profilePicturePath;

  /// Who to write to, for the message wall's composer.
  TreeMember get member =>
      TreeMember(name, userId: userId, profilePicturePath: profilePicturePath);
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
    this.activity = 0,
  });

  /// The app's key for the tree: `T-<backendId>` for a backend tree (made
  /// only from [backendId], so one tree always has the same key), or
  /// `RB-0001`… for a mock tree.
  final String id;

  /// Id in the backend (`/trees/<id>`); null for mock trees. This is the
  /// tree's one real id: the database, the API and the admin panel ("#17")
  /// all use it, and [id] is made from it (`T-17`).
  final int? backendId;

  /// How the tree is named to people: its backend id like in the admin
  /// panel ("#17"), or "demo" for a mock tree (guest mode; not in the
  /// database).
  String get label => backendId != null ? '#$backendId' : 'demo';

  /// Whether `GET /trees/<backendId>/model` has a 3D scan of this tree.
  final bool hasModel;

  /// A few sentences in which the tree introduces itself (from the backend).
  final String? introduction;

  /// Backend trees: gifts, notes, care actions and messages ever left there
  /// (`activity` from `GET /trees`), so the map can show how lively a tree is
  /// without loading its gifts.
  int activity;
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
    this.backendId,
    this.authorProfilePicturePath,
    this.mine = false,
    this.pinned = false,
    this.read = false,
  });

  /// A gift from `GET /trees/<id>/gifts` (or nested in a claim) on the
  /// backend tree [treeId]. Your own gifts get [me] as author. Returns null
  /// for tiers, items or actions this app version does not know.
  static Gift? fromJson(
    Map<String, dynamic> json, {
    required String treeId,
    required String me,
  }) {
    T? byName<T extends Enum>(List<T> values, Object? name) {
      for (final v in values) {
        if (v.name == name) return v;
      }
      return null;
    }

    final tier = byName(GiftTier.values, json['tier']);
    final item = byName(ThingItem.values, json['item']);
    if (tier == null || (tier == GiftTier.thing && item == null)) return null;
    final author = json['anonymous'] == true
        ? 'Anonymous'
        : json['mine'] == true
        ? me
        : json['author_username'] as String? ?? 'A neighbour';
    final gift = Gift(
      id: 'b${json['id']}',
      backendId: json['id'] as int,
      treeId: treeId,
      tier: tier,
      author: author,
      authorProfilePicturePath: json['anonymous'] == true
          ? null
          : json['author_profile_picture_path'] as String?,
      // Sealed notes of hanging things come back as null.
      note: json['note'] as String? ?? '',
      createdAt: DateTime.parse(json['created_at'] as String),
      item: item,
      shopId: json['shop_id'] as String?,
      care: byName(CareAction.values, json['care']),
      report: byName(ReportType.values, json['report']),
      hasPhoto: json['has_photo'] as bool? ?? false,
      mine: json['mine'] == true,
      pinned: json['pinned'] == true,
      read: json['read'] == true,
    );
    final claim = json['claim'];
    if (claim is Map<String, dynamic>) {
      gift.claim = Claim.fromJson(claim, gift);
    }
    return gift;
  }

  final String id;

  /// Gift id on the backend (`/gifts/<id>`); null for mock gifts.
  final int? backendId;
  final String treeId;
  final GiftTier tier;
  final String author;
  final String? authorProfilePicturePath;

  /// Empty while sealed: a hanging thing's note until you take it, a note
  /// (words) until you read it (unless it is pinned).
  final String note;
  final DateTime createdAt;

  /// You gave it (also when anonymous).
  final bool mine;

  /// Notes (words): each person reads a note once, then it is gone from the
  /// tree for them (others still find it until they read it too). Pinned
  /// notes stay for everyone to read.
  bool pinned;

  /// A note you can read without using it up.
  bool get noteOpen => pinned;

  /// You read this note already (it stays on the tree for you only when
  /// pinned).
  bool read;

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
  Claim({
    required this.code,
    required this.gift,
    required this.createdAt,
    DateTime? expiresAt,
  }) : expiresAt = expiresAt ?? createdAt.add(validity);

  /// A claim from the backend. The code is only sent to whoever took the
  /// gift (and to the shop redeeming it); otherwise it is empty.
  factory Claim.fromJson(Map<String, dynamic> json, Gift gift) => Claim(
    code: json['code'] as String? ?? '',
    gift: gift,
    createdAt: DateTime.parse(json['created_at'] as String),
    expiresAt: DateTime.parse(json['expires_at'] as String),
  )..redeemedAt = DateTime.tryParse(json['redeemed_at'] as String? ?? '');

  static const validity = Duration(minutes: 30);

  /// RB-XXX-XXX; empty for someone else's backend claim.
  final String code;
  final Gift gift;
  final DateTime createdAt;
  final DateTime expiresAt;
  DateTime? redeemedAt;

  bool get redeemed => redeemedAt != null;
  bool isExpired(DateTime now) => !redeemed && now.isAfter(expiresAt);
  bool isActive(DateTime now) => !redeemed && !isExpired(now);
}

/// A message hanging at a tree, left by one adopter for another. Only the two
/// of them see it; once the recipient has read it, it is gone
/// (`/trees/<id>/messages`).
class WallPost {
  WallPost({
    required this.id,
    required this.treeId,
    required this.author,
    required this.text,
    required this.createdAt,
    required this.backendId,
    required this.authorId,
    required this.recipientId,
    this.recipient,
    this.authorProfilePicturePath,
    this.locked = false,
  });

  /// A message from `GET /trees/<id>/messages`.
  factory WallPost.fromJson(String treeId, Map<String, dynamic> json) =>
      WallPost(
        id: 'm${json['id']}',
        treeId: treeId,
        author: json['author_username'] as String,
        text: json['content'] as String? ?? '',
        createdAt: DateTime.parse(json['created_at'] as String),
        backendId: json['id'] as int,
        authorId: json['author_id'] as int,
        authorProfilePicturePath:
            json['author_profile_picture_path'] as String?,
        recipientId: json['recipient_id'] as int,
        recipient: json['recipient_username'] as String?,
        locked: json['locked'] as bool? ?? false,
      );

  final String id;
  final int backendId;
  final String treeId;

  /// Backend user ids of who left it and who it is for.
  final int authorId;
  final int recipientId;
  final String author;
  final String? recipient;
  final String? authorProfilePicturePath;
  final String text;
  final DateTime createdAt;

  /// A message for you, fetched away from the tree: you see it waits, but
  /// its [text] only comes when you stand at the tree.
  final bool locked;
}

/// Something the tree itself posted for its adopters: an activity several
/// of them might enjoy together (`GET /trees/<id>/posts`). A green envelope.
class TreePost {
  TreePost({
    required this.id,
    required this.treeId,
    required this.text,
    required this.createdAt,
    this.locked = false,
    this.read = false,
  });

  factory TreePost.fromJson(String treeId, Map<String, dynamic> json) =>
      TreePost(
        id: json['id'] as int,
        treeId: treeId,
        text: json['content'] as String? ?? '',
        createdAt: DateTime.parse(json['created_at'] as String),
        locked: json['locked'] as bool? ?? false,
        read: json['read'] as bool? ?? false,
      );

  final int id;
  final String treeId;

  /// Empty while [locked] (fetched away from the tree).
  final String text;
  final DateTime createdAt;
  final bool locked;

  /// You read it already.
  bool read;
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

/// What one person has contributed (profile card).
class UserStats {
  const UserStats({
    required this.giftsGiven,
    required this.careActions,
    required this.wallPosts,
  });

  final int giftsGiven;
  final int careActions;
  final int wallPosts;
}
