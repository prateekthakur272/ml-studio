import 'package:material_ui/material_ui.dart';

/// Semantic colour palette matching the DevSpace desktop UI language.
class Pal {
  const Pal({
    required this.dark,
    required this.bg,
    required this.panel,
    required this.sidebar,
    required this.field,
    required this.border,
    required this.text,
    required this.muted,
    required this.accent,
    required this.ok,
    required this.err,
    required this.warn,
    required this.hover,
    required this.selected,
  });

  final bool dark;
  final Color bg;
  final Color panel;
  final Color sidebar;
  final Color field;
  final Color border;
  final Color text;
  final Color muted;
  final Color accent;
  final Color ok;
  final Color err;
  final Color warn;
  final Color hover;
  final Color selected;

  static Pal of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<PalScope>();
    if (scope != null) return scope.pal;
    return Theme.of(context).brightness == Brightness.dark ? darkPal : lightPal;
  }
}

extension PalContext on BuildContext {
  Pal get pal => Pal.of(this);
}

const darkPal = Pal(
  dark: true,
  bg: Color(0xFF121418),
  panel: Color(0xFF1B1D22),
  sidebar: Color(0xFF17191E),
  field: Color(0xFF14161A),
  border: Color(0xFF2A2D35),
  text: Color(0xFFE8EAEE),
  muted: Color(0xFF8C93A1),
  accent: Color(0xFF38BDF8),
  ok: Color(0xFF00B894),
  err: Color(0xFFFF7675),
  warn: Color(0xFFFDCB6E),
  hover: Color(0xFF23262E),
  selected: Color(0xFF2B2F39),
);

const lightPal = Pal(
  dark: false,
  bg: Color(0xFFF3F5F8),
  panel: Color(0xFFFFFFFF),
  sidebar: Color(0xFFF8FAFC),
  field: Color(0xFFFFFFFF),
  border: Color(0xFFE1E5EC),
  text: Color(0xFF1C2026),
  muted: Color(0xFF6B7380),
  accent: Color(0xFF0EA5E9),
  ok: Color(0xFF00A381),
  err: Color(0xFFE05655),
  warn: Color(0xFFE5A638),
  hover: Color(0xFFECEFF4),
  selected: Color(0xFFE2E7F0),
);

/// InheritedTheme so popups, tooltips, and dialogs inherit the active palette.
class PalScope extends InheritedTheme {
  const PalScope({super.key, required this.pal, required super.child});

  final Pal pal;

  @override
  bool updateShouldNotify(PalScope oldWidget) => pal != oldWidget.pal;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      PalScope(pal: pal, child: child);
}

/// Holds the active theme mode (system, dark, or light) for the desktop UI.
class ThemeController extends ChangeNotifier {
  ThemeController([ThemeMode initial = ThemeMode.system]) : _mode = initial;

  ThemeMode _mode;

  ThemeMode get mode => _mode;

  set mode(ThemeMode next) {
    if (_mode == next) return;
    _mode = next;
    notifyListeners();
  }

  void cycle() {
    mode = switch (_mode) {
      ThemeMode.system => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.light,
      ThemeMode.light => ThemeMode.system,
    };
  }
}

class MlStudioTheme {
  MlStudioTheme._();

  static Pal palFor(bool dark) => dark ? darkPal : lightPal;

  static ThemeData makeTheme(bool dark) {
    final p = palFor(dark);
    return ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: p.bg,
      colorScheme: dark
          ? ColorScheme.dark(
              primary: p.accent,
              surface: p.panel,
              outline: p.border,
              error: p.err,
            )
          : ColorScheme.light(
              primary: p.accent,
              surface: p.panel,
              outline: p.border,
              error: p.err,
            ),
      fontFamily:
          '-apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif',
      visualDensity: VisualDensity.compact,
      dividerColor: p.border,
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: const Color(0xFF2A2D35),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: p.border, width: 0.5),
        ),
        textStyle: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }
}
