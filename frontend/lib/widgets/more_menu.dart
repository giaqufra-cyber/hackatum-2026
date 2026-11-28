import 'package:flutter/material.dart';

import '../screens/city_dashboard_screen.dart';
import '../screens/profile_screen.dart';
import '../theme.dart';

/// "⋮" overflow menu shown in screen headers. Holds the pages that do not
/// need a bottom-nav tab (Profile and the City dashboard).
class MoreMenuButton extends StatelessWidget {
  const MoreMenuButton({super.key, this.background = Colors.white});

  final Color background;

  static void openCityDashboard(BuildContext context) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(
              backgroundColor: RatschColors.cream,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
            ),
            body: const CityDashboardScreen(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      shape: const CircleBorder(),
      elevation: background == Colors.transparent ? 0 : 1,
      shadowColor: const Color(0x33000000),
      child: SizedBox(
        width: 38,
        height: 38,
        child: PopupMenuButton<VoidCallback>(
          tooltip: 'More',
          padding: EdgeInsets.zero,
          icon: const Icon(Icons.more_vert, size: 19, color: RatschColors.ink),
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          onSelected: (action) => action(),
          itemBuilder: (context) => [
            PopupMenuItem(
              value: () => ProfileScreen.open(context),
              child: const Row(
                children: [
                  Icon(
                    Icons.person_outline,
                    size: 18,
                    color: RatschColors.forest,
                  ),
                  SizedBox(width: 10),
                  Text('Profile'),
                ],
              ),
            ),
            PopupMenuItem(
              value: () => openCityDashboard(context),
              child: const Row(
                children: [
                  Icon(
                    Icons.insights_outlined,
                    size: 18,
                    color: RatschColors.forest,
                  ),
                  SizedBox(width: 10),
                  Text('City dashboard'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
