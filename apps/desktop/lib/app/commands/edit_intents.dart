import 'package:flutter/widgets.dart';

import 'app_command.dart';

/// Sends an Edit-menu action to whatever has focus, as if the key were typed.
/// Does nothing when nothing editable has focus.
void dispatchEditCommand(String id) {
  const cause = SelectionChangedCause.keyboard;
  final intent = switch (id) {
    Cmd.undo => const UndoTextIntent(cause),
    Cmd.redo => const RedoTextIntent(cause),
    Cmd.cut => CopySelectionTextIntent.cut(cause),
    Cmd.copy => CopySelectionTextIntent.copy,
    Cmd.paste => const PasteTextIntent(cause),
    Cmd.selectAll => const SelectAllTextIntent(cause),
    _ => null,
  };
  final context = FocusManager.instance.primaryFocus?.context;
  if (intent == null || context == null) return;
  Actions.maybeInvoke(context, intent);
}

const editCommandIds = [
  Cmd.undo,
  Cmd.redo,
  Cmd.cut,
  Cmd.copy,
  Cmd.paste,
  Cmd.selectAll,
];
