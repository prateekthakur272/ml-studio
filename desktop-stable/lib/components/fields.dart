import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import 'buttons.dart';
import 'layout.dart';

/// The search field of the catalogue: a 32 px tonal field with a magnifier, a hint, and a clear button once something
/// is typed. It takes the accent ring when it has focus.
class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.hint,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.autofocus = false,
    this.height = 32,
    this.fieldKey,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Called after the clear button emptied the field, so the owner can drop the query it keeps.
  final VoidCallback? onClear;
  final bool autofocus;
  final double height;

  /// The key of the text field inside, for finding it.
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return FocusBuilder(
      builder: (context, focused) => Container(
        height: height,
        padding: const EdgeInsets.only(left: 10, right: 3),
        decoration: fieldDecoration(p, focused: focused),
        child: Row(
          children: [
            Icon(Icons.search_rounded, size: 16, color: p.muted),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: fieldKey,
                controller: controller,
                autofocus: autofocus,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                cursorHeight: 14,
                style: TextStyle(fontSize: 12.5, color: p.text),
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: hint,
                  hintStyle: TextStyle(fontSize: 12.5, color: p.muted),
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) => value.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconBtn(
                      tooltip: 'Clear search',
                      icon: Icons.close_rounded,
                      size: 24,
                      iconSize: 13,
                      onClick: () {
                        controller.clear();
                        onChanged?.call('');
                        onClear?.call();
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
