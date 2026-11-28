import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ratsch-Baum design tokens, for the light or dark look ([dark]; switched
/// by [ThemeController]).
class RatschColors {
  static bool dark = false;

  static Color _pick(int light, int night) => Color(dark ? night : light);

  static Color get forest => _pick(0xFF1F4A2C, 0xFF5E9E5A);
  static Color get forestDark => _pick(0xFF163821, 0xFF4A8447);
  static Color get leaf => _pick(0xFF4E7A3A, 0xFF8BBF6A);
  static Color get cream => _pick(0xFFF7F3E6, 0xFF121A14);
  static Color get sand => _pick(0xFFEFE6CC, 0xFF2A2E24);
  static Color get sandDark => _pick(0xFFE2D6B4, 0xFF3A3F31);
  static Color get mint => _pick(0xFFE6EEDA, 0xFF1F3323);
  static Color get mapGround => _pick(0xFFE3ECD5, 0xFF1D2A1F);
  static Color get mapPatch => _pick(0xFFCFE0BB, 0xFF26372A);
  static Color get river => _pick(0xFF9CC7D6, 0xFF2F5563);
  static Color get ink => _pick(0xFF1C2A1F, 0xFFE6EDE3);
  static Color get muted => _pick(0xFF6E7869, 0xFF9DA89A);
  static Color get line => _pick(0xFFDCE3D2, 0xFF2E3B30);
  static Color get gold => _pick(0xFFF2C14E, 0xFFE8B84A);
  static Color get amber => _pick(0xFFE0A93B, 0xFFD9A33A);
  static Color get warn => _pick(0xFFB5651D, 0xFFE0955A);

  /// Cards, chips, sheets and input fields (white in the light look).
  static Color get card => _pick(0xFFFFFFFF, 0xFF1C261E);

  /// A pale tinted background (light look) as a dark tint of it (dark look),
  /// so text in [ink] stays readable on it.
  static Color soft(Color light) =>
      dark ? Color.lerp(card, light, 0.14)! : light;

  /// Map dot colours by activity level (quiet → lit up).
  static const activity = [
    Color(0xFFA7B99A),
    Color(0xFF4E7A3A),
    Color(0xFFE0A93B),
    Color(0xFFE2582F),
  ];
}

/// Light or dark look, chosen in the ⋮ menu and kept on the device. Until
/// one is chosen the app follows the phone's setting.
class ThemeController extends ChangeNotifier with WidgetsBindingObserver {
  ThemeController() {
    WidgetsFlutterBinding.ensureInitialized().addObserver(this);
  }

  static const _key = 'ratsch_dark_mode';

  bool? _chosen;

  bool get dark => _chosen ?? _system;
  bool get _system =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
      Brightness.dark;

  /// Loads the saved choice (if any).
  Future<void> restore() async {
    try {
      _chosen = (await SharedPreferences.getInstance()).getBool(_key);
    } catch (_) {
      return; // storage unavailable: follow the phone
    }
    notifyListeners();
  }

  @override
  void didChangePlatformBrightness() {
    if (_chosen == null) notifyListeners(); // following the phone
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void toggle() {
    _chosen = !dark;
    notifyListeners();
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setBool(_key, _chosen!))
        .catchError((Object _) => false); // not kept; fine for this session
  }
}

/// Gives the widgets below access to the [ThemeController].
class ThemeScope extends InheritedNotifier<ThemeController> {
  const ThemeScope({
    super.key,
    required ThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  static ThemeController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeScope>()!.notifier!;
}

/// Rebuilds everything below when the look changes: the colours
/// ([RatschColors]) are read while building, not looked up in the theme.
class RestyleOnThemeChange extends StatefulWidget {
  const RestyleOnThemeChange({
    super.key,
    required this.controller,
    required this.builder,
  });

  final ThemeController controller;
  final WidgetBuilder builder;

  @override
  State<RestyleOnThemeChange> createState() => _RestyleOnThemeChangeState();
}

class _RestyleOnThemeChangeState extends State<RestyleOnThemeChange> {
  @override
  void initState() {
    super.initState();
    RatschColors.dark = widget.controller.dark;
    widget.controller.addListener(_restyle);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_restyle);
    super.dispose();
  }

  void _restyle() {
    if (RatschColors.dark == widget.controller.dark) return;
    RatschColors.dark = widget.controller.dark;
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// The app theme for the current look ([RatschColors.dark]).
ThemeData buildRatschTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: RatschColors.forest,
    brightness: RatschColors.dark ? Brightness.dark : Brightness.light,
    primary: RatschColors.forest,
    surface: RatschColors.cream,
    onSurface: RatschColors.ink,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: RatschColors.cream,
    cardColor: RatschColors.card,
    dividerColor: RatschColors.line,
    popupMenuTheme: PopupMenuThemeData(color: RatschColors.card),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: RatschColors.card),
    dialogTheme: DialogThemeData(backgroundColor: RatschColors.card),
    appBarTheme: AppBarTheme(
      backgroundColor: RatschColors.cream,
      foregroundColor: RatschColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w800,
        color: RatschColors.ink,
      ),
    ),
    textTheme: TextTheme(
      headlineSmall: TextStyle(
        fontWeight: FontWeight.w800,
        color: RatschColors.ink,
        letterSpacing: -0.3,
      ),
      titleMedium: TextStyle(
        fontWeight: FontWeight.w700,
        color: RatschColors.ink,
      ),
      bodyMedium: TextStyle(color: RatschColors.ink, height: 1.35),
      bodySmall: TextStyle(color: RatschColors.muted, height: 1.35),
    ),
  );
}
