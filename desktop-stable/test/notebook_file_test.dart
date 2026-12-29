import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_file.dart';

const _sample = '''
{
 "cells": [
  {"cell_type": "markdown", "id": "a1", "metadata": {}, "source": ["# Title\\n", "text"]},
  {"cell_type": "code", "id": "b2", "metadata": {"tags": ["x"]}, "execution_count": 3,
   "source": "print(1)\\nprint(2)",
   "outputs": [
     {"output_type": "stream", "name": "stdout", "text": ["1\\n", "2\\n"]},
     {"output_type": "execute_result", "execution_count": 3, "metadata": {},
      "data": {"text/plain": ["3"], "image/png": "AAAA"}}
   ],
   "future_field": 42},
  {"cell_type": "raw", "id": "c3", "metadata": {}, "source": []}
 ],
 "metadata": {"kernelspec": {"name": "python3", "display_name": "Python 3"}, "custom": [1, 2]},
 "nbformat": 4,
 "nbformat_minor": 5,
 "top_level_extra": true
}''';

void main() {
  test('a notebook is read, and written back with nothing lost', () {
    final notebook = NotebookFile.parse(_sample);
    expect(notebook.cells.map((c) => c.type), ['markdown', 'code', 'raw']);
    expect(notebook.cells[0].source, '# Title\ntext');
    expect(notebook.cells[1].source, 'print(1)\nprint(2)');
    expect(notebook.cells[1].executionCount, 3);
    expect(notebook.cells[1].outputs, hasLength(2));
    expect(
      mimeText(notebook.cells[1].outputs[1]['data']! as Json, 'text/plain'),
      '3',
    );

    final again = jsonDecode(notebook.toJsonText()) as Map<String, dynamic>;
    final original = jsonDecode(_sample) as Map<String, dynamic>;
    expect(again['top_level_extra'], true);
    expect(again['metadata'], original['metadata']);
    expect(again['nbformat'], 4);
    final code = (again['cells'] as List)[1] as Map<String, dynamic>;
    expect(code['future_field'], 42);
    expect(code['metadata'], {
      'tags': ['x'],
    });
    expect(code['source'], ['print(1)\n', 'print(2)']);
    expect(code['outputs'], hasLength(2));
    // Markdown cells carry no outputs.
    expect((again['cells'] as List)[0], isNot(contains('outputs')));
    expect(notebook.toJsonText().endsWith('\n'), isTrue);
  });

  test('what is not a notebook is refused in words', () {
    expect(
      () => NotebookFile.parse('nope'),
      throwsA(
        isA<FormatException>().having((e) => e.message, 'm', contains('JSON')),
      ),
    );
    expect(
      () => NotebookFile.parse('{"a": 1}'),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'm',
          contains('not a Jupyter'),
        ),
      ),
    );
    expect(
      () => NotebookFile.parse('{"cells": [], "nbformat": 3}'),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'm',
          contains('format 4'),
        ),
      ),
    );
  });

  test('cells without ids get them, and duplicates are told apart', () {
    final notebook = NotebookFile.parse(
      '{"nbformat": 4, "nbformat_minor": 2, "metadata": {}, "cells": ['
      '{"cell_type": "code", "source": "a", "outputs": []},'
      '{"cell_type": "code", "id": "same", "source": "b"},'
      '{"cell_type": "code", "id": "same", "source": "c"}]}',
    );
    final ids = notebook.cells.map((c) => c.id).toList();
    expect(ids.toSet(), hasLength(3));
    expect(ids.every((id) => id.isNotEmpty), isTrue);
    expect(jsonDecode(notebook.toJsonText())['nbformat_minor'], 5);
  });

  test('source is split into lines that keep their ends', () {
    expect(splitSource(''), isEmpty);
    expect(splitSource('a'), ['a']);
    expect(splitSource('a\nb\n'), ['a\n', 'b\n']);
    expect(splitSource('a\n\nb'), ['a\n', '\n', 'b']);
    expect(joinSource(splitSource('x\ny\n')), 'x\ny\n');
  });

  test('consecutive prints join, and a carriage return rewinds the line', () {
    final outputs = <Json>[];
    appendStream(outputs, 'stdout', 'a\n');
    appendStream(outputs, 'stdout', 'b\n');
    appendStream(outputs, 'stderr', 'e');
    appendStream(outputs, 'stdout', '10%\r50%\r100%');
    expect(outputs, hasLength(3));
    expect(outputs[0]['text'], 'a\nb\n');
    expect(outputs[2]['text'], '100%');
  });

  test('a blank notebook is valid and has a Python kernel spec', () {
    final blank = NotebookFile.blank();
    final back = NotebookFile.parse(blank.toJsonText());
    expect(back.cells, hasLength(1));
    expect(back.metadata['kernelspec'], isA<Map>());
  });
}
