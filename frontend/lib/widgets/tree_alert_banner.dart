import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';

/// Delivers alerts while the app is open and GPS places you at your tree.
class TreeAlertBanner extends StatefulWidget {
  const TreeAlertBanner({
    super.key,
    required this.store,
    required this.onOpenTree,
  });

  final RatschStore store;
  final VoidCallback onOpenTree;

  @override
  State<TreeAlertBanner> createState() => _TreeAlertBannerState();
}

class _TreeAlertBannerState extends State<TreeAlertBanner> {
  static const _pollInterval = Duration(seconds: 5);
  static const _fixMaxAge = Duration(seconds: 45);

  late final AppLifecycleListener _lifecycle;
  late final Timer _timer;
  late bool _active;
  bool _routeVisible = false;
  bool _scheduled = false;
  bool _requesting = false;
  DateTime? _lastPoll;
  DateTime? _lastRefresh;
  String? _treeId;
  String? _token;
  final _alerts = <TreeAlert>[];
  final _confirmed = <(TreeAlertKind, int)>{};
  final _pending = <(TreeAlertKind, int)>{};

  RatschStore get _store => widget.store;
  bool get _visible => _active && _routeVisible;
  bool get _usingDemoPosition =>
      _store.demoOverride && _store.allowSimulatedAlerts;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _active = state == null || state == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _active = state == AppLifecycleState.resumed;
        if (_active) {
          _lastPoll = null;
          _scheduleCheck();
        }
      },
    );
    _store.addListener(_scheduleCheck);
    _timer = Timer.periodic(_pollInterval, (_) => _scheduleCheck());
    _scheduleCheck();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = ModalRoute.isCurrentOf(context) ?? true;
    if (visible && !_routeVisible) {
      _lastPoll = null;
      _scheduleCheck();
    }
    _routeVisible = visible;
  }

  void _scheduleCheck() {
    if (_scheduled) return;
    _scheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) unawaited(_check());
    });
    binding.ensureVisualUpdate();
  }

  Future<void> _check() async {
    final api = _store.remote?.api;
    final token = api?.token;
    final tree = _store.adoptedTree;
    if (token != _token || tree?.id != _treeId) {
      _token = token;
      _treeId = tree?.id;
      _lastPoll = null;
      _confirmed.clear();
      _pending.clear();
      if (_alerts.isNotEmpty) setState(_alerts.clear);
    }
    if (!_visible ||
        api == null ||
        token == null ||
        tree == null ||
        tree.backendId == null ||
        _requesting) {
      return;
    }
    _requesting = true;
    try {
      // The callback runs after this route has painted, including on resume.
      await _confirmVisible(api);
      if (!_visible ||
          !mounted ||
          api.token != token ||
          _store.adoptedTreeId != tree.id)
        return;
      await _poll(api, token, tree);
    } on ApiException {
      // An unavailable backend can be tried again at the next poll.
    } finally {
      _requesting = false;
      if (mounted && (api.token != token || _store.adoptedTreeId != tree.id)) {
        _scheduleCheck();
      }
    }
  }

  void _rememberVisible() {
    _pending.addAll(
      _alerts
          .map((alert) => alert.key)
          .where((key) => !_confirmed.contains(key)),
    );
  }

  void _dismiss() {
    _rememberVisible();
    _confirmed.clear();
    setState(_alerts.clear);
    _scheduleCheck();
  }

  Future<void> _confirmVisible(ApiClient api) async {
    _rememberVisible();
    if (_pending.isEmpty) return;
    final batch = _pending.take(20).toList();
    final token = api.token;
    final treeId = _store.adoptedTreeId;
    await api.markTreeAlertsSeen(batch);
    if (!mounted || api.token != token || _store.adoptedTreeId != treeId)
      return;
    _confirmed.addAll(batch);
    _pending.removeAll(batch);
    unawaited(_store.checkAdoptedTreeMessages());
  }

  Future<void> _poll(ApiClient api, String token, RatschTree tree) async {
    if (_store.demoOverride && !_usingDemoPosition) return;
    final now = _store.now;
    final accuracy = _store.gpsAccuracyM;
    final fix = _store.gpsFixAt;
    final fresh = fix != null && now.difference(fix).abs() <= _fixMaxAge;
    final accurate =
        accuracy != null &&
        accuracy.isFinite &&
        accuracy >= 0 &&
        accuracy <= RatschStore.reachM;
    if (!_usingDemoPosition &&
        (!_store.gpsLive || !fresh || (!accurate && _store.inReach(tree)))) {
      // Streams can stop emitting while stationary or after a location error.
      final lastRefresh = _lastRefresh;
      if (lastRefresh == null || now.difference(lastRefresh) >= _pollInterval) {
        _lastRefresh = now;
        unawaited(_store.refreshGps?.call());
      }
      _lastPoll = null;
      return;
    }
    if (!_store.inReach(tree)) {
      _lastPoll = null;
      return;
    }
    final lastPoll = _lastPoll;
    if (lastPoll != null && now.difference(lastPoll) < _pollInterval) return;
    _lastPoll = now;
    final position = _store.userLocation;
    final alerts = await api.nearbyTreeAlerts(
      tree.backendId!,
      position.lat,
      position.lon,
    );
    if (mounted &&
        _visible &&
        api.token == token &&
        _store.adoptedTreeId == tree.id &&
        (_usingDemoPosition || (_store.gpsLive && !_store.demoOverride)) &&
        _store.inReach(tree) &&
        alerts.isNotEmpty) {
      final unseen = alerts
          .where((alert) => !_pending.contains(alert.key))
          .toList();
      if (unseen.isEmpty) return;
      // A pending row returned after a successful receipt is a new alert.
      // SQLite can reuse an ID when the previous message is deleted.
      final keys = unseen.map((alert) => alert.key).toSet();
      _confirmed.removeAll(keys);
      setState(() {
        _alerts.removeWhere((alert) => keys.contains(alert.key));
        _alerts.addAll(unseen);
      });
      if (unseen.any((alert) => alert.kind == TreeAlertKind.community)) {
        unawaited(_store.loadGifts(tree.id).catchError((Object _) {}));
      }
      _scheduleCheck();
    }
  }

  @override
  void dispose() {
    _store.removeListener(_scheduleCheck);
    _timer.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_alerts.isEmpty) return const SizedBox.shrink();
    final single = _alerts.length == 1 ? _alerts.single : null;
    final kinds = _alerts.map((alert) => alert.kind).toSet();
    final personal = kinds.contains(TreeAlertKind.personal);
    final community = kinds.contains(TreeAlertKind.community);
    final summary = [
      if (personal) 'There’s a message just for you.',
      if (community) 'Kind words are hanging for the community.',
      if (kinds.contains(TreeAlertKind.adopter)) 'Your tree has new company.',
    ].join(' ');

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Material(
          elevation: 4,
          color: RatschColors.card,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: RatschColors.line),
            borderRadius: BorderRadius.circular(18),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () {
                    _dismiss();
                    widget.onOpenTree();
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: RatschColors.mint,
                          foregroundColor: RatschColors.forest,
                          child: Icon(
                            personal
                                ? Icons.mail_outline
                                : community
                                ? Icons.eco_outlined
                                : Icons.people_outline,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Semantics(
                            liveRegion: true,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  single?.title ??
                                      'A little news from your tree',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                Text(single?.body ?? summary),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Dismiss tree alerts',
                onPressed: _dismiss,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
