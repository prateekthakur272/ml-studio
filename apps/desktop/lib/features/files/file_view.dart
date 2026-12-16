import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app/app_services.dart';
import '../../components/buttons.dart';
import '../../components/illustrations.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../models/model_list.dart' show formatBytes;
import 'file_content.dart';

/// Tab ids of open files are this prefix plus the absolute path.
const fileTabPrefix = 'file:';

typedef FileLoader = Future<FileContent> Function(FileViewRequest request);

/// A read-only view of one file in the project. There is no way to edit,
/// save, rename or delete from here.
class FileView extends StatefulWidget {
  const FileView({
    super.key,
    required this.path,
    required this.rootPath,
    this.loader = readFileInBackground,
  });

  final String path;
  final String rootPath;

  /// Reads the file; replaced in tests.
  final FileLoader loader;

  @override
  State<FileView> createState() => _FileViewState();
}

class _FileViewState extends State<FileView> {
  FileContent? _content;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(FileView old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path || old.rootPath != widget.rootPath) _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() => _content = null);
    final content = await widget.loader(
      FileViewRequest(path: widget.path, rootPath: widget.rootPath),
    );
    // Ignore an answer for a file that is no longer the one on screen.
    if (!mounted || generation != _generation) return;
    setState(() => _content = content);
  }

  @override
  Widget build(BuildContext context) {
    final p0 = context.pal;
    final content = _content;
    return Container(
      color: p0.bg,
      child: Column(
        children: [
          _Header(
            path: widget.path,
            rootPath: widget.rootPath,
            content: content,
            onReload: _load,
          ),
          if (content case final TextFileContent text
              when text.truncated || text.longLinesCut)
            _Notice(content: text),
          Expanded(
            child: switch (content) {
              null => const Center(child: CircularProgressIndicator()),
              final TextFileContent text =>
                text.lines.isEmpty
                    ? const _Message(
                        kind: IllustrationKind.empty,
                        title: 'This file is empty',
                        detail: 'It has no content to show.',
                      )
                    : _TextBody(content: text),
              final ImageFileContent image => _ImageBody(path: image.path),
              final BinaryFileContent binary => _Message(
                kind: IllustrationKind.empty,
                title: 'Not shown',
                detail:
                    '${binary.reason} (${formatBytes(binary.sizeBytes)}). '
                    'Only text and images can be viewed here.',
              ),
              final FileReadFailure failure => _Message(
                kind: IllustrationKind.warning,
                title: failure.missing ? 'File not found' : 'Cannot show file',
                detail: failure.message,
                actionLabel: 'Reload',
                onAction: _load,
              ),
            },
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.path,
    required this.rootPath,
    required this.content,
    required this.onReload,
  });

  final String path;
  final String rootPath;
  final FileContent? content;
  final VoidCallback onReload;

  String get _relative {
    final relative = p.relative(path, from: rootPath);
    return relative.startsWith('..') ? path : relative;
  }

  String? get _summary => switch (content) {
    final TextFileContent t =>
      '${t.lines.length} line${t.lines.length == 1 ? '' : 's'} · '
          '${formatBytes(t.sizeBytes)} · UTF-8',
    final ImageFileContent i => 'Image · ${formatBytes(i.sizeBytes)}',
    final BinaryFileContent b => 'Binary · ${formatBytes(b.sizeBytes)}',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final services = AppServices.of(context);
    return DrawBottomBorder(
      color: pal.border,
      child: Container(
        height: 38,
        color: pal.panel,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: Tooltip(
                message: path,
                child: MonoText(_relative, size: 12, color: pal.text),
              ),
            ),
            if (_summary case final summary?) ...[
              const SizedBox(width: 10),
              T(summary, size: 11, color: pal.muted, maxLines: 1),
            ],
            const SizedBox(width: 10),
            StatusPill(
              label: 'Read-only',
              color: pal.muted,
              icon: Icons.lock_outline_rounded,
            ),
            const SizedBox(width: 6),
            IconBtn(
              icon: Icons.refresh_rounded,
              tooltip: 'Reload from disk',
              size: 24,
              iconSize: 14,
              onClick: onReload,
            ),
            IconBtn(
              icon: Icons.content_copy_rounded,
              tooltip: 'Copy path',
              size: 24,
              iconSize: 14,
              onClick: () => unawaited(services.copyText(path)),
            ),
            IconBtn(
              icon: Icons.folder_open_rounded,
              tooltip: 'Show in file manager',
              size: 24,
              iconSize: 14,
              onClick: () => unawaited(services.reveal(path)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells the user the view is not the whole file.
class _Notice extends StatelessWidget {
  const _Notice({required this.content});

  final TextFileContent content;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final cutByBytes = content.sizeBytes > ViewLimits.maxTextBytes;
    final parts = [
      if (content.truncated && cutByBytes)
        'Showing only the start of this file (up to '
            '${formatBytes(ViewLimits.maxTextBytes)} of '
            '${formatBytes(content.sizeBytes)}).'
      else if (content.truncated)
        'Showing only the first ${ViewLimits.maxLines} lines of this file.',
      if (content.longLinesCut)
        'Lines longer than ${ViewLimits.maxLineChars} characters are cut.',
    ];
    return DrawBottomBorder(
      color: pal.border,
      child: Container(
        color: pal.warn.withValues(alpha: 0.1),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 14, color: pal.warn),
            const SizedBox(width: 8),
            Expanded(
              child: T(
                parts.join(' '),
                size: 11.5,
                color: pal.text,
                maxLines: 2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TextBody extends StatelessWidget {
  const _TextBody({required this.content});

  final TextFileContent content;

  static const _rowHeight = 18.0;
  static const _fontSize = 12.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final lines = content.lines;
    final style = TextStyle(
      fontFamily: kMonoFontFamily,
      fontSize: _fontSize,
      height: 1.0,
      color: pal.text,
    );
    // Width of one character, so the scrollable width can be known up front.
    final painter = TextPainter(
      text: TextSpan(text: '0', style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final charWidth = painter.width;
    painter.dispose();

    var longest = 0;
    for (final line in lines) {
      longest = math.max(longest, line.length);
    }
    final gutter = '${lines.length}'.length * charWidth + 28;
    final contentWidth = gutter + 14 + longest * charWidth + 32;

    return SelectionArea(
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: math.max(box.maxWidth, contentWidth),
            height: box.maxHeight,
            child: ListView.builder(
              itemExtent: _rowHeight,
              itemCount: lines.length,
              itemBuilder: (context, index) => Row(
                children: [
                  // Line numbers are not part of a copied selection.
                  SelectionContainer.disabled(
                    child: Container(
                      width: gutter,
                      padding: const EdgeInsets.only(right: 12),
                      color: pal.panel,
                      alignment: Alignment.centerRight,
                      child: Text(
                        '${index + 1}',
                        style: style.copyWith(color: pal.muted),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      lines[index],
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.clip,
                      style: style,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ImageBody extends StatelessWidget {
  const _ImageBody({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Container(
      color: pal.field,
      child: InteractiveViewer(
        maxScale: 8,
        child: Center(
          child: Image.file(
            File(path),
            fit: BoxFit.contain,
            errorBuilder: (context, _, _) => const _Message(
              kind: IllustrationKind.warning,
              title: 'Cannot show image',
              detail: 'The file is not a readable image.',
            ),
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.kind,
    required this.title,
    required this.detail,
    this.actionLabel,
    this.onAction,
  });

  final IllustrationKind kind;
  final String title;
  final String detail;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Illustration(kind, size: 96),
            const SizedBox(height: 8),
            T(title, size: 14, weight: FontWeight.w600),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: T(
                detail,
                size: 12,
                color: pal.muted,
                align: TextAlign.center,
                maxLines: 4,
                overflow: TextOverflow.visible,
              ),
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: 12),
              Btn(label: actionLabel!, outlined: true, onClick: onAction),
            ],
          ],
        ),
      ),
    );
  }
}
