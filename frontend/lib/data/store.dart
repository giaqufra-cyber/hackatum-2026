import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'api.dart';
import 'data_trees.dart';
import 'geo.dart';
import 'models.dart';

/// In-memory app state with mock data. Every method here maps to one backend
/// endpoint proposed in BACKEND_PROPOSAL.md, so it can be swapped for HTTP
/// calls later without touching the screens.
class RatschStore extends ChangeNotifier {
  RatschStore({
    this.simulateGps = true,
    DateTime Function()? clock,
    this.remote,
  }) : _clock = clock ?? DateTime.now {
    _seed();
    remote?.addListener(notifyListeners); // a map tile arrived
  }

  /// Rules from the brief.
  static const proximityM = 35.0;
  static const partnerRadiusM = 300.0;
  static const lightUpThreshold = 12;
  static const claimCooldown = Duration(days: 7);
  static const confirmationsForBonus = 3;

  /// Animate a walk towards the tree in GPS checks (off in tests).
  final bool simulateGps;
  final DateTime Function() _clock;
  DateTime get now => _clock();

  final String me = 'You';

  late final List<RatschTree> trees;
  final Map<String, RatschTree> _byId = {};
  late final List<PartnerShop> shops;
  final Map<String, PartnerShop> _shopById = {};
  final List<Gift> _gifts = [];
  final Map<String, List<Gathering>> _gatherings = {};
  final Map<String, List<WallPost>> _wall = {};
  final _rnd = math.Random();
  int _giftSeq = 0;

  /// Mock neighbours used to fill tree communities.
  static const _neighbours = [
    'Marta',
    'Jonas',
    'Yuki',
    'Lena',
    'Sepp',
    'Anjan',
    'Kathi',
    'Resi',
    'Toni',
    'Moni',
    'Beni',
    'Fanny',
    'Quirin',
    'Hanni',
    'Lorenz',
    'Gretl',
    'Amir',
    'Sofia',
    'Paul',
    'Elif',
    'Max',
    'Nora',
    'Ben',
    'Ida',
    'Felix',
    'Mila',
    'Lukas',
    'Zoe',
    'Emre',
    'Clara',
    'Jakob',
    'Rosa',
  ];

  /// The demo tree everything starts on.
  late final RatschTree demoTree;

  /// Backend tree the app starts at (TUM campus, has a 3D model).
  static const startTreeBackendId = 546;
  static const startTreeLocation = LatLon(48.14895078, 11.56919092);

  /// User position: the phone GPS while [gpsLive], otherwise a demo position
  /// next to the start tree (backend tree 546).
  late LatLon userLocation;

  /// Tree shown in the Tree tab before the user picks one: backend tree 546
  /// once it is loaded (logged in), otherwise the mock demo tree.
  String get startTreeId {
    if (usesRemote) {
      final t = _remoteTrees[startTreeBackendId];
      if (t != null) return t.id;
    }
    return demoTree.id;
  }

  String? adoptedTreeId;
  DateTime? lastClaimAt;
  Claim? myLastClaim;

  /// Selection funnel for the algorithm showcase.
  late final List<SelectionStep> selectionFunnel;

  // ---------------------------------------------------------------------------
  // Queries
  // ---------------------------------------------------------------------------

  RatschTree tree(String id) => _byId[id]!;
  PartnerShop shop(String id) => _shopById[id]!;

  /// Loads the partner shops around Munich (`GET /shops`), on top of the
  /// pilot shops, and gives every tree loaded so far the ones near it.
  Future<void> loadShops() async {
    final api = remote?.api;
    if (api == null || api.token == null) return;
    final json = await api.shops();
    var added = false;
    for (final row in json) {
      final s = PartnerShop.fromJson(row);
      if (s == null || _shopById.containsKey(s.id)) continue;
      shops.add(s);
      _shopById[s.id] = s;
      added = true;
    }
    if (!added) return;
    for (final t in _remoteTrees.values) {
      _assignShops(t);
    }
    notifyListeners();
  }

  /// [t]'s partner shops: the ones within [partnerRadiusM], nearest first.
  void _assignShops(RatschTree t) {
    double d(PartnerShop s) => haversineM(t.lat, t.lon, s.lat, s.lon);
    t.shopIds
      ..clear()
      ..addAll(
        (shops.where((s) => d(s) <= partnerRadiusM).toList()
              ..sort((a, b) => d(a).compareTo(d(b))))
            .map((s) => s.id),
      );
  }

  List<PartnerShop> shopsFor(RatschTree t) => [
    for (final id in t.shopIds) _shopById[id]!,
  ];

  List<Gift> giftsFor(String treeId) =>
      _gifts.where((g) => g.treeId == treeId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// Gifts hanging on [treeId], newest first. For backend trees this starts
  /// loading `GET /trees/<id>/gifts` once (safe to call from `build`, the
  /// store notifies when they arrive).
  List<Gift> hangingFor(String treeId) {
    _ensureGifts(treeId);
    return giftsFor(treeId).where(_hangs).toList();
  }

  /// Hanging, or taken but its code ran out unredeemed: then it hangs again
  /// (the backend releases such claims too).
  bool _hangs(Gift g) =>
      g.isHanging ||
      (g.tier == GiftTier.thing && (g.claim?.isExpired(now) ?? false));

  /// The prepaid items hanging on [treeId] for the 3D model (`brezn`, …),
  /// oldest first, at most 6: they hang from the crown until someone takes
  /// them.
  List<String> hangingItemsFor(String treeId) {
    final things = [
      for (final g in hangingFor(treeId))
        if (g.item != null) g,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return [for (final g in things.take(6)) g.item!.name];
  }

  /// Notes (Words gifts) left on [treeId], newest first. They hang on the
  /// tree for everyone to read; reading one does not use them up.
  List<Gift> notesFor(String treeId) {
    _ensureGifts(treeId);
    return giftsFor(treeId).where((g) => g.tier == GiftTier.words).toList();
  }

  /// Whether [t]'s gifts live on the backend (`/trees/<id>/gifts`).
  bool hasRemoteGifts(RatschTree t) => usesRemote && t.backendId != null;

  final Set<String> _giftsRequested = {};

  void _ensureGifts(String treeId) {
    final t = _byId[treeId];
    if (t == null || !hasRemoteGifts(t) || !_giftsRequested.add(treeId)) {
      return;
    }
    loadGifts(treeId).catchError((Object _) {}); // offline: show what we have
  }

  /// Loads a backend tree's gifts (`GET /trees/<id>/gifts`), replacing the
  /// ones loaded before. Does nothing for mock trees. Throws [ApiException]
  /// on failure.
  Future<void> loadGifts(String treeId) async {
    final t = tree(treeId);
    if (!hasRemoteGifts(t)) return;
    _giftsRequested.add(treeId);
    final epoch = _userEpoch;
    final json = await remote!.api.treeGifts(t.backendId!);
    if (epoch != _userEpoch) return; // for the user before
    _gifts.removeWhere((g) => g.treeId == treeId && g.backendId != null);
    for (final j in json) {
      final g = Gift.fromJson(j, treeId: treeId, me: me);
      if (g != null && _knownShop(g)) _gifts.add(g);
    }
    notifyListeners();
  }

  /// Reads the note [g] and returns its text (`POST /gifts/<id>/read` for
  /// backend notes). Unless it is pinned, it is gone from the tree for you
  /// afterwards; others still find it. Throws [ApiException] on failure.
  Future<String> readNote(Gift g) async {
    if (!canTakeFrom(g.treeId)) {
      throw StateError('Only people who adopted this tree can read its notes');
    }
    requireAt(tree(g.treeId), 'read its notes');
    var text = g.note;
    if (g.backendId != null) {
      final json = await remote!.api.readNote(g.backendId!, at: userLocation);
      text = json['note'] as String? ?? '';
    }
    g.read = true;
    if (!g.noteOpen) _gifts.removeWhere((o) => o.id == g.id);
    notifyListeners();
    return text;
  }

  /// Pins or unpins your note [g] (`PUT /gifts/<id>/pin`). Pinned notes stay
  /// on the tree after they were read. Throws [ApiException] on failure.
  Future<void> pinNote(Gift g, bool pinned) async {
    if (g.backendId != null) {
      final json = await remote!.api.pinNote(g.backendId!, pinned);
      g.pinned = json['pinned'] as bool? ?? pinned;
    } else {
      g.pinned = pinned;
    }
    notifyListeners();
  }

  /// Thing gifts must point at a shop of this app's catalogue.
  bool _knownShop(Gift g) =>
      g.tier != GiftTier.thing || _shopById.containsKey(g.shopId);

  /// Adds a backend gift, replacing an older copy of it.
  void _putRemote(Gift g) {
    _gifts.removeWhere((o) => o.backendId == g.backendId);
    _gifts.add(g);
  }

  /// Turns a backend gift (with its `tree_id`) into a [Gift], loading its
  /// tree if needed. Null if the tree, tier or shop is unknown here.
  Future<Gift?> _remoteGift(Map<String, dynamic> json) async {
    final t = await _remoteTree(json['tree_id'] as int);
    if (t == null) return null;
    final g = Gift.fromJson(json, treeId: t.id, me: me);
    return g != null && _knownShop(g) ? g : null;
  }

  /// The backend tree [backendId], fetched with `GET /trees/<id>` if it is
  /// not loaded yet.
  Future<RatschTree?> _remoteTree(int backendId) async {
    final known = _remoteTrees[backendId];
    if (known != null || remote == null) return known;
    final d = DataTree.fromJson(await remote!.api.tree(backendId));
    if (d == null) return null;
    return _remoteTrees[backendId] ??= _fromData(d);
  }

  int bonusOrnaments(String treeId) => _gifts
      .where(
        (g) =>
            g.treeId == treeId &&
            g.isCare &&
            g.confirmations >= confirmationsForBonus,
      )
      .length;

  /// Each gift = 1 ornament, plus a bonus for peer-confirmed care actions.
  int ornaments(RatschTree t) =>
      t.baseOrnaments +
      _gifts.where((g) => g.treeId == t.id).length +
      bonusOrnaments(t.id);

  bool isLit(RatschTree t) => ornaments(t) >= lightUpThreshold;

  /// One colour per ornament, oldest first (newest gift last).
  List<Color> ornamentColors(RatschTree t) {
    const palette = [
      Color(0xFFC8553D),
      Color(0xFFE0A93B),
      Color(0xFF4A8FC9),
      Color(0xFFB07CC6),
    ];
    return [
      for (var i = 0; i < t.baseOrnaments; i++) palette[i % palette.length],
      for (var i = 0; i < bonusOrnaments(t.id); i++) const Color(0xFFF2C14E),
      for (final g in giftsFor(t.id).reversed) g.tier.color,
    ];
  }

  /// 0 = quiet, 1 = some, 2 = active, 3 = lit up: by the ornaments
  /// (gifts) on the tree, or for backend trees what the backend counts
  /// ([RatschTree.activity], also for trees whose gifts aren't loaded).
  int activityLevel(RatschTree t) {
    final o = ornaments(t);
    final a = t.activity;
    if (o >= lightUpThreshold || a >= 8) return 3;
    if (o >= 5 || a >= 4) return 2;
    if (o >= 1 || a >= 1) return 1;
    return 0;
  }

  List<Gathering> gatheringsFor(String treeId) =>
      _gatherings[treeId] ?? const [];

  /// Everyone who adopted [t] ("part of the tree"): you first if it is your
  /// tree, then neighbours who left gifts here, then the rest of the
  /// community. Backend: `GET /ratsch-trees/{id}/members`.
  List<String> membersFor(RatschTree t) {
    final mine = adoptedTreeId == t.id;
    final others = math.max(0, t.communitySize - (mine ? 1 : 0));
    final names = <String>[];
    for (final g in giftsFor(t.id).reversed) {
      if (names.length >= others) break;
      if (g.author != me &&
          g.author != 'Anonymous' &&
          !names.contains(g.author)) {
        names.add(g.author);
      }
    }
    // Deterministic filler so a tree always shows the same community.
    final rnd = math.Random(t.id.hashCode);
    final pool = [..._neighbours]..shuffle(rnd);
    for (final n in pool) {
      if (names.length >= others) break;
      if (!names.contains(n)) names.add(n);
    }
    var extra = 1;
    while (names.length < others) {
      names.add('Neighbour ${extra++}');
    }
    return [if (mine) me, ...names];
  }

  /// Backend communities by tree id (`GET /trees/<id>/adopters`).
  final Map<String, List<TreeMember>> _communities = {};
  final Set<String> _communityLoading = {};
  final Set<String> _communityFailed = {};

  /// The people who adopted [t], earliest first; [myUsername] is shown as
  /// [me].
  ///
  /// Logged in, backend trees: `GET /trees/<id>/adopters`, fetched once
  /// (safe to call from `build`, the store notifies when it arrives). Returns
  /// null while loading or if the request failed. Other trees: the mock
  /// community from [membersFor].
  List<TreeMember>? communityOf(RatschTree t, {String? myUsername}) {
    if (!usesRemote || t.backendId == null) {
      return [for (final n in membersFor(t)) TreeMember(n)];
    }
    final members = _communities[t.id];
    if (members == null) {
      _loadCommunity(t);
      return null;
    }
    return [
      for (final m in members)
        m.name == myUsername
            ? TreeMember(
                me,
                since: m.since,
                profilePicturePath: m.profilePicturePath,
                userId: m.userId,
              )
            : m,
    ];
  }

  /// Fetches [t]'s community again (after adopting or leaving).
  void refreshCommunity(RatschTree t) {
    _communityFailed.remove(t.id);
    if (_communities.containsKey(t.id)) _loadCommunity(t);
  }

  Future<void> _loadCommunity(RatschTree t) async {
    if (_communityFailed.contains(t.id) || !_communityLoading.add(t.id)) {
      return;
    }
    final epoch = _userEpoch;
    try {
      final adopters = await remote!.api.treeAdopters(t.backendId!);
      if (epoch != _userEpoch) return; // asked again for the new user
      _communities[t.id] = [
        for (final a in adopters)
          TreeMember(
            a.username,
            since: a.adoptedAt,
            profilePicturePath: a.profilePicturePath,
            userId: a.id,
          ),
      ];
      t.communitySize = adopters.length;
    } on ApiException {
      _communityFailed.add(t.id);
    } finally {
      _communityLoading.remove(t.id);
    }
    notifyListeners();
  }

  /// Messages hanging at [treeId] that you left or that wait for you,
  /// newest first. This is what the last [loadWall] returned (empty until
  /// then).
  List<WallPost> wallFor(String treeId) =>
      [...?_wall[treeId]]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// Whether [t] has a message wall: only backend trees (messages go from
  /// one adopter to another, so they need logged-in users).
  bool hasRemoteWall(RatschTree t) => usesRemote && t.backendId != null;

  /// Only people who adopted a tree can leave messages at it (the backend
  /// enforces the same rule).
  bool canPostOnWall(RatschTree t) => adoptedTreeId == t.id;

  /// Only people who adopted a tree can take its gifts and read its notes
  /// (the backend enforces the same rule).
  bool canTakeFrom(String treeId) => adoptedTreeId == treeId;

  /// Leaving a message or hanging something at a tree, reading what waits
  /// there and taking a gift only work standing at it (within [reachM];
  /// the backend checks the position the app sends, too).
  void requireAt(RatschTree t, String doing) {
    if (!inReach(t)) {
      throw StateError(
        'Walk to ${t.name} (within ${reachM.round()} m) to $doing',
      );
    }
  }

  /// Loads a backend tree's wall (`GET /trees/<id>/messages`). Does nothing
  /// for mock trees. Throws [ApiException] on failure.
  Future<void> loadWall(String treeId) async {
    final t = tree(treeId);
    if (!hasRemoteWall(t)) return;
    final epoch = _userEpoch;
    final json = await remote!.api.treeMessages(t.backendId!, at: userLocation);
    if (epoch != _userEpoch) return; // for the user before
    _wall[treeId] = [for (final m in json) WallPost.fromJson(treeId, m)];
    _wallLoaded.add(treeId);
    notifyListeners();
  }

  /// Backend walls fetched completely at least once.
  final Set<String> _wallLoaded = {};

  /// Newest message id per tree that you have seen on its wall.
  final Map<String, int> _wallSeenId = {};

  /// Unread messages on your adopted tree, as the backend counts them (its
  /// notifications: kept across app restarts, your own posts never count).
  /// Checked by [checkAdoptedTreeMessages], wherever you are.
  final Map<String, int> _unreadOnBackend = {};
  final Map<String, int> _unreadPersonal = {};
  int _messageCountRequest = 0;

  int unreadPersonalMessages(String treeId) => _unreadPersonal[treeId] ?? 0;

  /// Bumped by [forgetUser]; answers to requests made for the user before
  /// are dropped.
  int _userEpoch = 0;

  /// Forgets everything loaded for the signed-in user when they sign out or
  /// someone else signs in on this phone: what they have seen and has
  /// unread, their messages, the backend's gifts (which notes they may read,
  /// their codes), the gift they last took, tree communities and their
  /// stats. It is all loaded again for the new user.
  void forgetUser() {
    _userEpoch++;
    _wallSeenId.clear();
    _unreadOnBackend.clear();
    _unreadPersonal.clear();
    _messageCountRequest++;
    _wall.removeWhere((treeId, _) => _byId[treeId]?.backendId != null);
    _wallLoaded.clear();
    _treePosts.clear();
    _gifts.removeWhere((g) => g.backendId != null);
    _giftsRequested.clear();
    _communities.clear();
    _communityFailed.clear();
    _remoteStats = null;
    lastClaimAt = null;
    myLastClaim = null;
    notifyListeners();
  }

  /// Asks the backend how many unread messages your adopted tree has
  /// (errors are ignored: offline, try again next time).
  Future<void> checkAdoptedTreeMessages() async {
    final t = adoptedTree;
    if (!usesRemote || t?.backendId == null) return;
    final api = remote!.api;
    final epoch = _userEpoch;
    final request = ++_messageCountRequest;
    try {
      final counts = await api.unreadMessageCounts(t!.backendId!);
      if (adoptedTreeId != t.id ||
          epoch != _userEpoch ||
          request != _messageCountRequest)
        return;
      final unread = counts.alerts;
      final changed = _unreadOnBackend[t.id] != unread;
      final personalChanged = _unreadPersonal[t.id] != counts.personal;
      _unreadOnBackend[t.id] = unread;
      _unreadPersonal[t.id] = counts.personal;
      if (changed || personalChanged) notifyListeners();
      // Load the wall, so it shows the new messages when opened
      if (unread > 0 && (changed || !_wallLoaded.contains(t.id))) {
        await checkWall(t.id);
      }
    } catch (_) {
      // offline or a bad answer: keep what we have, try again next time
    }
  }

  int _newestWallId(String treeId) {
    var newest = 0;
    for (final p in _wall[treeId] ?? const <WallPost>[]) {
      if (p.backendId > newest) newest = p.backendId;
    }
    return newest;
  }

  /// Messages on [treeId]'s wall you haven't seen yet: for your adopted tree
  /// the backend's unread count ([checkAdoptedTreeMessages]); for others
  /// what arrived since you last looked ([checkWall] / [checkNearbyWalls]).
  int newWallCount(String treeId) {
    final unread = _unreadOnBackend[treeId];
    final seen = _wallSeenId[treeId];
    if (unread != null && seen == null) return unread;
    final unseenPosts = (_wall[treeId] ?? const <WallPost>[])
        .where((p) => p.backendId > (seen ?? 0))
        .length;
    return unread == null ? unseenPosts : math.min(unread, unseenPosts);
  }

  /// Notes on [treeId] (for everyone) that you haven't read yet, not your
  /// own.
  int unreadNotes(String treeId) =>
      notesFor(treeId).where((g) => !g.mine && !g.read).length;

  /// The envelopes on [treeId]'s trunk: cream ones for unread notes on the
  /// tree ([unreadNotes]), red ones for personal messages ([newWallCount]).
  /// Each: 1 for 1–2 unread, 2 for 3–5, 3 for 6 or more. The trunk has room
  /// for 3; with both kinds, each keeps at least one, red first.
  /// What the tree itself posted (activity suggestions), newest first.
  final Map<String, List<TreePost>> _treePosts = {};

  List<TreePost> treePostsFor(String treeId) => _treePosts[treeId] ?? const [];

  /// The tree's posts you haven't read yet.
  int unreadTreePosts(String treeId) =>
      treePostsFor(treeId).where((p) => !p.read).length;

  /// Loads what your adopted tree posted (`GET /trees/<id>/posts`); the text
  /// only comes standing at the tree. Throws [ApiException] on failure.
  Future<void> loadTreePosts(String treeId) async {
    final t = tree(treeId);
    if (!hasRemoteWall(t) || adoptedTreeId != treeId) return;
    final epoch = _userEpoch;
    final json = await remote!.api.treePosts(t.backendId!, at: userLocation);
    if (epoch != _userEpoch) return; // for the user before
    _treePosts[treeId] = [for (final p in json) TreePost.fromJson(treeId, p)];
    notifyListeners();
  }

  /// You read [p] at the tree (`POST /tree-posts/<id>/read`); returns it with
  /// its text. Throws [StateError] away from the tree, [ApiException] if the
  /// backend refuses.
  Future<TreePost> readTreePost(TreePost p) async {
    final t = tree(p.treeId);
    requireAt(t, 'read what it posted');
    final json = await remote!.api.readTreePost(p.id, at: userLocation);
    final read = TreePost.fromJson(p.treeId, json)..read = true;
    final list = _treePosts[p.treeId];
    final i = list?.indexWhere((q) => q.id == p.id) ?? -1;
    if (i >= 0) list![i] = read;
    notifyListeners();
    return read;
  }

  ({int notes, int personal, int tree}) envelopesFor(String treeId) {
    int level(int unread) => switch (unread) {
      0 => 0,
      <= 2 => 1,
      <= 5 => 2,
      _ => 3,
    };
    // One green envelope while the tree has a post you haven't read
    final tree = math.min(unreadTreePosts(treeId), 1);
    final notes = level(unreadNotes(treeId));
    final personal = math.min(
      level(newWallCount(treeId)),
      3 - tree - (notes > 0 ? 1 : 0),
    );
    return (
      notes: math.min(notes, 3 - personal - tree),
      personal: personal,
      tree: tree,
    );
  }

  /// Clears the wall's local badge. Nearby alerts have their own receipt.
  void markWallSeen(String treeId) {
    final newest = _newestWallId(treeId);
    if ((_wallSeenId[treeId] ?? 0) >= newest) return;
    _wallSeenId[treeId] = newest;
    notifyListeners();
  }

  /// You (its recipient) have read [p] (`POST /messages/<id>/read`): it is
  /// gone. Throws [ApiException] on failure.
  Future<void> readWallPost(WallPost p) async {
    requireAt(tree(p.treeId), 'read your message');
    final api = remote!.api;
    final token = api.token;
    await api.readMessage(p.backendId, at: userLocation);
    if (api.token != token) return;
    _wall[p.treeId]?.removeWhere((q) => q.backendId == p.backendId);
    notifyListeners();
    await checkAdoptedTreeMessages();
  }

  /// Checks a backend tree's wall for new messages: the whole wall the first
  /// time, afterwards only messages newer than the newest one we have
  /// (`GET /trees/<id>/messages?after_id=…`). Returns how many arrived.
  /// Throws [ApiException] on failure.
  Future<int> checkWall(String treeId) async {
    final t = tree(treeId);
    if (!hasRemoteWall(t)) return 0;
    final api = remote!.api;
    final token = api.token;
    if (!_wallLoaded.contains(treeId)) {
      final before = _newestWallId(treeId);
      await loadWall(treeId);
      if (api.token != token) return 0;
      return (_wall[treeId] ?? const [])
          .where((p) => p.backendId > before)
          .length;
    }
    final json = await api.treeMessages(
      t.backendId!,
      afterId: _newestWallId(treeId),
      at: userLocation,
    );
    if (api.token != token || json.isEmpty) return 0;
    final list = _wall.putIfAbsent(treeId, () => []);
    for (final m in json) {
      final post = WallPost.fromJson(treeId, m);
      if (!list.any((p) => p.backendId == post.backendId)) list.add(post);
    }
    notifyListeners();
    return json.length;
  }

  /// Backend trees you stand at right now (within [reachM]).
  List<RatschTree> get treesInReach => [
    if (usesRemote)
      for (final t in _remoteTrees.values)
        if (inReach(t)) t,
  ];

  /// Checks the walls of all trees you stand at for new messages (errors are
  /// ignored: offline, try again next time). Returns how many arrived.
  Future<int> checkNearbyWalls() async {
    var arrived = 0;
    for (final t in treesInReach) {
      try {
        arrived += await checkWall(t.id);
      } on ApiException {
        // offline: keep what we have
      }
    }
    return arrived;
  }

  Timer? _wallWatch;

  /// Polls the walls of the trees you stand at, and the unread messages on
  /// your adopted tree, every [interval] (see [checkNearbyWalls],
  /// [checkAdoptedTreeMessages]); [newWallCount] then shows what is new.
  /// Started by the app, not in tests.
  void watchNearbyWalls({Duration interval = const Duration(seconds: 15)}) {
    void check() {
      checkNearbyWalls();
      checkAdoptedTreeMessages(); // your own tree, wherever you are
    }

    _wallWatch?.cancel();
    _wallWatch = Timer.periodic(interval, (_) => check());
    check();
  }

  @override
  void dispose() {
    _wallWatch?.cancel();
    _walk?.cancel();
    super.dispose();
  }

  double distanceToM(RatschTree t) =>
      haversineM(userLocation.lat, userLocation.lon, t.lat, t.lon);

  /// A tree can only be opened from the map when you stand this close to it
  /// (same rule as the GPS check for gifts and care actions).
  static const reachM = proximityM;

  bool inReach(RatschTree t) => distanceToM(t) <= reachM;

  /// Real trees from the backend, loaded per visible map area. Null (or not
  /// logged in) → the map shows the mock trees instead.
  final DataTreeStore? remote;

  /// Backend trees converted to [RatschTree]s, by backend id.
  final Map<int, RatschTree> _remoteTrees = {};

  /// Whether the map shows backend trees (needs a login).
  bool get usesRemote => remote != null && remote!.api.token != null;

  /// The trees the map works with: loaded backend trees when logged in,
  /// otherwise the mock trees.
  List<RatschTree> get mapTrees =>
      usesRemote ? _remoteTrees.values.toList() : trees;

  /// Trees inside a lat/lon box (what the map shows).
  ///
  /// Logged in: `GET /trees?south=…&west=…&north=…&east=…`, fetched tile by
  /// tile as the map moves (safe to call from `build`, the store notifies once
  /// a tile arrives). Guest: filters the in-memory mock list.
  List<RatschTree> treesInBox({
    required double south,
    required double west,
    required double north,
    required double east,
  }) {
    if (!usesRemote) {
      return [
        for (final t in trees)
          if (t.lat >= south &&
              t.lat <= north &&
              t.lon >= west &&
              t.lon <= east)
            t,
      ];
    }
    remote!.request(south: south, west: west, north: north, east: east);
    return [
      for (final d in remote!.treesInBox(
        south: south,
        west: west,
        north: north,
        east: east,
      ))
        (_remoteTrees[d.id] ??= _fromData(d))..activity = d.activity,
    ];
  }

  /// Turns a measured backend tree into a map tree (and registers it, so
  /// [tree] and the profile screen work with its id).
  RatschTree _fromData(DataTree d) {
    final latin = d.type ?? 'unidentified';
    final t = RatschTree(
      id: 'T-${d.id}',
      name: _treeNames[d.id % _treeNames.length],
      species: _commonName(latin),
      latin: latin,
      lat: d.lat,
      lon: d.lon,
      district: nearestDistrict(d.lat, d.lon),
      // Rough rule of thumb for city trees: ~1 year per cm of trunk diameter.
      ageYears: d.dbhM == null ? 0 : (d.dbhM! * 100).round().clamp(5, 400),
      heightM: d.heightM?.round() ?? 0,
      communitySize: d.adopterCount,
      baseOrnaments: 0,
      thirsty: false,
      backendId: d.id,
      hasModel: d.hasModel,
      introduction: d.introduction,
      activity: d.activity,
    );
    _assignShops(t);
    _byId[t.id] = t;
    return t;
  }

  static const _treeNames = [
    'Vroni',
    'Sepp',
    'Resi',
    'Wastl',
    'Kathi',
    'Gustl',
    'Burgi',
    'Hias',
    'Loisl',
    'Zenzi',
    'Toni',
    'Leni',
    'Xaver',
    'Wiggerl',
    'Fanny',
    'Schorsch',
    'Moni',
    'Beni',
    'Rosl',
    'Ferdl',
    'Gretl',
    'Quirin',
    'Hanni',
    'Lorenz',
    'Traudl',
    'Maxl',
    'Afra',
    'Bartl',
    'Kreszenz',
    'Vinzenz',
    'Walburga',
    'Gori',
  ];

  static String _commonName(String latin) {
    const byGenus = {
      'Tilia': 'Linden',
      'Acer': 'Maple',
      'Platanus': 'Plane',
      'Robinia': 'Robinia',
      'Populus': 'Poplar',
      'Aesculus': 'Chestnut',
      'Corylus': 'Hazel',
      'Fraxinus': 'Ash',
      'Prunus': 'Cherry',
      'Carpinus': 'Hornbeam',
      'Quercus': 'Oak',
      'Fagus': 'Beech',
      'Betula': 'Birch',
      'Sorbus': 'Rowan',
      'Ulmus': 'Elm',
      'Pinus': 'Pine',
      'Gleditsia': 'Honey locust',
      'Ginkgo': 'Ginkgo',
      'Malus': 'Apple',
      'Pyrus': 'Pear',
      'Salix': 'Willow',
      'Alnus': 'Alder',
      'Celtis': 'Hackberry',
    };
    return byGenus[latin.split(' ').first] ?? 'Tree';
  }

  /// True while the phone's real GPS position drives [userLocation]
  /// (see `GpsTracker`). False = demo position (no permission, no signal,
  /// or the phone is outside the Munich map area).
  bool gpsLive = false;

  /// Accuracy of the last real GPS fix in metres.
  double? gpsAccuracyM;
  DateTime? gpsFixAt;

  /// Why real GPS is not used right now (null while [gpsLive]).
  String? gpsStatus = 'Waiting for GPS…';

  /// A real GPS fix from the phone. Fixes outside the map area (greater
  /// Munich) are ignored so the app keeps working with the demo position there.
  void updateGps(
    double lat,
    double lon, {
    double? accuracyM,
    DateTime? fixAt,
    bool cached = false,
  }) {
    final inside =
        lat >= regionSouth &&
        lat <= regionNorth &&
        lon >= regionWest &&
        lon <= regionEast;
    if (!inside) {
      if (gpsLive || gpsStatus != 'Outside the map area – demo position') {
        gpsLive = false;
        gpsStatus = 'Outside the map area – demo position';
        notifyListeners();
      }
      return;
    }
    _lastGps = LatLon(lat, lon);
    gpsAccuracyM = accuracyM;
    gpsFixAt = cached ? null : fixAt ?? now;
    if (demoOverride) return; // a debug teleport holds the position
    gpsLive = true;
    gpsStatus = null;
    moveUser(LatLon(lat, lon));
  }

  /// True after a debug long-press on the map: GPS fixes are ignored until
  /// [resumeGps] (the "back to you" button).
  bool demoOverride = false;
  LatLon? _lastGps;

  /// Asks the phone for a fresh fix, retrying permission and location
  /// services if GPS isn't running (set by `GpsTracker`).
  Future<void> Function()? requestGps;

  /// Gets a fresh fix without prompting for permission.
  Future<void> Function()? refreshGps;

  /// Take the position over for debugging, even while real GPS is live.
  void startDemoPosition() {
    if (demoOverride) return;
    demoOverride = true;
    gpsLive = false;
    gpsStatus = 'Debug position – tap "back to you" for GPS';
    notifyListeners();
  }

  /// Hand the position back to the real GPS and ask for a fresh fix.
  Future<void> resumeGps() async {
    _stopWalking();
    if (demoOverride) {
      demoOverride = false;
      final last = _lastGps;
      if (last != null) {
        updateGps(last.lat, last.lon, accuracyM: gpsAccuracyM, cached: true);
      } else {
        gpsStatus = 'Waiting for GPS…';
        notifyListeners();
      }
    }
    await requestGps?.call();
  }

  void setGpsUnavailable(String reason) {
    gpsLive = false;
    gpsStatus = reason;
    notifyListeners();
  }

  /// Moves the user. Real GPS updates ([updateGps]) and the debug
  /// teleport both go through this.
  Timer? _walk;
  Completer<void>? _walked;

  /// True while [walkTo] moves your position.
  bool get walking => _walk != null;

  /// Debug: moves your position smoothly to [target] (the map's long-press,
  /// a tree's "Walk there"), taking longer for longer ways. Like a teleport
  /// it holds against the GPS until [resumeGps]. A new walk replaces the one
  /// under way. Completes on arrival (or when replaced).
  Future<void> walkTo(LatLon target) {
    _stopWalking();
    startDemoPosition();
    final from = userLocation;
    final metres = haversineM(from.lat, from.lon, target.lat, target.lon);
    const frame = Duration(milliseconds: 16);
    // 0.6 s across the street … 2.5 s across town
    final ms = (600 + metres * 1.5).clamp(600, 2500);
    final frames = math.max(1, (ms / frame.inMilliseconds).round());
    final done = _walked = Completer<void>();
    var i = 0;
    _walk = Timer.periodic(frame, (timer) {
      i++;
      final t = Curves.easeInOut.transform(i / frames);
      moveUser(
        LatLon(
          from.lat + (target.lat - from.lat) * t,
          from.lon + (target.lon - from.lon) * t,
        ),
      );
      if (i >= frames) _stopWalking();
    });
    notifyListeners();
    return done.future;
  }

  void _stopWalking() {
    _walk?.cancel();
    _walk = null;
    final done = _walked;
    _walked = null;
    if (done != null && !done.isCompleted) done.complete();
  }

  /// Debug: walks you to [t], stopping a few metres in front of it.
  Future<void> walkToTree(RatschTree t) => walkTo(offsetM(t.lat, t.lon, 0, -6));

  void moveUser(LatLon p) {
    final before = _wallWatch == null ? null : treesInReach.toSet();
    userLocation = LatLon(
      p.lat.clamp(regionSouth, regionNorth),
      p.lon.clamp(regionWest, regionEast),
    );
    notifyListeners();
    // Just arrived at a tree: check its wall right away, not at the next poll.
    if (before != null && !before.containsAll(treesInReach)) {
      checkNearbyWalls();
    }
  }

  RatschTree? get adoptedTree =>
      adoptedTreeId == null ? null : _byId[adoptedTreeId!];

  /// Your counts from the backend (`GET /me/stats`), null until loaded.
  UserStats? _remoteStats;
  bool _statsLoading = false;

  /// What you have contributed, for the profile card.
  ///
  /// Logged in: `GET /me/stats`, fetched once and again after you give or
  /// post (safe to call from `build`, the store notifies when it arrives;
  /// null while loading). Guest: counted from the gifts and posts in memory.
  UserStats? get myStats {
    if (!usesRemote) {
      final gifts = _gifts.where((g) => g.author == me).toList();
      return UserStats(
        giftsGiven: gifts.length,
        careActions: gifts.where((g) => g.isCare).length,
        // Guests have no wall: messages need a login.
        wallPosts: 0,
      );
    }
    if (_remoteStats == null) _loadStats();
    return _remoteStats;
  }

  /// Fetches your stats again (after giving, posting or deleting a post).
  void _refreshStats() {
    if (usesRemote) _loadStats();
  }

  Future<void> _loadStats() async {
    if (_statsLoading) return;
    _statsLoading = true;
    final epoch = _userEpoch;
    try {
      final json = await remote!.api.myStats();
      if (epoch != _userEpoch) return; // asked again for the new user
      _remoteStats = UserStats(
        giftsGiven: json['gifts_given'] as int? ?? 0,
        careActions: json['care_actions'] as int? ?? 0,
        wallPosts: json['wall_posts'] as int? ?? 0,
      );
      notifyListeners();
    } on ApiException {
      // offline: keep what we have
    } finally {
      _statsLoading = false;
    }
  }

  /// Forget the backend stats (another user logged in).
  void clearStats() {
    _remoteStats = null;
  }

  /// Time left until this person may take the next hanging gift. A code that
  /// ran out unredeemed doesn't count (the gift went back on the tree).
  Duration? get claimCooldownLeft {
    final last = lastClaimAt;
    if (last == null || (myLastClaim?.isExpired(now) ?? false)) return null;
    final left = last.add(claimCooldown).difference(now);
    return left.isNegative ? null : left;
  }

  Claim? findClaim(String code) {
    final normalized = normalizeCode(code);
    for (final g in _gifts) {
      final c = g.claim;
      if (c != null &&
          c.code.isNotEmpty &&
          normalizeCode(c.code) == normalized) {
        return c;
      }
    }
    return null;
  }

  /// Thing gifts linked to a shop within the last 7 days.
  List<Gift> weekGiftsForShop(String shopId) {
    final since = now.subtract(const Duration(days: 7));
    return _gifts
        .where((g) => g.shopId == shopId && g.createdAt.isAfter(since))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  /// One person, one tree: you have to [leave] your tree before adopting
  /// another one.
  ///
  /// Logged in, backend trees are adopted with `POST /trees/<id>/adopt`.
  /// Throws [StateError] if you already adopted another tree and
  /// [ApiException] if the request fails.
  Future<void> adopt(String treeId) async {
    if (adoptedTreeId == treeId) return;
    if (adoptedTreeId != null) {
      throw StateError(
        'Leave ${adoptedTree!.name} before adopting another tree',
      );
    }
    final t = tree(treeId);
    if (usesRemote && t.backendId != null) {
      final json = await remote!.api.adoptTree(t.backendId!);
      t.communitySize = json['adopter_count'] as int? ?? t.communitySize + 1;
    } else {
      t.communitySize++;
    }
    adoptedTreeId = treeId;
    refreshCommunity(t);
    notifyListeners();
    checkAdoptedTreeMessages();
  }

  /// Leaves your adopted tree, so you can adopt another one
  /// (`DELETE /trees/<id>/adopt` for backend trees when logged in).
  Future<void> leave() async {
    final old = adoptedTree;
    if (old == null) return;
    if (usesRemote && old.backendId != null) {
      await remote!.api.unadoptTree(old.backendId!);
    }
    old.communitySize = math.max(0, old.communitySize - 1);
    adoptedTreeId = null;
    _unreadOnBackend.remove(old.id);
    _unreadPersonal.remove(old.id);
    refreshCommunity(old);
    notifyListeners();
  }

  /// Takes over the adoption saved on the backend (`adopted_tree_id` of
  /// `GET /auth/me`) after logging in, loading that tree if needed.
  Future<void> syncAdoption(int? backendId) async {
    if (backendId == null) {
      if (adoptedTreeId != null) {
        adoptedTreeId = null;
        notifyListeners();
      }
      return;
    }
    final t = await _remoteTree(backendId);
    if (t == null) return;
    adoptedTreeId = t.id;
    notifyListeners();
    checkAdoptedTreeMessages(); // right away, not only at the next poll
  }

  /// Gives [tier] to [treeId]. Backend trees (logged in) store the gift with
  /// `POST /trees/<id>/gifts`, so hung things can be taken from any phone.
  /// Throws [StateError] if the gift is not possible and [ApiException] if
  /// the backend refuses.
  Future<Gift> give({
    required String treeId,
    required GiftTier tier,
    required String note,
    bool anonymous = false,
    ThingItem? item,
    String? shopId,
    CareAction? care,
    ReportType? report,
    bool hasPhoto = false,
    bool pinned = false,
  }) async {
    final t = tree(treeId);
    if (tier == GiftTier.thing && !t.hasPartner) {
      throw StateError('${t.name} has no partner shop yet');
    }
    requireAt(t, 'hang something on it');
    if (hasRemoteGifts(t)) {
      final json = await remote!.api.createGift(t.backendId!, {
        'tier': tier.name,
        'note': note.trim(),
        'anonymous': anonymous,
        if (tier == GiftTier.words) 'pinned': pinned,
        if (tier == GiftTier.thing) ...{'item': item?.name, 'shop_id': shopId},
        if (tier == GiftTier.time) ...{
          'care': care?.name,
          'report': report?.name,
          'has_photo': hasPhoto,
        },
      }, at: userLocation);
      final gift = Gift.fromJson(json, treeId: treeId, me: me);
      if (gift == null) throw StateError('Unexpected gift from the server');
      _putRemote(gift);
      if (care == CareAction.water) t.thirsty = false;
      _refreshStats();
      notifyListeners();
      return gift;
    }
    final gift = Gift(
      id: 'g${++_giftSeq}',
      treeId: treeId,
      tier: tier,
      author: anonymous ? 'Anonymous' : me,
      note: note.trim(),
      createdAt: now,
      item: item,
      shopId: shopId,
      care: care,
      report: report,
      hasPhoto: hasPhoto,
      mine: true,
      pinned: tier == GiftTier.words && pinned,
    );
    _gifts.add(gift);
    if (care == CareAction.water) t.thirsty = false;
    notifyListeners();
    return gift;
  }

  /// Takes a hanging gift: 1 per person per week, code valid for 30 minutes.
  ///
  /// Backend gifts: `POST /gifts/<id>/claim` (the server enforces both
  /// rules). Throws [StateError] if the gift cannot be taken and
  /// [ApiException] if the backend refuses.
  Future<Claim> take(String giftId) async {
    if (claimCooldownLeft != null) {
      throw StateError('Only one hanging gift per week');
    }
    final gift = _gifts.firstWhere((g) => g.id == giftId);
    if (!_hangs(gift)) throw StateError('This gift was already taken');
    if (!canTakeFrom(gift.treeId)) {
      throw StateError('Only people who adopted this tree can take its gifts');
    }
    requireAt(tree(gift.treeId), 'take its gifts');
    if (!gift.isHanging) throw StateError('This gift was already taken');
    final Claim claim;
    if (gift.backendId != null) {
      final Map<String, dynamic> json;
      try {
        json = await remote!.api.claimGift(gift.backendId!, at: userLocation);
      } on ApiException catch (e) {
        // Someone was faster: show what is still hanging.
        if (e.statusCode == 409) {
          await loadGifts(gift.treeId).catchError((Object _) {});
        }
        rethrow;
      }
      final g = Gift.fromJson(
        json['gift'] as Map<String, dynamic>,
        treeId: gift.treeId,
        me: me,
      );
      if (g == null) throw StateError('Unexpected gift from the server');
      claim = Claim.fromJson(json, g);
      g.claim = claim;
      _putRemote(g);
    } else {
      claim = Claim(code: _newCode(), gift: gift, createdAt: now);
      gift.claim = claim;
    }
    lastClaimAt = claim.createdAt;
    myLastClaim = claim;
    notifyListeners();
    return claim;
  }

  /// Takes over the gift you last took on the backend (`GET /me/claims`)
  /// after logging in, so the weekly limit and your code survive a restart.
  /// The backend decides: without a claim there, none is kept here.
  Future<void> syncClaims() async {
    if (!usesRemote) return;
    final epoch = _userEpoch;
    final json = await remote!.api.myClaims();
    final g = json.isEmpty
        ? null
        : await _remoteGift(json.first['gift'] as Map<String, dynamic>);
    if (epoch != _userEpoch) return; // for the user before
    if (g == null) {
      lastClaimAt = null;
      myLastClaim = null;
    } else {
      final claim = Claim.fromJson(json.first, g);
      g.claim = claim;
      _putRemote(g);
      lastClaimAt = claim.createdAt;
      myLastClaim = claim;
    }
    notifyListeners();
  }

  /// Checks whether the shop has redeemed your backend [claim] yet (the shop
  /// may use another phone). Throws [ApiException] on failure.
  Future<void> refreshClaim(Claim claim) async {
    if (!usesRemote || claim.gift.backendId == null || claim.redeemed) return;
    for (final c in await remote!.api.myClaims()) {
      if (c['code'] == claim.code && c['redeemed_at'] != null) {
        claim.redeemedAt = DateTime.parse(c['redeemed_at'] as String);
        notifyListeners();
      }
    }
  }

  /// Loads the things hung at [shopId] this week (`GET /shops/<id>/gifts`)
  /// for the merchant view. Does nothing when not logged in. Throws
  /// [ApiException] on failure.
  Future<void> loadShopGifts(String shopId) async {
    if (!usesRemote) return;
    final json = await remote!.api.shopGifts(shopId);
    for (final j in json) {
      final g = await _remoteGift(j);
      if (g != null) _putRemote(g);
    }
    notifyListeners();
  }

  /// Merchant side: mark a code as redeemed at [shopId].
  ///
  /// Codes of mock gifts are checked here; all others with
  /// `POST /claims/redeem` when logged in. Throws [ApiException] if the
  /// backend cannot be reached.
  Future<(RedeemStatus, Claim?)> redeem(String code, String shopId) async {
    final local = findClaim(code);
    if (local != null && local.gift.backendId == null) {
      return _redeemLocal(local, shopId);
    }
    if (!usesRemote) return (RedeemStatus.unknown, null);
    final json = await remote!.api.redeemCode(code, shopId);
    final status = switch (json['status']) {
      'ok' => RedeemStatus.ok,
      'wrong_shop' => RedeemStatus.wrongShop,
      'already_redeemed' => RedeemStatus.alreadyRedeemed,
      'expired' => RedeemStatus.expired,
      _ => RedeemStatus.unknown,
    };
    final c = json['claim'] as Map<String, dynamic>?;
    final g = c == null
        ? null
        : await _remoteGift(c['gift'] as Map<String, dynamic>);
    if (c == null || g == null) return (status, null);
    final claim = Claim.fromJson(c, g);
    g.claim = claim;
    // A ticket open on this phone shows "Redeemed" right away.
    for (final old in [local, myLastClaim]) {
      if (old != null && old.code == claim.code) {
        old.redeemedAt = claim.redeemedAt;
      }
    }
    _putRemote(g);
    notifyListeners();
    return (status, claim);
  }

  (RedeemStatus, Claim?) _redeemLocal(Claim claim, String shopId) {
    if (claim.gift.shopId != shopId) return (RedeemStatus.wrongShop, claim);
    if (claim.redeemed) return (RedeemStatus.alreadyRedeemed, claim);
    if (claim.isExpired(now)) return (RedeemStatus.expired, claim);
    claim.redeemedAt = now;
    notifyListeners();
    return (RedeemStatus.ok, claim);
  }

  /// Peer validation of a care photo.
  void review(Gift gift, {required bool confirm}) {
    if (gift.reviewedByMe) return;
    gift.reviewedByMe = true;
    if (confirm) {
      gift.confirmations++;
    } else {
      gift.flags++;
    }
    notifyListeners();
  }

  void toggleJoin(Gathering g) {
    g.joined = !g.joined;
    g.going += g.joined ? 1 : -1;
    notifyListeners();
  }

  void addGathering(String treeId, Gathering g) {
    g.joined = true;
    g.going = math.max(g.going, 1);
    _gatherings.putIfAbsent(treeId, () => []).insert(0, g);
    notifyListeners();
  }

  /// Leaves a message at [treeId] for [recipientId], another adopter of the
  /// tree (`POST /trees/<id>/messages`); it is gone once they read it.
  /// Throws [StateError] if you haven't adopted the tree or it has no wall,
  /// [ApiException] if the backend refuses.
  Future<WallPost> postToWall(
    String treeId,
    String text, {
    required int recipientId,
  }) async {
    final t = tree(treeId);
    if (!canPostOnWall(t)) {
      throw StateError('Adopt ${t.name} to leave messages at it');
    }
    if (!hasRemoteWall(t)) {
      throw StateError('Log in to leave messages at ${t.name}');
    }
    requireAt(t, 'leave a message');
    final api = remote!.api;
    final token = api.token;
    final json = await api.postTreeMessage(
      t.backendId!,
      text.trim(),
      recipientId: recipientId,
      at: userLocation,
    );
    final post = WallPost.fromJson(treeId, json);
    if (api.token != token) return post;
    final allSeen = newWallCount(treeId) == 0;
    final list = _wall.putIfAbsent(treeId, () => []);
    // A poll may have fetched it already.
    list.removeWhere((p) => p.backendId == post.backendId);
    list.add(post);
    // Your own message is not "new" for you.
    if (allSeen) _wallSeenId[treeId] = _newestWallId(treeId);
    _refreshStats();
    notifyListeners();
    return post;
  }

  /// Deletes a message you left (`DELETE /messages/<id>`; admins may delete
  /// any). Throws [ApiException] on failure.
  Future<void> deleteWallPost(WallPost p) async {
    final api = remote!.api;
    final token = api.token;
    await api.deleteMessage(p.backendId);
    if (api.token != token) return;
    _wall[p.treeId]?.removeWhere((post) => post.backendId == p.backendId);
    _refreshStats();
    notifyListeners();
    await checkAdoptedTreeMessages();
  }

  /// Demo helper: lets the second phone take another gift. With the backend
  /// it also lifts the server-side limit. Throws [ApiException] on failure.
  Future<void> resetWeeklyLimit() async {
    if (usesRemote) await remote!.api.resetWeeklyLimit();
    lastClaimAt = null;
    notifyListeners();
  }

  static String normalizeCode(String code) => code
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9]'), '')
      .replaceFirst(RegExp(r'^RB'), '');

  String _newCode() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    while (true) {
      final s = List.generate(
        6,
        (_) => alphabet[_rnd.nextInt(alphabet.length)],
      ).join();
      final code = 'RB-${s.substring(0, 3)}-${s.substring(3)}';
      if (findClaim(code) == null) return code;
    }
  }

  // ---------------------------------------------------------------------------
  // City dashboard
  // ---------------------------------------------------------------------------

  List<Gift> get giftsThisWeek {
    final since = now.subtract(const Duration(days: 7));
    return _gifts.where((g) => g.createdAt.isAfter(since)).toList();
  }

  /// Gifts per district this week: mock history + live gifts.
  Map<String, int> giftsByDistrict() {
    final result = <String, int>{for (final d in districts) d.name: 0};
    for (final t in trees) {
      result[t.district] =
          result[t.district]! + (t.baseOrnaments * 0.35).round();
    }
    for (final g in giftsThisWeek) {
      final d = tree(g.treeId).district;
      result[d] = result[d]! + 1;
    }
    return result;
  }

  Map<ReportType, int> reportsByType() {
    final result = {for (final r in ReportType.values) r: 0};
    // Mock history from the rest of the city.
    const history = {
      ReportType.fullBin: 214,
      ReportType.noise: 61,
      ReportType.crowding: 38,
      ReportType.damage: 97,
    };
    history.forEach((k, v) => result[k] = v);
    for (final g in _gifts) {
      if (g.report != null) result[g.report!] = result[g.report!]! + 1;
    }
    return result;
  }

  int get treesWithoutPartner => trees.where((t) => !t.hasPartner).length;
  int get activeCommunities => trees.where((t) => ornaments(t) >= 5).length;
  int get litTrees => trees.where(isLit).length;
  int get notesCount =>
      _gifts.where((g) => g.note.isNotEmpty).length + 1843; // + mock history

  /// Share of hanging gifts that were redeemed (mock history + live).
  double get redeemedShare {
    final things = _gifts.where((g) => g.tier == GiftTier.thing).toList();
    final redeemed = things.where((g) => g.claim?.redeemed ?? false).length;
    return (redeemed + 412) / (things.length + 517);
  }

  // ---------------------------------------------------------------------------
  // Mock data
  // ---------------------------------------------------------------------------

  void _seed() {
    final rnd = math.Random(7);
    final positions = selectRatschTrees();

    const species = [
      ('Linden', 'Tilia cordata'),
      ('Chestnut', 'Aesculus hippocastanum'),
      ('Plane', 'Platanus × hispanica'),
      ('Maple', 'Acer platanoides'),
      ('Oak', 'Quercus robur'),
      ('Beech', 'Fagus sylvatica'),
      ('Ash', 'Fraxinus excelsior'),
      ('Hornbeam', 'Carpinus betulus'),
    ];
    const names = [
      'Vroni',
      'Sepp',
      'Resi',
      'Wastl',
      'Kathi',
      'Gustl',
      'Burgi',
      'Hias',
      'Loisl',
      'Zenzi',
      'Toni',
      'Leni',
      'Xaver',
      'Wiggerl',
      'Fanny',
      'Schorsch',
      'Moni',
      'Beni',
      'Rosl',
      'Ferdl',
      'Gretl',
      'Quirin',
      'Hanni',
      'Lorenz',
      'Traudl',
      'Maxl',
      'Afra',
      'Bartl',
      'Kreszenz',
      'Vinzenz',
      'Walburga',
      'Gori',
    ];

    trees = [];
    for (var i = 0; i < positions.length; i++) {
      final p = positions[i];
      final (sp, latin) = species[rnd.nextInt(species.length)];
      final roll = rnd.nextDouble();
      final base = roll < 0.58
          ? 0
          : roll < 0.84
          ? 1 + rnd.nextInt(4)
          : roll < 0.97
          ? 5 + rnd.nextInt(7)
          : 12 + rnd.nextInt(10);
      final t = RatschTree(
        id: 'RB-${(i + 1).toString().padLeft(4, '0')}',
        name: names[rnd.nextInt(names.length)],
        species: sp,
        latin: latin,
        lat: p.lat,
        lon: p.lon,
        district: nearestDistrict(p.lat, p.lon),
        ageYears: 40 + rnd.nextInt(140),
        heightM: 10 + rnd.nextInt(22),
        communitySize: base * 2 + rnd.nextInt(7),
        baseOrnaments: base,
        thirsty: rnd.nextDouble() < 0.3,
      );
      trees.add(t);
      _byId[t.id] = t;
    }

    RatschTree pilot(
      double lat,
      double lon, {
      required String name,
      required String species,
      required String latin,
      required int age,
      required int height,
      required int community,
      required int base,
      required bool thirsty,
      required String place,
      required String story,
    }) {
      var best = trees.first;
      var bestD = double.infinity;
      for (final t in trees) {
        final d = haversineM(lat, lon, t.lat, t.lon);
        if (d < bestD) {
          bestD = d;
          best = t;
        }
      }
      best
        ..name = name
        ..species = species
        ..latin = latin
        ..ageYears = age
        ..heightM = height
        ..communitySize = community
        ..baseOrnaments = base
        ..thirsty = thirsty
        ..place = place
        ..story = story;
      return best;
    }

    demoTree = pilot(
      48.1497,
      11.5695,
      name: 'Stina',
      species: 'Beech',
      latin: 'Fagus sylvatica',
      age: 120,
      height: 18,
      community: 23,
      base: 0,
      thirsty: true,
      place: 'Maxvorstadt, near the Pinakotheken',
      story:
          'Planted around 1904. She survived two wars, one lightning '
          'strike and countless student summers. Neighbours meet on the '
          'bench beneath her.',
    );
    final ottilie = pilot(
      48.1532,
      11.5795,
      name: 'Ottilie',
      species: 'Oak',
      latin: 'Quercus robur',
      age: 210,
      height: 24,
      community: 14,
      base: 6,
      thirsty: false,
      place: 'Maxvorstadt, Amalienstraße',
      story:
          'The oldest oak in the quarter. Kids have climbed her lowest '
          'branch for generations — the bark there is polished smooth.',
    );
    final mia = pilot(
      48.1462,
      11.5622,
      name: 'Mia',
      species: 'Maple',
      latin: 'Acer platanoides',
      age: 65,
      height: 14,
      community: 31,
      base: 14,
      thirsty: false,
      place: 'Maxvorstadt, Königsplatz',
      story:
          'Turns the whole square orange in October. Fully decorated and '
          'home to a Friday guitar circle.',
    );
    final luis = pilot(
      48.1558,
      11.5640,
      name: 'Luis',
      species: 'Linden',
      latin: 'Tilia cordata',
      age: 90,
      height: 20,
      community: 9,
      base: 2,
      thirsty: true,
      place: 'Maxvorstadt, Josephsplatz',
      story:
          'Smells of honey in June. Bees love him, and so do the people '
          'napping in his shade.',
    );
    final korbinian = pilot(
      48.1150,
      11.5450,
      name: 'Korbinian',
      species: 'Chestnut',
      latin: 'Aesculus hippocastanum',
      age: 75,
      height: 19,
      community: 6,
      base: 3,
      thirsty: false,
      place: 'Sendling, Gotzinger Platz',
      story:
          'Showers the square with conkers every autumn. Still looking for '
          'a bakery or kiosk to partner with.',
    );

    // A few metres from tree 546, so it is in reach right away.
    userLocation = offsetM(startTreeLocation.lat, startTreeLocation.lon, 3, -4);

    _seedShops([demoTree, ottilie, mia, luis]);
    for (final t in trees) {
      for (final s in shops) {
        if (haversineM(t.lat, t.lon, s.lat, s.lon) <= partnerRadiusM) {
          t.shopIds.add(s.id);
        }
      }
      t.shopIds.sort(
        (a, b) => haversineM(
          t.lat,
          t.lon,
          shop(a).lat,
          shop(a).lon,
        ).compareTo(haversineM(t.lat, t.lon, shop(b).lat, shop(b).lon)),
      );
    }
    assert(korbinian.shopIds.isEmpty);

    _seedGifts(demoTree, ottilie, mia, luis, korbinian);

    selectionFunnel = [
      const SelectionStep(
        'All mapped trees',
        'OpenStreetMap + city register',
        186420,
      ),
      const SelectionStep(
        'On public ground',
        'Streets, squares, city parks',
        121935,
      ),
      const SelectionStep(
        'Enough open space',
        'Not on a road edge or narrow pavement',
        48210,
      ),
      const SelectionStep('Large, healthy, older', 'Better "character"', 19874),
      SelectionStep(
        '≥300 m apart',
        'One every ~5 minutes\' walk',
        trees.length,
      ),
    ];
  }

  void _seedShops(List<RatschTree> anchors) {
    final [stina, ottilie, mia, luis] = anchors;
    const center = LatLon(48.1500, 11.5700);
    const streets = [
      'Theresienstr.',
      'Amalienstr.',
      'Schellingstr.',
      'Barer Str.',
      'Gabelsbergerstr.',
      'Augustenstr.',
      'Türkenstr.',
      'Arcisstr.',
    ];
    const kindItems = {
      ShopKind.bakery: [ThingItem.brezn, ThingItem.coffee],
      ShopKind.cafe: [ThingItem.coffee, ThingItem.water, ThingItem.brezn],
      ShopKind.kiosk: [ThingItem.water, ThingItem.beer, ThingItem.brezn],
    };

    PartnerShop make(int i, String name, ShopKind kind, LatLon p) =>
        PartnerShop(
          id: 's${i + 1}',
          name: name,
          kind: kind,
          address: '${streets[i % streets.length]} ${12 + i * 3}, Maxvorstadt',
          lat: p.lat,
          lon: p.lon,
          items: kindItems[kind]!,
        );

    final anchored = [
      (
        'Bäckerei Brezenglück',
        ShopKind.bakery,
        offsetM(stina.lat, stina.lon, 90, 55),
      ),
      (
        'Café Kastanie',
        ShopKind.cafe,
        offsetM(ottilie.lat, ottilie.lon, -120, 40),
      ),
      (
        'Kiosk am Königsplatz',
        ShopKind.kiosk,
        offsetM(mia.lat, mia.lon, 60, -90),
      ),
      (
        'Backstube Sonnenschein',
        ShopKind.bakery,
        offsetM(luis.lat, luis.lon, 110, 10),
      ),
    ];
    const others = [
      ('Café Lindenblatt', ShopKind.cafe, -900.0, -600.0),
      ('Kiosk Zur Blauen Tür', ShopKind.kiosk, -500.0, 700.0),
      ('Bäckerei Hefezopf', ShopKind.bakery, 300.0, 900.0),
      ('Espressobar Laterne', ShopKind.cafe, 800.0, -400.0),
      ('Späti Maxvorstadt', ShopKind.kiosk, 1100.0, 300.0),
      ('Café Blätterteig', ShopKind.cafe, -1200.0, 200.0),
      ('Bäckerei Roggenkorn', ShopKind.bakery, 0.0, -900.0),
      ('Kiosk Uni-Eck', ShopKind.kiosk, 600.0, 650.0),
      ('Café Rabe', ShopKind.cafe, -300.0, -350.0),
      ('Bäckerei Mohnstriezel', ShopKind.bakery, 900.0, 1000.0),
      ('Kaffeerösterei Bohne', ShopKind.cafe, -800.0, -1000.0),
      ('Kiosk Glückskeks', ShopKind.kiosk, 1300.0, -900.0),
      ('Café Sternschnuppe', ShopKind.cafe, -1300.0, 900.0),
      ('Bäckerei Kornblume', ShopKind.bakery, 200.0, -1300.0),
      ('Kiosk am Park', ShopKind.kiosk, -200.0, 1300.0),
      ('Café Wolke', ShopKind.cafe, 1400.0, 0.0),
    ];

    shops = [
      for (var i = 0; i < anchored.length; i++)
        make(i, anchored[i].$1, anchored[i].$2, anchored[i].$3),
      for (var i = 0; i < others.length; i++)
        make(
          anchored.length + i,
          others[i].$1,
          others[i].$2,
          offsetM(center.lat, center.lon, others[i].$3, others[i].$4),
        ),
    ];
    for (final s in shops) {
      _shopById[s.id] = s;
    }
  }

  void _seedGifts(
    RatschTree stina,
    RatschTree ottilie,
    RatschTree mia,
    RatschTree luis,
    RatschTree korbinian,
  ) {
    final t0 = now;
    Gift add(
      RatschTree t,
      GiftTier tier,
      String author,
      String note,
      Duration ago, {
      ThingItem? item,
      CareAction? care,
      ReportType? report,
      int confirmations = 0,
      bool redeemed = false,
    }) {
      final g = Gift(
        id: 'g${++_giftSeq}',
        treeId: t.id,
        tier: tier,
        author: author,
        note: note,
        createdAt: t0.subtract(ago),
        item: item,
        shopId: item == null ? null : t.shopIds.first,
        care: care,
        report: report,
        hasPhoto: care != null,
      )..confirmations = confirmations;
      if (redeemed) {
        final at = g.createdAt.add(const Duration(hours: 20));
        g.claim = Claim(code: _newCode(), gift: g, createdAt: at)
          ..redeemedAt = at.add(const Duration(minutes: 9));
      }
      _gifts.add(g);
      return g;
    }

    // Stina: 11 ornaments, one short of lighting up (the demo moment).
    add(
      stina,
      GiftTier.thing,
      'Marta',
      'For whoever needs a warm Brezn today. Servus!',
      const Duration(days: 2),
      item: ThingItem.brezn,
    );
    add(
      stina,
      GiftTier.thing,
      'Anonymous',
      "Coffee's on me. Look up at the leaves for a minute.",
      const Duration(hours: 5),
      item: ThingItem.coffee,
    );
    add(
      stina,
      GiftTier.words,
      'Jonas',
      'Came for a run, stayed for an hour. Someone drew chalk hearts on the '
          'pavement — danke!',
      const Duration(minutes: 12),
    );
    add(
      stina,
      GiftTier.time,
      'Yuki',
      'Gave Stina 20 litres — she was thirsty.',
      const Duration(days: 1),
      care: CareAction.water,
      confirmations: 1,
    );
    add(
      stina,
      GiftTier.words,
      'Lena',
      'Sat here during the storm. A stranger shared an umbrella and we '
          'talked for an hour.',
      const Duration(days: 1, hours: 4),
    );
    add(
      stina,
      GiftTier.time,
      'Sepp',
      'Bin next to the bench is overflowing.',
      const Duration(days: 2, hours: 3),
      report: ReportType.fullBin,
    );
    add(
      stina,
      GiftTier.time,
      'Anjan',
      'Picked bottle caps and cigarette butts out of the pit.',
      const Duration(days: 3),
      care: CareAction.cleanPit,
      confirmations: 2,
    );
    add(
      stina,
      GiftTier.words,
      'Marta',
      "Left a sketch of Stina's roots in the little tin. Take one, leave one.",
      const Duration(days: 4),
    );
    add(
      stina,
      GiftTier.thing,
      'Sepp',
      "Guad'n! Enjoy it in the sun.",
      const Duration(days: 4, hours: 2),
      item: ThingItem.brezn,
      redeemed: true,
    );
    add(
      stina,
      GiftTier.words,
      'Anonymous',
      'Grüß Gott, neighbour.',
      const Duration(days: 5),
    );
    add(
      stina,
      GiftTier.thing,
      'Lena',
      'Stay hydrated, friend.',
      const Duration(days: 5, hours: 6),
      item: ThingItem.water,
      redeemed: true,
    );

    add(
      ottilie,
      GiftTier.thing,
      'Jonas',
      'A coffee for the next climber.',
      const Duration(hours: 9),
      item: ThingItem.coffee,
    );
    add(
      ottilie,
      GiftTier.words,
      'Kathi',
      'Found my first conker here. 30 years ago.',
      const Duration(days: 2),
    );
    add(
      mia,
      GiftTier.words,
      'Yuki',
      'Guitar circle was lovely — see you Friday!',
      const Duration(days: 1),
    );
    add(
      mia,
      GiftTier.thing,
      'Anonymous',
      'Prost, neighbour!',
      const Duration(hours: 30),
      item: ThingItem.beer,
    );
    add(
      luis,
      GiftTier.time,
      'Anjan',
      'Grass around Luis is full of glass.',
      const Duration(hours: 6),
      report: ReportType.damage,
    );
    add(
      korbinian,
      GiftTier.words,
      'Resi',
      'Dear bakery around the corner: Korbinian needs you!',
      const Duration(days: 3),
    );

    _gatherings[stina.id] = [
      Gathering(
        kind: GatheringKind.tea,
        title: 'Tea under Stina',
        when: 'Sunday · 16:00',
        host: 'Marta',
        going: 4,
      ),
    ];
    _gatherings[mia.id] = [
      Gathering(
        kind: GatheringKind.guitar,
        title: 'Friday guitar circle',
        when: 'Friday · 19:00',
        host: 'Yuki',
        going: 7,
      ),
      Gathering(
        kind: GatheringKind.yoga,
        title: 'Gentle morning yoga',
        when: 'Saturday · 09:00',
        host: 'Lena',
        going: 5,
      ),
    ];
  }
}

enum RedeemStatus { ok, unknown, wrongShop, alreadyRedeemed, expired }

/// Makes the store available to every screen and pushed route.
class RatschScope extends InheritedNotifier<RatschStore> {
  const RatschScope({
    super.key,
    required RatschStore store,
    required super.child,
  }) : super(notifier: store);

  static RatschStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RatschScope>()!.notifier!;

  /// Read without subscribing to changes (for callbacks).
  static RatschStore read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RatschScope>()!.notifier!;
}

String timeAgo(DateTime t, DateTime now) {
  final d = now.difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  if (d.inDays == 1) return 'yesterday';
  return '${d.inDays} days ago';
}

String formatDistance(double m) =>
    m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';

int walkMinutes(double m) => (m / 80).ceil().clamp(1, 999);
