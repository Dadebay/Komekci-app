import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

class GlobalSafeAreaWrapper extends StatelessWidget {
  final Widget child;
  final bool top;
  final bool bottom;
  final bool left;
  final bool right;

  /// Painted behind the system navigation bar.
  final Color barColor;

  const GlobalSafeAreaWrapper({
    super.key,
    required this.child,
    this.top = false,
    // Every screen already manages its own bottom inset (WheelNavBar,
    // sticky CTAs, etc. all read MediaQuery.padding.bottom themselves), so
    // padding it again here left an extra strip of unpainted (black) space
    // in the iPhone home-indicator area.
    this.bottom = true,
    this.left = true,
    this.right = true,
    this.barColor = Colors.black,
  });

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _getSystemUiOverlayStyle(context),
      child: ColoredBox(
        color: barColor,
        child: SafeArea(
          top: top,
          bottom: bottom,
          left: left,
          right: right,
          child: child,
        ),
      ),
    );
  }

  SystemUiOverlayStyle _getSystemUiOverlayStyle(BuildContext context) {
    return SystemUiOverlayStyle(
      statusBarColor: Colors.black,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: barColor,
      systemNavigationBarDividerColor: barColor,
      systemNavigationBarIconBrightness: barColor == Colors.black
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );
  }
}
