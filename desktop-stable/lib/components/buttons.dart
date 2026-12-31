import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import 'context_menu.dart';
import 'modifiers.dart';
import 'text.dart';

const double kControlHeight = 32.0;

/// The button of the component catalogue. Filled ([primary]) for the one main action, tonal for the rest, outlined for
/// neutral choices, [flat] for text-only ones such as a dialog's Cancel; [danger] makes it red. 8 px corners, a tint on
/// hover.
class Btn extends StatelessWidget {
  const Btn({
    super.key,
    required this.label,
    this.icon,
    this.leading,
    this.onClick,
    this.primary = false,
    this.outlined = false,
    this.flat = false,
    this.danger = false,
    this.height = kControlHeight,
    this.fontSize,
  });

  final String label;
  final IconData? icon;
  final Widget? leading;
  final VoidCallback? onClick;
  final bool primary;
  final bool outlined;
  final bool flat;
  final bool danger;
  final double height;
  final double? fontSize;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final enabled = onClick != null;

    return HoverBuilder(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.forbidden,
      onTap: onClick,
      builder: (context, hovered) {
        Color bg;
        Color fg;
        Border? border;
        // A wash laid over the fill on hover: light on a filled button, dark or light tint on the others.
        Color wash = Colors.transparent;

        if (primary) {
          bg = danger ? p.err : p.accent;
          fg = danger ? p.bg : p.onAccent;
          if (hovered) wash = Colors.white.withValues(alpha: 0.12);
        } else if (flat) {
          bg = Colors.transparent;
          fg = danger ? p.err : p.accent;
          if (hovered) wash = p.hover;
        } else if (outlined) {
          bg = Colors.transparent;
          fg = danger ? p.err : p.text;
          border = Border.all(color: danger ? p.err : p.border);
          if (hovered) wash = p.hover;
        } else if (danger) {
          bg = p.err.withValues(alpha: 0.16);
          fg = p.err;
          if (hovered) wash = p.err.withValues(alpha: 0.1);
        } else {
          bg = p.tonal;
          fg = p.onTonal;
          if (hovered) wash = p.hover;
        }

        if (!enabled) {
          // Halve what is there: a transparent colour must stay transparent.
          bg = bg.withValues(alpha: bg.a * 0.5);
          fg = fg.withValues(alpha: fg.a * 0.5);
          wash = Colors.transparent;
          if (border != null) {
            border = Border.all(color: border.top.color.withValues(alpha: 0.5));
          }
        }

        final effectiveFontSize =
            fontSize ?? (height <= 24 ? 11.5 : (height <= 28 ? 12.5 : 13));

        return Container(
          height: height,
          padding: EdgeInsets.symmetric(horizontal: flat ? 10 : 14),
          decoration: BoxDecoration(
            color: Color.alphaBlend(wash, bg),
            borderRadius: BorderRadius.circular(
              height <= 28 ? 7 : kRadiusControl,
            ),
            border: border,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: 7),
              ] else if (icon != null) ...[
                Icon(icon, size: height <= 24 ? 13 : 16, color: fg),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: T(
                  label,
                  size: effectiveFontSize,
                  weight: FontWeight.w500,
                  color: fg,
                  maxLines: 1,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The icon button of the catalogue: 8 px corners, a tint on hover, and a tonal fill when it is switched on.
class IconBtn extends StatelessWidget {
  const IconBtn({
    super.key,
    this.icon,
    this.child,
    this.onClick,
    this.tooltip,
    this.size = 30.0,
    this.iconSize = 16.0,
    this.color,
    this.active = false,
  }) : assert(
         icon != null || child != null,
         'Either icon or child must be provided',
       );

  final IconData? icon;
  final Widget? child;
  final VoidCallback? onClick;
  final String? tooltip;
  final double size;
  final double iconSize;
  final Color? color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final enabled = onClick != null;

    Widget btn = HoverBuilder(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onTap: onClick,
      builder: (context, hovered) {
        final c = color ?? (active ? p.onTonal : (hovered ? p.text : p.muted));
        final bg = active ? p.tonal : (hovered ? p.hover : Colors.transparent);

        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(
              size <= 22 ? 6 : kRadiusControl,
            ),
          ),
          child: Center(
            child: child ?? Icon(icon, size: iconSize, color: c),
          ),
        );
      },
    );

    if (tooltip != null) {
      btn = Tooltip(message: tooltip!, child: btn);
    }

    return btn;
  }
}

/// The checkbox of the catalogue: a 16 px box with a rounded border, filled with the accent and a tick when on.
class CheckBox extends StatelessWidget {
  const CheckBox({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final enabled = onChanged != null;
    final fill = enabled ? p.accent : p.accent.withValues(alpha: 0.4);
    return HoverBuilder(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onTap: enabled ? () => onChanged!(!value) : null,
      builder: (context, hovered) => Container(
        width: 16,
        height: 16,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: value ? fill : (hovered && enabled ? p.hover : null),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: value ? fill : p.muted.withValues(alpha: enabled ? 1 : 0.5),
            width: 1.5,
          ),
        ),
        child: value
            ? Icon(Icons.check_rounded, size: 12, color: p.onAccent)
            : null,
      ),
    );
  }
}

/// A small tonal button that opens a menu of choices under it, such as the type of a notebook cell.
class MenuButton extends StatelessWidget {
  const MenuButton({
    super.key,
    required this.label,
    required this.actions,
    this.tooltip,
  });

  final String label;
  final List<MenuAction> actions;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget button = Builder(
      builder: (context) => HoverBuilder(
        cursor: SystemMouseCursors.click,
        onTap: () {
          final box = context.findRenderObject()! as RenderBox;
          showContextMenu(
            context,
            box.localToGlobal(Offset(0, box.size.height + 4)),
            actions,
          );
        },
        builder: (context, hovered) => Container(
          height: 26,
          padding: const EdgeInsets.only(left: 9, right: 4),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              hovered ? p.hover : Colors.transparent,
              p.tonal,
            ),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              T(label, size: 12, weight: FontWeight.w500, color: p.onTonal),
              Icon(Icons.expand_more_rounded, size: 16, color: p.onTonal),
            ],
          ),
        ),
      ),
    );
    if (tooltip != null) button = Tooltip(message: tooltip!, child: button);
    return button;
  }
}

/// A row you can click: the catalogue's hover wash with 8 px corners, in place of an ink well.
class RowTap extends StatelessWidget {
  const RowTap({super.key, required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onTap: onTap,
      builder: (context, hovered) => Container(
        decoration: BoxDecoration(
          color: hovered && onTap != null ? p.hover : null,
          borderRadius: BorderRadius.circular(kRadiusControl),
        ),
        child: child,
      ),
    );
  }
}
