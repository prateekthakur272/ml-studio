import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import 'buttons.dart';
import 'modifiers.dart';
import 'text.dart';

/// Uppercase tracked sidebar / inspector section header.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: T(
              title,
              size: 10.5,
              weight: FontWeight.w700,
              color: p.muted,
              letterSpacing: 0.7,
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// Tells its child whether anything inside it has the keyboard focus, so a field can draw the accent ring.
class FocusBuilder extends StatefulWidget {
  const FocusBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, bool focused) builder;

  @override
  State<FocusBuilder> createState() => _FocusBuilderState();
}

class _FocusBuilderState extends State<FocusBuilder> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) => setState(() => _focused = focused),
    child: widget.builder(context, _focused),
  );
}

/// A row that keeps at least [minWidth]: when its place is narrower it scrolls sideways instead of overflowing, and when
/// it is wider it fills it (so an Expanded or a Spacer inside still works).
class MinWidthScroll extends StatelessWidget {
  const MinWidthScroll({
    super.key,
    required this.minWidth,
    required this.child,
  });

  final double minWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: constraints.maxWidth > minWidth
            ? constraints.maxWidth
            : minWidth,
        child: child,
      ),
    ),
  );
}

/// The decoration of a field in the catalogue: a tonal fill, no outline until it has focus, then the accent ring.
BoxDecoration fieldDecoration(
  Pal p, {
  required bool focused,
  bool enabled = true,
}) => BoxDecoration(
  color: focused ? p.bg : (enabled ? p.field : p.field.withValues(alpha: 0.5)),
  borderRadius: BorderRadius.circular(kRadiusControl),
  border: Border.all(
    color: focused ? p.accent : Colors.transparent,
    width: 1.5,
  ),
);

/// A tinted badge for status and counts.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.dot = false,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: T(
              label,
              size: 11,
              weight: FontWeight.w600,
              color: color,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive stadium status chip styled for compact status bars.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    required this.color,
    this.dot = true,
    this.tooltip,
    this.onTap,
  });

  final String label;
  final Color color;
  final bool dot;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget chip = HoverBuilder(
      cursor: onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onTap: onTap,
      builder: (context, hovered) => Container(
        height: 18,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
          color: color.withValues(
            alpha: hovered && onTap != null ? 0.22 : 0.13,
          ),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: color.withValues(
              alpha: hovered && onTap != null ? 0.55 : 0.35,
            ),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dot) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
            ],
            T(
              label,
              size: 10.5,
              weight: FontWeight.w600,
              color: color,
              maxLines: 1,
            ),
          ],
        ),
      ),
    );

    if (tooltip != null) {
      chip = Tooltip(message: tooltip!, child: chip);
    }
    return chip;
  }
}

/// Compact rounded count pill used in sidebar items and headers.
class CountBadge extends StatelessWidget {
  const CountBadge({
    super.key,
    required this.count,
    this.color,
    this.active = false,
  });

  final int count;
  final Color? color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = color ?? (active ? p.accent : p.muted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(8),
      ),
      child: T('$count', size: 10.5, weight: FontWeight.w600, color: c),
    );
  }
}

/// DevSpace-style compact input box with crisp 1px border.
class CompactTextField extends StatelessWidget {
  const CompactTextField({
    super.key,
    this.fieldKey,
    this.controller,
    this.initialValue,
    this.hintText,
    this.prefixIcon,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    this.height = 32,
  });

  final Key? fieldKey;
  final TextEditingController? controller;
  final String? initialValue;
  final String? hintText;
  final IconData? prefixIcon;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return FocusBuilder(
      builder: (context, focused) => Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: fieldDecoration(p, focused: focused),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (prefixIcon != null) ...[
              Icon(prefixIcon, size: 14, color: p.muted),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: TextFormField(
                key: fieldKey,
                controller: controller,
                initialValue: controller == null ? initialValue : null,
                autofocus: autofocus,
                onChanged: onChanged,
                onFieldSubmitted: onSubmitted,
                maxLines: 1,
                cursorHeight: 15,
                style: TextStyle(color: p.text, fontSize: 12.5),
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: hintText,
                  hintStyle: TextStyle(color: p.muted, fontSize: 12.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centered modal frame styled like DevSpace's ModalScaffold.
class ModalScaffold extends StatelessWidget {
  const ModalScaffold({
    super.key,
    required this.title,
    required this.child,
    required this.onClose,
    this.actions = const [],
    this.width = 480,
  });

  final String title;
  final Widget child;
  final VoidCallback onClose;
  final List<Widget> actions;
  final double width;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      elevation: 0,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: p.container,
            borderRadius: BorderRadius.circular(kRadiusDialog),
            border: Border.all(color: p.border, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DrawBottomBorder(
                color: p.border,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: T(title, size: 14, weight: FontWeight.w600),
                      ),
                      IconBtn(
                        icon: Icons.close_rounded,
                        onClick: onClose,
                        size: 26,
                        iconSize: 14,
                      ),
                    ],
                  ),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: child,
                ),
              ),
              if (actions.isNotEmpty)
                DrawTopBorder(
                  color: p.border,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    // Wraps rather than overflows when there are many buttons.
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: actions,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
