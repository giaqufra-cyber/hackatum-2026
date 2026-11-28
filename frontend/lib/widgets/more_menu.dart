import 'package:flutter/material.dart';

import '../screens/city_dashboard_screen.dart';
import '../screens/profile_screen.dart';
import '../theme.dart';

/// "⋮" overflow menu shown in screen headers. Holds the pages that do not
/// need a bottom-nav tab (Profile and the City dashboard) and the switch
/// between the light and dark look.
class MoreMenuButton extends StatelessWidget {
  const MoreMenuButton({super.key, this.background});

  /// Defaults to [RatschColors.card].
  final Color? background;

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
      color: background ?? RatschColors.card,
      shape: const CircleBorder(),
      elevation: background == Colors.transparent ? 0 : 1,
      shadowColor: const Color(0x33000000),
      child: SizedBox(
        width: 38,
        height: 38,
        child: PopupMenuButton<VoidCallback>(
          tooltip: 'More',
          padding: EdgeInsets.zero,
          icon: Icon(Icons.more_vert, size: 19, color: RatschColors.ink),
          color: RatschColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          onSelected: (action) => action(),
          itemBuilder: (context) => [
            PopupMenuItem(
              value: () => ProfileScreen.open(context),
              child: Row(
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
              child: Row(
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
            PopupMenuItem(
              value: ThemeScope.of(context).toggle,
              child: Row(
                children: [
                  Icon(
                    RatschColors.dark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    size: 18,
                    color: RatschColors.forest,
                  ),
                  const SizedBox(width: 10),
                  Text(RatschColors.dark ? 'Light mode' : 'Dark mode'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
