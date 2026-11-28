import 'package:flutter/widgets.dart';

/// Native builds: no 3D viewer yet, show the fallback.
class TreeModelView extends StatelessWidget {
  const TreeModelView({
    super.key,
    required this.backendId,
    required this.fallback,
  });

  final int backendId;
  final Widget fallback;

  @override
  Widget build(BuildContext context) => fallback;
}
