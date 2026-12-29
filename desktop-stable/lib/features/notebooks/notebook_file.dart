/// The `.ipynb` format (nbformat 4), read and written without losing what this
/// app does not use: unknown fields of the notebook, of cells and of outputs
/// are kept and written back.
library;

import 'dart:convert';
import 'dart:math';

typedef Json = Map<String, Object?>;

String newCellId() {
  final random = Random.secure();
  return List.generate(8, (_) => random.nextInt(16).toRadixString(16)).join();
}

/// A cell's text as one string; nbformat allows a string or a list of lines.
String joinSource(Object? source) => switch (source) {
  final String text => text,
  final List<Object?> lines => lines.join(),
  _ => '',
};

/// A cell's text as nbformat likes to keep it: lines that keep their ends.
List<String> splitSource(String text) {
  if (text.isEmpty) return const [];
  return [
    for (final match in RegExp(r'[^\n]*\n|[^\n]+$').allMatches(text))
      match.group(0)!,
  ];
}

class NbCell {
  NbCell({
    String? id,
    required this.type,
    this.source = '',
    List<Json>? outputs,
    this.executionCount,
    Json? metadata,
    Json? extra,
  }) : id = id ?? newCellId(),
       outputs = outputs ?? [],
       metadata = metadata ?? {},
       extra = extra ?? {};

  factory NbCell.fromJson(Json j) {
    final type = j['cell_type'] as String? ?? 'code';
    const known = {
      'cell_type',
      'id',
      'source',
      'outputs',
      'execution_count',
      'metadata',
    };
    return NbCell(
      id: j['id'] as String?,
      type: type,
      source: joinSource(j['source']),
      outputs: [
        for (final o in j['outputs'] as List? ?? const [])
          if (o is Map) o.cast<String, Object?>(),
      ],
      executionCount: (j['execution_count'] as num?)?.toInt(),
      metadata: (j['metadata'] as Map?)?.cast<String, Object?>(),
      extra: {
        for (final e in j.entries)
          if (!known.contains(e.key)) e.key: e.value,
      },
    );
  }

  /// `code`, `markdown` or `raw`.
  String type;
  final String id;
  String source;
  final List<Json> outputs;
  int? executionCount;
  Json metadata;

  /// Fields this app does not know, kept as they were.
  final Json extra;

  bool get isCode => type == 'code';

  Json toJson() => {
    ...extra,
    'cell_type': type,
    'id': id,
    'metadata': metadata,
    'source': splitSource(source),
    if (isCode) 'execution_count': executionCount,
    if (isCode) 'outputs': outputs,
  };
}

class NotebookFile {
  NotebookFile({
    required this.cells,
    Json? metadata,
    this.minor = 5,
    Json? extra,
  }) : metadata = metadata ?? {},
       extra = extra ?? {};

  /// A notebook with one empty code cell and a Python kernel's name.
  factory NotebookFile.blank() => NotebookFile(
    cells: [NbCell(type: 'code')],
    metadata: {
      'kernelspec': {
        'display_name': 'Python 3',
        'language': 'python',
        'name': 'python3',
      },
      'language_info': {'name': 'python'},
    },
  );

  /// Throws [FormatException] with words for the user.
  factory NotebookFile.parse(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const FormatException(
        'This file is not valid JSON, so it is not a notebook.',
      );
    }
    if (decoded is! Map || decoded['cells'] is! List) {
      throw const FormatException('This file is not a Jupyter notebook.');
    }
    final format = (decoded['nbformat'] as num?)?.toInt();
    if (format != 4) {
      throw FormatException(
        'Only notebook format 4 is supported; this one is ${format ?? 'unknown'}. '
        'Open it in Jupyter and save it again.',
      );
    }
    const known = {'cells', 'metadata', 'nbformat', 'nbformat_minor'};
    final seen = <String>{};
    final cells = <NbCell>[];
    for (final raw in decoded['cells'] as List) {
      if (raw is! Map) continue;
      var cell = NbCell.fromJson(raw.cast<String, Object?>());
      // Two cells must never share an id.
      if (!seen.add(cell.id)) {
        cell = NbCell(
          type: cell.type,
          source: cell.source,
          outputs: cell.outputs,
          executionCount: cell.executionCount,
          metadata: cell.metadata,
          extra: cell.extra,
        );
        seen.add(cell.id);
      }
      cells.add(cell);
    }
    return NotebookFile(
      cells: cells,
      metadata: (decoded['metadata'] as Map?)?.cast<String, Object?>(),
      minor: (decoded['nbformat_minor'] as num?)?.toInt() ?? 5,
      extra: {
        for (final e in decoded.entries)
          if (!known.contains(e.key)) '${e.key}': e.value,
      },
    );
  }

  final List<NbCell> cells;
  final Json metadata;

  /// Ids need 4.5; an older notebook is written as 4.5 once it has them.
  int minor;
  final Json extra;

  /// Jupyter's own layout: one space of indent, a final newline.
  String toJsonText() {
    if (minor < 5) minor = 5;
    final document = <String, Object?>{
      ...extra,
      'cells': [for (final cell in cells) cell.toJson()],
      'metadata': metadata,
      'nbformat': 4,
      'nbformat_minor': minor,
    };
    return '${const JsonEncoder.withIndent(' ').convert(document)}\n';
  }
}

// -- outputs ---------------------------------------------------------------

/// The text of a MIME bundle entry, which nbformat may keep as lines.
String? mimeText(Json data, String mime) {
  final value = data[mime];
  return switch (value) {
    final String text => text,
    final List<Object?> lines => lines.join(),
    _ => null,
  };
}

/// Adds [text] to the last output when that is a stream of the same name, so
/// a loop that prints a thousand lines is one output, not a thousand.
void appendStream(List<Json> outputs, String name, String text) {
  if (outputs.isNotEmpty) {
    final last = outputs.last;
    if (last['output_type'] == 'stream' && last['name'] == name) {
      last['text'] = _applyReturns('${joinSource(last['text'])}$text');
      return;
    }
  }
  outputs.add({
    'output_type': 'stream',
    'name': name,
    'text': _applyReturns(text),
  });
}

/// A carriage return rewinds the line, which is how progress bars update.
String _applyReturns(String text) {
  if (!text.contains('\r')) return text;
  final lines = text.split('\n');
  return lines
      .map((line) {
        final parts = line.split('\r');
        // A trailing return (nothing after it) leaves what came before.
        return parts.lastWhere((p) => p.isNotEmpty, orElse: () => '');
      })
      .join('\n');
}
