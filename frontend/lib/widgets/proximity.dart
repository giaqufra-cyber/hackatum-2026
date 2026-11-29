import 'package:flutter/material.dart';

import '../data/geo.dart';
import '../data/store.dart';
import '../theme.dart';
import 'common.dart';
import 'tree_illustration.dart';

/// GPS check: hanging something, reading notes and taking gifts only work
/// within [RatschStore.reachM] of the tree. Shows how far you are from
/// [treeLocation] (your position: the phone's GPS, or a debug walk from the
/// map or the tree's page) and reports when you get there.
class ProximityGate extends StatefulWidget {
  const ProximityGate({
    super.key,
    required this.treeName,
    required this.onChanged,
    this.treeLocation,
  });

  final String treeName;
  final ValueChanged<bool> onChanged;

  /// Where the tree stands.
  final LatLon? treeLocation;

  @override
  State<ProximityGate> createState() => _ProximityGateState();
}

class _ProximityGateState extends State<ProximityGate> {
  bool _reported = false;

  double _distance(RatschStore store) {
    final tree = widget.treeLocation;
    if (tree == null) return double.infinity;
    final u = store.userLocation;
    return haversineM(u.lat, u.lon, tree.lat, tree.lon);
  }

  /// Tells the parent when "inside" flips (after the frame, as it may
  /// change during build when a GPS fix arrives).
  void _report(bool inside) {
    if (inside == _reported) return;
    _reported = inside;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onChanged(inside);
    });
  }

  @override
  Widget build(BuildContext context) {
    const radius = RatschStore.reachM;
    final store = RatschScope.of(context);
    final distance = _distance(store);
    final inside = distance <= radius;
    _report(inside);
    final source = store.gpsLive
        ? 'GPS${store.gpsAccuracyM == null ? '' : ' ±${store.gpsAccuracyM!.round()} m'}'
        : 'Position';
    final color = inside ? RatschColors.forest : RatschColors.warn;
    return Panel(
      color: inside ? RatschColors.mint : RatschColors.card,
      child: Row(
        children: [
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: DashedCirclePainter(color: color),
                  ),
                ),
                Icon(Icons.park, color: RatschColors.forest, size: 22),
                Align(
                  alignment: Alignment(
                    0.0,
                    (distance / (radius * 1.3)).clamp(0.15, 1.0),
                  ),
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2F74C0),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  inside
                      ? "You're at ${widget.treeName}"
                      : 'Walk closer to ${widget.treeName}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
                Text(
                  distance.isFinite
                      ? '$source: ${formatDistance(distance)} away · needs ≤ ${radius.round()} m'
                      : 'Needs you within ${radius.round()} m',
                  style: TextStyle(fontSize: 11.5, color: RatschColors.muted),
                ),
              ],
            ),
          ),
          Icon(inside ? Icons.gps_fixed : Icons.gps_not_fixed, color: color),
        ],
      ),
    );
  }
}

/// In-app camera (mock). Gallery uploads are deliberately not offered.
class InAppCamera extends StatelessWidget {
  const InAppCamera({
    super.key,
    required this.taken,
    required this.onCapture,
    this.enabled = true,
  });

  final bool taken;
  final bool enabled;
  final VoidCallback onCapture;

  @override
  Widget build(BuildContext context) {
    if (taken) {
      return Stack(
        children: [
          const PhotoPlaceholder(
            colors: [Color(0xFF9FC8E8), Color(0xFF4E7A3A), Color(0xFF2B4A22)],
            icon: Icons.photo_camera,
            height: 120,
          ),
          Positioned(
            left: 8,
            bottom: 8,
            child: InfoChip(
              icon: Icons.verified,
              label:
                  'Taken in-app · ${TimeOfDay.now().format(context)} · GPS verified',
              background: RatschColors.card.withValues(alpha: 0.87),
            ),
          ),
          Positioned(
            right: 6,
            top: 6,
            child: CircleIconButton(
              icon: Icons.refresh,
              tooltip: 'Retake',
              onTap: onCapture,
            ),
          ),
        ],
      );
    }
    return OutlinedButton.icon(
      onPressed: enabled ? onCapture : null,
      icon: const Icon(Icons.photo_camera_outlined),
      label: Text(
        enabled ? 'Take a photo (in-app camera)' : 'Photo unlocks at the tree',
      ),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        foregroundColor: RatschColors.forest,
        side: BorderSide(color: RatschColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
