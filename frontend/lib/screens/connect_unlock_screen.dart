import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/map_mock.dart';

/// "Connect Unlock": walk towards a tree until you are inside its unlock
/// radius, then root & connect to unlock its wall and nearby visitors.
///
/// Distance is simulated for now (a short walk towards the tree); swap
/// [_startWalkSimulation] for a real location stream later.
class ConnectUnlockScreen extends StatefulWidget {
  const ConnectUnlockScreen({
    super.key,
    this.treeName = 'Stina',
    this.visitorsNearby = 8,
    this.unlockRadiusMeters = 25,
    this.gpsAccuracyMeters = 8,
    this.startDistanceMeters = 64,
    this.stopDistanceMeters = 18,
    this.simulateWalk = true,
    this.initiallyRooted = false,
    this.onRooted,
    this.onClose,
    this.onUnlocked,
    this.onSuggestTree,
  });

  /// Already rooted earlier (e.g. user came back to this tab).
  final bool initiallyRooted;
  final VoidCallback? onRooted;

  final String treeName;
  final int visitorsNearby;
  final double unlockRadiusMeters;
  final double gpsAccuracyMeters;
  final double startDistanceMeters;
  final double stopDistanceMeters;
  final bool simulateWalk;
  final VoidCallback? onClose;
  final VoidCallback? onUnlocked;
  final VoidCallback? onSuggestTree;

  @override
  State<ConnectUnlockScreen> createState() => _ConnectUnlockScreenState();
}

class _ConnectUnlockScreenState extends State<ConnectUnlockScreen> {
  late double _distance = widget.initiallyRooted
      ? widget.stopDistanceMeters
      : widget.startDistanceMeters;
  late bool _rooted = widget.initiallyRooted;
  Timer? _walk;

  bool get _withinRadius => _distance <= widget.unlockRadiusMeters;

  /// Progress of the three steps, with the walk filling the middle part.
  double get _progress {
    if (_rooted) return 1;
    final walked = ((widget.startDistanceMeters - _distance) /
            (widget.startDistanceMeters - widget.unlockRadiusMeters))
        .clamp(0.0, 1.0);
    // Step 1 (found) = 1/3, walking fills up to ~78%, rooting completes it.
    return 0.33 + walked * 0.45;
  }

  @override
  void initState() {
    super.initState();
    if (widget.simulateWalk && !_rooted) _startWalkSimulation();
  }

  void _startWalkSimulation() {
    _walk = Timer.periodic(const Duration(milliseconds: 700), (t) {
      if (!mounted) return;
      setState(() {
        _distance = (_distance - 4).clamp(widget.stopDistanceMeters, 9999);
      });
      if (_distance <= widget.stopDistanceMeters) t.cancel();
    });
  }

  @override
  void dispose() {
    _walk?.cancel();
    super.dispose();
  }

  void _root() {
    _walk?.cancel();
    setState(() => _rooted = true);
    widget.onRooted?.call();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final mapHeight = constraints.maxHeight * 0.46;
        return Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: mapHeight + 24,
              child: _MapSection(
                treeName: widget.treeName,
                distance: _distance,
                startDistance: widget.startDistanceMeters,
                unlockRadius: widget.unlockRadiusMeters,
                rooted: _rooted,
                onClose: widget.onClose,
              ),
            ),
            Positioned.fill(
              top: mapHeight,
              child: _UnlockSheet(
                treeName: widget.treeName,
                visitorsNearby: widget.visitorsNearby,
                unlockRadius: widget.unlockRadiusMeters,
                gpsAccuracy: widget.gpsAccuracyMeters,
                progress: _progress,
                withinRadius: _withinRadius,
                rooted: _rooted,
                onRoot: _root,
                onOpenWall: widget.onUnlocked,
                onSuggestTree: widget.onSuggestTree,
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Map
// ---------------------------------------------------------------------------

class _MapSection extends StatelessWidget {
  const _MapSection({
    required this.treeName,
    required this.distance,
    required this.startDistance,
    required this.unlockRadius,
    required this.rooted,
    this.onClose,
  });

  final String treeName;
  final double distance;
  final double startDistance;
  final double unlockRadius;
  final bool rooted;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final meters = '${distance.round()}m';
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final h = c.maxHeight;
        final tree = Offset(w * 0.40, h * 0.36);
        final start = Offset(w * 0.62, h * 0.86);
        final t = (distance / startDistance).clamp(0.0, 1.0);
        final user = Offset.lerp(tree, start, t)!;
        final radiusPx = (start - tree).distance * unlockRadius / startDistance;

        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            const Positioned.fill(child: CustomPaint(painter: MapMockPainter())),
            Positioned(
              left: w * 0.06,
              top: h * 0.2,
              child: const MapLabel('Englischer Garten', icon: Icons.place),
            ),
            Positioned(
              left: w * 0.62,
              top: h * 0.55,
              child: const MapLabel('Seehaus'),
            ),

            // Unlock radius around the tree.
            Positioned(
              left: tree.dx - radiusPx,
              top: tree.dy - radiusPx,
              width: radiusPx * 2,
              height: radiusPx * 2,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: WurzelColors.forest.withValues(alpha: 0.06),
                ),
                child: CustomPaint(
                  painter: DashedCirclePainter(
                    color: WurzelColors.forest.withValues(alpha: 0.55),
                  ),
                ),
              ),
            ),

            // Tree pin with a label above it.
            Positioned(
              left: tree.dx - 60,
              top: tree.dy - 44,
              width: 120,
              child: Column(
                children: [
                  _DarkPill(rooted ? 'Rooted!' : '$meters to go!'),
                  const SizedBox(height: 4),
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: WurzelColors.forest,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2.5),
                      boxShadow: const [
                        BoxShadow(color: Color(0x33000000), blurRadius: 6),
                      ],
                    ),
                    child: const Icon(Icons.park, size: 16, color: Colors.white),
                  ),
                ],
              ),
            ),

            // User location.
            AnimatedPositioned(
              duration: const Duration(milliseconds: 650),
              curve: Curves.easeOut,
              left: user.dx - 22,
              top: user.dy - 22,
              child: const _UserDot(),
            ),

            // Top controls.
            Positioned(
              top: MediaQuery.paddingOf(context).top + 10,
              left: 12,
              right: 12,
              child: Row(
                children: [
                  _RoundIconButton(icon: Icons.close, onTap: onClose),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: const [
                        BoxShadow(color: Color(0x1A000000), blurRadius: 6),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.park_outlined,
                            size: 14, color: WurzelColors.forest),
                        const SizedBox(width: 4),
                        Text(
                          '$meters to $treeName',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: WurzelColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Bottom: direction card + compass.
            Positioned(
              left: 12,
              right: 12,
              bottom: 36,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _DirectionCard(distance: meters, rooted: rooted),
                  const Spacer(),
                  const _CompassButton(),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _UserDot extends StatelessWidget {
  const _UserDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: WurzelColors.forest.withValues(alpha: 0.14),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: WurzelColors.forestDark,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4)],
        ),
      ),
    );
  }
}

class _DarkPill extends StatelessWidget {
  const _DarkPill(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: WurzelColors.forestDark,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({required this.icon, this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 2,
      shadowColor: const Color(0x33000000),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(icon, size: 18, color: WurzelColors.ink),
        ),
      ),
    );
  }
}

class _DirectionCard extends StatelessWidget {
  const _DirectionCard({required this.distance, required this.rooted});
  final String distance;
  final bool rooted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
      decoration: BoxDecoration(
        color: WurzelColors.forestDark,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Transform.rotate(
              angle: 0.785, // north-east
              child: const Icon(Icons.navigation, size: 16, color: Colors.white),
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                rooted ? 'Here' : distance,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
              Text(
                rooted ? 'You found it' : 'Head northeast',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.75),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CompassButton extends StatelessWidget {
  const _CompassButton();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 6)],
      ),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.explore_outlined, size: 18, color: WurzelColors.ink),
          Text(
            'N',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              color: WurzelColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom sheet
// ---------------------------------------------------------------------------

enum _StepState { done, active, pending }

class _UnlockSheet extends StatelessWidget {
  const _UnlockSheet({
    required this.treeName,
    required this.visitorsNearby,
    required this.unlockRadius,
    required this.gpsAccuracy,
    required this.progress,
    required this.withinRadius,
    required this.rooted,
    required this.onRoot,
    this.onOpenWall,
    this.onSuggestTree,
  });

  final String treeName;
  final int visitorsNearby;
  final double unlockRadius;
  final double gpsAccuracy;
  final double progress;
  final bool withinRadius;
  final bool rooted;
  final VoidCallback onRoot;
  final VoidCallback? onOpenWall;
  final VoidCallback? onSuggestTree;

  @override
  Widget build(BuildContext context) {
    final title = rooted
        ? "You're rooted!"
        : withinRadius
            ? "You're here!"
            : 'Almost there!';
    final subtitle = rooted
        ? "$treeName's stories are unlocked. Say hi to the $visitorsNearby "
            'visitors who rooted here.'
        : withinRadius
            ? "Tap to root & connect to unlock $treeName's stories and meet "
                '$visitorsNearby visitors nearby.'
            : "Walk a little closer to unlock $treeName's stories and meet "
                '$visitorsNearby visitors nearby.';

    return Container(
      decoration: const BoxDecoration(
        color: WurzelColors.cream,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Color(0x1F000000),
            blurRadius: 16,
            offset: Offset(0, -2),
          ),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: WurzelColors.sandDark,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _ProgressCard(
            title: title,
            subtitle: subtitle,
            progress: progress,
            rooted: rooted,
            children: [
              _StepTile(
                state: _StepState.done,
                title: 'Find $treeName',
                subtitle: 'Detected nearby • tree data',
              ),
              const SizedBox(height: 8),
              _StepTile(
                state: withinRadius ? _StepState.done : _StepState.active,
                title: 'Get within ${unlockRadius.round()}m',
                subtitle:
                    'GPS ±${gpsAccuracy.round()}m • we give some room',
              ),
              const SizedBox(height: 8),
              _StepTile(
                state: rooted
                    ? _StepState.done
                    : withinRadius
                        ? _StepState.active
                        : _StepState.pending,
                title: 'Tap to root & connect',
                subtitle: 'Unlocks wall + people',
                trailing: Icons.lock_outline,
              ),
              const SizedBox(height: 14),
              _UnlockButton(
                rooted: rooted,
                enabled: withinRadius,
                treeName: treeName,
                onRoot: onRoot,
                onOpenWall: onOpenWall,
              ),
              const SizedBox(height: 10),
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.shield_outlined,
                      size: 12, color: WurzelColors.muted),
                  SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'No exact location shared. Only tree distance.',
                      style: TextStyle(fontSize: 11, color: WurzelColors.muted),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          _SuggestTreeCard(onTap: onSuggestTree),
        ],
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.rooted,
    required this.children,
  });

  final String title;
  final String subtitle;
  final double progress;
  final bool rooted;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: WurzelColors.line),
      ),
      child: Column(
        children: [
          _ProgressRing(progress: progress, rooted: rooted),
          const SizedBox(height: 12),
          Text(title, style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
            color: WurzelColors.ink,
          )),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }
}

class _ProgressRing extends StatelessWidget {
  const _ProgressRing({required this.progress, required this.rooted});
  final double progress;
  final bool rooted;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: progress),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        return SizedBox(
          width: 76,
          height: 76,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CircularProgressIndicator(
                value: value,
                strokeWidth: 7,
                strokeCap: StrokeCap.round,
                backgroundColor: WurzelColors.sand,
                color: WurzelColors.forest,
              ),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    rooted ? Icons.park : Icons.park_outlined,
                    size: 22,
                    color: WurzelColors.forest,
                  ),
                  Text(
                    '${(value * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: WurzelColors.ink,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({
    required this.state,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final _StepState state;
  final String title;
  final String subtitle;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final done = state == _StepState.done;
    final active = state == _StepState.active;

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? WurzelColors.forest : Colors.white,
              border: done
                  ? null
                  : Border.all(
                      color: active ? WurzelColors.forest : WurzelColors.sandDark,
                      width: 1.5,
                    ),
            ),
            child: done
                ? const Icon(Icons.check, size: 15, color: Colors.white)
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: WurzelColors.ink,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    color: WurzelColors.muted,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null)
            Icon(trailing, size: 18, color: WurzelColors.ink),
        ],
      ),
    );

    if (done) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        decoration: BoxDecoration(
          color: WurzelColors.mint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: content,
      );
    }
    return CustomPaint(
      painter: DashedRRectPainter(
        color: active ? WurzelColors.leaf : WurzelColors.sandDark,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: active ? const Color(0xFFFBF8EE) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: content,
      ),
    );
  }
}

class _UnlockButton extends StatelessWidget {
  const _UnlockButton({
    required this.rooted,
    required this.enabled,
    required this.treeName,
    required this.onRoot,
    this.onOpenWall,
  });

  final bool rooted;
  final bool enabled;
  final String treeName;
  final VoidCallback onRoot;
  final VoidCallback? onOpenWall;

  @override
  Widget build(BuildContext context) {
    final String label;
    final IconData icon;
    final VoidCallback? onPressed;
    if (rooted) {
      label = "Open $treeName's wall";
      icon = Icons.chat_bubble_outline;
      onPressed = onOpenWall;
    } else if (enabled) {
      label = 'Root & connect';
      icon = Icons.lock_open;
      onPressed = onRoot;
    } else {
      label = 'Unlock when closer';
      icon = Icons.lock_outline;
      onPressed = null;
    }

    return SizedBox(
      width: double.infinity,
      height: 46,
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(label),
        style: FilledButton.styleFrom(
          backgroundColor: WurzelColors.forest,
          foregroundColor: Colors.white,
          disabledBackgroundColor: WurzelColors.sand,
          disabledForegroundColor: WurzelColors.muted,
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(23),
          ),
        ),
      ),
    );
  }
}

class _SuggestTreeCard extends StatelessWidget {
  const _SuggestTreeCard({this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: WurzelColors.sand,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(Icons.add_location_alt_outlined,
                size: 16, color: WurzelColors.forest),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tree not on the map?',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: WurzelColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'City data covers street trees. Add it with a photo and '
                  'help others find it.',
                  style: TextStyle(fontSize: 11, color: WurzelColors.muted),
                ),
                const SizedBox(height: 6),
                GestureDetector(
                  onTap: onTap,
                  child: const Text(
                    'Suggest a tree »',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: WurzelColors.forest,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
