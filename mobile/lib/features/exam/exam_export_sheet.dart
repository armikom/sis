import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/platform.dart' as platform;
import '../../core/store.dart';
import '../../ui/widgets.dart';
import 'exam_api.dart';
import 'export_logic.dart';
import 'models.dart';

const _storageKey = 'yoklama.examExport';

/// Column picker for the grade CSV: choose columns, put them in order; only those are written.
Future<void> showExamExportSheet(BuildContext context, {required Exam exam, required List<RosterEntry> roster, required List<ExamResult> results}) =>
    showAdaptiveSheet<void>(context, title: 'Not dışa aktar (CSV)', maxWidth: 760, builder: (_) => _ExportForm(exam: exam, roster: roster, results: results));

class _ExportForm extends StatefulWidget {
  const _ExportForm({required this.exam, required this.roster, required this.results});
  final Exam exam;
  final List<RosterEntry> roster;
  final List<ExamResult> results;
  @override
  State<_ExportForm> createState() => _ExportFormState();
}

class _ExportFormState extends State<_ExportForm> {
  late final List<ExportColumn> _columns = availableColumns(widget.exam);
  late final Map<String, ExportColumn> _byKey = {for (final c in _columns) c.key: c};
  List<String> _selected = const [];
  ExportOptions _options = defaultExportOptions;
  String? _error;

  @override
  void initState() {
    super.initState();
    List<String>? saved;
    try {
      final j = jsonDecode(Store.get(_storageKey) ?? 'null');
      if (j is Map) {
        if (j['columns'] is List) saved = [for (final k in j['columns'] as List) '$k'];
        final o = j['options'];
        if (o is Map) {
          _options = ExportOptions(
            separator: o['separator'] == ',' ? ',' : ';',
            includeHeader: o['includeHeader'] is bool ? o['includeHeader'] as bool : true,
            includeMissing: o['includeMissing'] is bool ? o['includeMissing'] as bool : false,
          );
        }
      }
    } catch (_) {
      saved = null;
    }
    _selected = restoreSelection(saved, _columns);
  }

  String get _csv => buildCsv(widget.exam, widget.roster, widget.results, _selected, _options);

  void _add(String key) => setState(() => _selected = _selected.contains(key) ? _selected : [..._selected, key]);
  void _remove(String key) => setState(() => _selected = _selected.where((k) => k != key).toList());
  void _addKind(String kind) {
    final keys = _columns.where((c) => c.group == 'question' && c.key.endsWith(kind)).map((c) => c.key);
    setState(() => _selected = [..._selected, ...keys.where((k) => !_selected.contains(k))]);
  }

  Future<void> _download() async {
    setState(() => _error = null);
    try {
      await Store.set(
          _storageKey,
          jsonEncode({
            'columns': _selected,
            'options': {'separator': _options.separator, 'includeHeader': _options.includeHeader, 'includeMissing': _options.includeMissing},
          }));
      await platform.saveFile(exportFilename(widget.exam), Uint8List.fromList(utf8.encode(_csv)), 'text/csv;charset=utf-8');
      if (mounted) showToast(context, 'CSV kaydedildi.');
    } catch (e) {
      if (mounted) setState(() => _error = 'Dosya kaydedilemedi.');
    }
  }

  /// The server's own CSV: every student with a result, all questions (GET /api/exams/{id}/results.csv).
  Future<void> _downloadServerCsv() async {
    setState(() => _error = null);
    try {
      final bytes = await api.getBytes(examCsvUrl(widget.exam.id));
      final title = asciiSlug(widget.exam.title);
      await platform.saveFile('sonuclar_${title.isNotEmpty ? title : widget.exam.id}.csv', bytes, 'text/csv;charset=utf-8');
      if (mounted) showToast(context, 'CSV kaydedildi.');
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Dosya kaydedilemedi.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final unselected = _columns.where((col) => !_selected.contains(col.key)).toList();
    final hasQuestions = _columns.any((col) => col.group == 'question');
    final csv = _selected.isEmpty ? '' : _csv;
    final lines = csv.replaceFirst('﻿', '').split('\r\n');
    final rowCount = lines.length - 1 - (_options.includeHeader ? 1 : 0);

    final available = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Kullanılabilir sütunlar', style: context.text.titleSmall),
      const SizedBox(height: 6),
      Container(
        constraints: const BoxConstraints(minHeight: 72, maxHeight: 240),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: c.paper, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.line)),
        child: unselected.isEmpty
            ? Center(child: Text('Tüm sütunlar seçili.', style: context.text.bodySmall))
            : SingleChildScrollView(
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final col in unselected) ActionChip(avatar: const Icon(Icons.add, size: 16), label: Text(col.label), onPressed: () => _add(col.key)),
                ]),
              ),
      ),
      if (hasQuestions) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(onPressed: () => _addKind('a'), child: const Text('Tüm cevaplar')),
          OutlinedButton(onPressed: () => _addKind('p'), child: const Text('Tüm soru puanları')),
        ]),
      ],
    ]);

    final chosen = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('Dışa aktarılacak (${_selected.length})', style: context.text.titleSmall)),
        if (_selected.isNotEmpty) TextButton(onPressed: () => setState(() => _selected = const []), child: const Text('Temizle')),
      ]),
      const SizedBox(height: 6),
      Container(
        constraints: const BoxConstraints(minHeight: 72, maxHeight: 280),
        decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.primary)),
        child: _selected.isEmpty
            ? Center(child: Padding(padding: const EdgeInsets.all(12), child: Text('Soldaki sütunlardan ekleyin.', style: context.text.bodySmall)))
            : ReorderableListView.builder(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.all(6),
                itemCount: _selected.length,
                // onReorderItem reports the index after removal; placeColumn takes the one before it.
                onReorderItem: (from, to) => setState(() => _selected = placeColumn(_selected, _selected[from], to >= from ? to + 1 : to)),
                itemBuilder: (context, i) {
                  final col = _byKey[_selected[i]]!;
                  return Container(
                    key: ValueKey(col.key),
                    margin: const EdgeInsets.only(bottom: 4),
                    decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.line)),
                    child: Row(children: [
                      ReorderableDragStartListener(
                        index: i,
                        child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.drag_indicator, size: 18, color: c.muted)),
                      ),
                      SizedBox(width: 26, child: Text('${i + 1}.', style: mono(context, size: 12, color: c.muted))),
                      Expanded(child: Text(col.label, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium)),
                      IconButton(
                        tooltip: 'Yukarı',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.arrow_upward, size: 16),
                        onPressed: i == 0 ? null : () => setState(() => _selected = placeColumn(_selected, col.key, i - 1)),
                      ),
                      IconButton(
                        tooltip: 'Aşağı',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.arrow_downward, size: 16),
                        onPressed: i == _selected.length - 1 ? null : () => setState(() => _selected = placeColumn(_selected, col.key, i + 2)),
                      ),
                      IconButton(tooltip: 'Çıkar', visualDensity: VisualDensity.compact, icon: Icon(Icons.close, size: 16, color: c.danger), onPressed: () => _remove(col.key)),
                    ]),
                  );
                },
              ),
      ),
    ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('Sütunları ekleyin ve sürükleyerek (ya da oklarla) sıralayın. Yalnızca seçili sütunlar, bu sırayla dışa aktarılır.', style: context.text.bodySmall),
      const SizedBox(height: 12),
      if (context.isCompact) ...[available, const SizedBox(height: 14), chosen] else Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: available), const SizedBox(width: 16), Expanded(child: chosen)]),
      const SizedBox(height: 8),
      CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _options.includeHeader,
        title: const Text('Başlık satırı'),
        onChanged: (v) => setState(() => _options = _options.copyWith(includeHeader: v ?? true)),
      ),
      CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _options.includeMissing,
        title: const Text('Sonucu girilmemiş öğrencileri de ekle'),
        onChanged: (v) => setState(() => _options = _options.copyWith(includeMissing: v ?? false)),
      ),
      const SizedBox(height: 4),
      DropdownButtonFormField<String>(
        initialValue: _options.separator,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Ayırıcı', isDense: true),
        items: const [
          DropdownMenuItem(value: ';', child: Text('Noktalı virgül ; (Excel TR, ondalık virgül)')),
          DropdownMenuItem(value: ',', child: Text('Virgül , (ondalık nokta)')),
        ],
        onChanged: (v) => setState(() => _options = _options.copyWith(separator: v ?? ';')),
      ),
      if (_selected.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('Önizleme ($rowCount satır)', style: context.text.bodySmall),
        const SizedBox(height: 4),
        Container(
          constraints: const BoxConstraints(maxHeight: 140),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: c.paper, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.line)),
          child: SingleChildScrollView(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(lines.take(6).join('\n'), style: mono(context, size: 12, weight: FontWeight.w400)),
            ),
          ),
        ),
      ],
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Notice(_error!, tone: Tone.danger)),
      const SizedBox(height: 14),
      Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
        Tooltip(
          message: 'Sunucunun hazırladığı dosya: sonucu olan her öğrenci, tüm sorularla',
          child: BusyButton(onPressed: _downloadServerCsv, label: 'Tüm sonuçlar (sunucu CSV)', icon: Icons.cloud_download_outlined, outlined: true),
        ),
        BusyButton(onPressed: _selected.isEmpty ? null : _download, label: 'CSV indir', icon: Icons.download_outlined),
      ]),
    ]);
  }
}
