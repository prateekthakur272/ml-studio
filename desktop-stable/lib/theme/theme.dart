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
  bg: Color(0xFF1E1F22),
  panel: Color(0xFF2B2D30),
  sidebar: Color(0xFF2B2D30),
  field: Color(0xFF1E1F22),
  border: Color(0xFF393B40),
  text: Color(0xFFDFE1E5),
  muted: Color(0xFF868A91),
  accent: Color(0xFF38BDF8),
  ok: Color(0xFF5FB865),
  err: Color(0xFFF75464),
  warn: Color(0xFFE5B95C),
  hover: Color(0xFF35373B),
  selected: Color(0xFF2E436E),
);

const lightPal = Pal(
  dark: false,
  bg: Color(0xFFFFFFFF),
  panel: Color(0xFFF7F8FA),
  sidebar: Color(0xFFF7F8FA),
  field: Color(0xFFFFFFFF),
  border: Color(0xFFDFE1E5),
  text: Color(0xFF1E1F22),
  muted: Color(0xFF6C707E),
  accent: Color(0xFF0EA5E9),
  ok: Color(0xFF208A3C),
  err: Color(0xFFDB3B4B),
  warn: Color(0xFFA77B00),
  hover: Color(0xFFEBECF0),
  selected: Color(0xFFD4E2FF),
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
          color: p.dark ? const Color(0xFF3C3F41) : const Color(0xFF2B2D30),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: p.border, width: 0.5),
        ),
        textStyle: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }
}
