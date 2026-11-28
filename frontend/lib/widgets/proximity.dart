import 'dart:async';

import 'package:flutter/material.dart';

import '../data/store.dart';
import '../theme.dart';
import 'common.dart';
import 'tree_illustration.dart';

/// GPS check: care actions and taking gifts only work within ~15 m.
///
/// Location is simulated (a short walk towards the tree). Replace the timer
/// with a real location stream (e.g. the `geolocator` package) later.
class ProximityGate extends StatefulWidget {
  const ProximityGate({
    super.key,
    required this.treeName,
    required this.onChanged,
    this.startDistanceM = 46,
  });

  final String treeName;
  final ValueChanged<bool> onChanged;
  final double startDistanceM;

  @override
  State<ProximityGate> createState() => _ProximityGateState();
}

class _ProximityGateState extends State<ProximityGate> {
  late double _distance = widget.startDistanceM;
  Timer? _walk;
  bool _reported = false;

  bool get _inside => _distance <= RatschStore.proximityM;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (RatschScope.read(context).simulateGps) {
        _walk = Timer.periodic(const Duration(milliseconds: 600), (t) {
          if (!mounted) return;
          _set((_distance - 5).clamp(6, 999).toDouble());
          if (_distance <= 6) t.cancel();
        });
      }
    });
  }

  void _set(double d) {
    setState(() => _distance = d);
    if (_inside != _reported) {
      _reported = _inside;
      widget.onChanged(_inside);
    }
  }

  @override
  void dispose() {
    _walk?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const radius = RatschStore.proximityM;
    final color = _inside ? RatschColors.forest : RatschColors.warn;
    return Panel(
      color: _inside ? RatschColors.mint : Colors.white,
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
                const Icon(Icons.park, color: RatschColors.forest, size: 22),
                Align(
                  alignment: Alignment(
                    0.0,
                    (_distance / widget.startDistanceM).clamp(0.15, 1.0),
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
                  _inside
                      ? "You're at ${widget.treeName}"
                      : 'Walk closer to ${widget.treeName}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
                Text(
                  'GPS: ${_distance.round()} m away · needs ≤ ${radius.round()} m',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: RatschColors.muted,
                  ),
                ),
                if (!_inside)
                  TextButton(
                    onPressed: () => _set(8),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      foregroundColor: RatschColors.forest,
                    ),
                    child: const Text("Demo: I'm under the tree"),
                  ),
              ],
            ),
          ),
          Icon(_inside ? Icons.gps_fixed : Icons.gps_not_fixed, color: color),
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
              background: const Color(0xDDFFFFFF),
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
        side: const BorderSide(color: RatschColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
