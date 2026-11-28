import 'dart:async';

import 'package:flutter/material.dart';

/// Shows [SplashView] for at least [minDuration] after the app starts, then
/// fades to [child]. On Android 12+ the system splash can't be full screen,
/// so this is where the full-screen logo is seen there.
class StartupSplash extends StatefulWidget {
  const StartupSplash({
    super.key,
    required this.minDuration,
    required this.child,
  });

  final Duration minDuration;
  final Widget child;

  @override
  State<StartupSplash> createState() => _StartupSplashState();
}

class _StartupSplashState extends State<StartupSplash> {
  Timer? _timer;
  late bool _showing = widget.minDuration > Duration.zero;

  @override
  void initState() {
    super.initState();
    if (_showing) {
      _timer = Timer(widget.minDuration, () {
        if (mounted) setState(() => _showing = false);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 400),
      child: _showing ? const SplashView() : widget.child,
    );
  }
}

/// Full-screen app logo (the tree in front of the Munich skyline), shown while
/// the app starts up. Matches the native launch screens, so the hand-over from
/// the platform splash to Flutter is seamless.
class SplashView extends StatelessWidget {
  const SplashView({super.key});

  /// Sky colour of the artwork, shown until the image has loaded.
  static const sky = Color(0xFFCFEBF7);

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final image = size.width > size.height
        ? 'assets/splash/landscape.jpg'
        : 'assets/splash/portrait.jpg';
    return ColoredBox(
      color: sky,
      child: Image.asset(
        image,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        semanticLabel: 'Unterm Baum',
        gaplessPlayback: true,
      ),
    );
  }
}
