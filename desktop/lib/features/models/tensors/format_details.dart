import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../../components/layout.dart';
import '../../../components/text.dart';
import '../../../theme/theme.dart';
import '../inspector_widgets.dart' show formatCount;

const _maxValue = 500;
const _maxEntries = 2000;

/// A group of format-specific facts, ready to show.
class DetailSection {
  const DetailSection(this.title, this.entries);

  final String title;
  final List<(String, String)> entries;
}

String _text(Object? value) {
  final String text;
  if (value is String) {
    text = value;
  } else if (value is Map &&
      value['length'] is int &&
      value['type'] != null &&
      value.length <= 2) {
    text = 'array of ${value['type']}, ${formatCount(value['length'])} items';
  } else if (value is List && value.every((v) => v is! Map && v is! List)) {
    text = value.take(100).join(', ') + (value.length > 100 ? ', …' : '');
  } else if (value is Map || value is List) {
    text = jsonEncode(value);
  } else {
    text = '$value';
  }
  return text.length > _maxValue ? '${text.substring(0, _maxValue)}…' : text;
}

String _title(String key) => switch (key) {
  'metadata' => 'METADATA',
  'top_level_keys' => 'TOP-LEVEL KEYS',
  'non_tensor_entries' => 'OTHER ENTRIES',
  'members' => 'ARCHIVE MEMBERS',
  'quantization_summary' => 'TENSORS PER TYPE',
  _ => key.replaceAll('_', ' ').toUpperCase(),
};

/// Sorts `format_details` into sections: single facts first, then one section
/// per map or list.
List<DetailSection> formatSections(Map<String, Object?> details) {
  final general = <(String, String)>[];
  final sections = <DetailSection>[];
  for (final MapEntry(:key, :value) in details.entries) {
    final label = key.replaceAll('_', ' ');
    if (value is Map && value.isNotEmpty) {
      sections.add(
        DetailSection(_title(key), [
          for (final e in value.entries.take(_maxEntries))
            ('${e.key}', _text(e.value)),
        ]),
      );
    } else if (value is List && value.isNotEmpty) {
      sections.add(
        DetailSection(_title(key), [
          for (final (i, item) in value.take(_maxEntries).indexed)
            ('$i', _text(item)),
        ]),
      );
    } else if (value != null && value is! Map && value is! List) {
      general.add((label, _text(value)));
    }
  }
  return [
    if (general.isNotEmpty) DetailSection('GENERAL', general),
    ...sections,
  ];
}

/// Searchable, virtualized list of the format facts.
class FormatDetailsPanel extends StatefulWidget {
  const FormatDetailsPanel({super.key, required this.details});

  final Map<String, Object?> details;

  @override
  State<FormatDetailsPanel> createState() => _FormatDetailsPanelState();
}

class _FormatDetailsPanelState extends State<FormatDetailsPanel> {
  late final _sections = formatSections(widget.details);
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final needle = _query.trim().toLowerCase();
    // A section title is a String row, a fact a record.
    final rows = <Object>[];
    for (final section in _sections) {
      final matches = [
        for (final (key, value) in section.entries)
          if (needle.isEmpty ||
              key.toLowerCase().contains(needle) ||
              value.toLowerCase().contains(needle))
            (key, value),
      ];
      if (matches.isNotEmpty) rows.addAll([section.title, ...matches]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: CompactTextField(
            fieldKey: const ValueKey('detail-search'),
            prefixIcon: Icons.search_rounded,
            hintText: 'Search keys and values',
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: T(
              _sections.isEmpty
                  ? 'The worker reported no format-specific details.'
                  : 'Nothing matches the search.',
              size: 12,
              color: p.muted,
              maxLines: 3,
            ),
          )
        else
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              itemCount: rows.length,
              itemBuilder: (context, index) => switch (rows[index]) {
                (final String key, final String value) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 2,
                        child: MonoText(
                          key,
                          size: 11,
                          color: p.muted,
                          maxLines: 2,
                          softWrap: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 3,
                        child: MonoText(
                          value,
                          size: 11,
                          color: p.text,
                          maxLines: 6,
                          softWrap: true,
                        ),
                      ),
                    ],
                  ),
                ),
                final title => Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: T(
                    '$title',
                    size: 10.5,
                    weight: FontWeight.w700,
                    color: p.muted,
                    letterSpacing: 0.7,
                  ),
                ),
              },
            ),
          ),
      ],
    );
  }
}
