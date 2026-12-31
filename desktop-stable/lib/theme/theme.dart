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
    required this.selectedText,
    required this.container,
    required this.highest,
    required this.tonal,
    required this.onTonal,
    required this.onAccent,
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

  /// The chosen row, tab or chip: the accent's container tone, and the text on it.
  final Color selected;
  final Color selectedText;

  /// Trays, menus and fields: one step above the panels. [highest] is two steps.
  final Color container;
  final Color highest;

  /// Tonal buttons and the raised item of a segmented control, and the text on them.
  final Color tonal;
  final Color onTonal;

  /// The text on a filled accent surface.
  final Color onAccent;

  static Pal of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<PalScope>();
    if (scope != null) return scope.pal;
    return Theme.of(context).brightness == Brightness.dark ? darkPal : lightPal;
  }
}

extension PalContext on BuildContext {
  Pal get pal => Pal.of(this);
}

/// Colours are the roles of the component catalogue (docs/design/material-components.html): the accent itself, tints of
/// it for what is chosen, and neutral tones for surfaces.
const darkPal = Pal(
  dark: true,
  bg: Color(0xFF0C0F12),
  panel: Color(0xFF171C20),
  sidebar: Color(0xFF111518),
  field: Color(0xFF1D2328),
  border: Color(0xFF343D45),
  text: Color(0xFFE1E6EA),
  muted: Color(0xFFB4BEC6),
  accent: Color(0xFF38BDF8),
  ok: Color(0xFF7FDC97),
  err: Color(0xFFFF8A80),
  warn: Color(0xFFF0B955),
  hover: Color(0x12E1E6EA),
  selected: Color(0xFF0B4F72),
  selectedText: Color(0xFFCDEEFF),
  container: Color(0xFF1D2328),
  highest: Color(0xFF30383F),
  tonal: Color(0xFF233847),
  onTonal: Color(0xFFD2ECFB),
  onAccent: Color(0xFF00263A),
);

const lightPal = Pal(
  dark: false,
  bg: Color(0xFFFFFFFF),
  panel: Color(0xFFF1F5F8),
  sidebar: Color(0xFFF7FAFC),
  field: Color(0xFFEBF0F4),
  border: Color(0xFFD0D8DF),
  text: Color(0xFF161C21),
  muted: Color(0xFF46515A),
  accent: Color(0xFF0EA5E9),
  ok: Color(0xFF1B7A3A),
  err: Color(0xFFC62828),
  warn: Color(0xFFA56A00),
  hover: Color(0x0F161C21),
  selected: Color(0xFFD6F0FF),
  selectedText: Color(0xFF033A55),
  container: Color(0xFFEBF0F4),
  highest: Color(0xFFDDE4EA),
  tonal: Color(0xFFE3EEF6),
  onTonal: Color(0xFF0B2A3B),
  onAccent: Color(0xFFFFFFFF),
);

/// Shape and size, as in the catalogue: 8 for controls, 12 for surfaces and 16 for dialogs.
const double kRadiusControl = 8;
const double kRadiusSurface = 12;
const double kRadiusDialog = 16;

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
      // Anything Material that is used without going through a catalogue component still comes out as one.
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: p.accent,
        inactiveTrackColor: p.highest,
        thumbColor: p.accent,
        overlayColor: p.accent.withValues(alpha: 0.2),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent,
        linearTrackColor: p.highest,
        circularTrackColor: p.highest,
        linearMinHeight: 4,
        borderRadius: BorderRadius.circular(2),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: BorderSide(color: p.muted, width: 1.5),
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? p.accent : null,
        ),
        checkColor: WidgetStatePropertyAll(p.onAccent),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.container,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: p.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.container,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadiusDialog),
          side: BorderSide(color: p.border),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(p.container),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(kRadiusControl),
            ),
          ),
          foregroundColor: WidgetStatePropertyAll(p.muted),
          overlayColor: WidgetStatePropertyAll(p.hover),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.accent,
        selectionColor: p.accent.withValues(alpha: 0.3),
      ),
      scrollbarTheme: ScrollbarThemeData(
        radius: const Radius.circular(4),
        thumbColor: WidgetStatePropertyAll(p.muted.withValues(alpha: 0.4)),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: p.dark ? const Color(0xFF3C3F41) : const Color(0xFF2B2D30),
          borderRadius: BorderRadius.circular(6),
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
