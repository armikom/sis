import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api.dart';
import '../../../core/json.dart';
import '../../../ui/widgets.dart';
import '../pool_api.dart';
import '../pool_frame.dart';
import '../pool_messages.dart';

/// Staff: chapter texts (Markdown, EN/TR), number (the order), open/closed, plus adding and deleting chapters.
class ChaptersAdminPage extends StatelessWidget {
  const ChaptersAdminPage({super.key, required this.courseId});
  final int courseId;
  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: courseId,
        title: PmChapters.title,
        section: PoolSection.chapterTexts,
        staffOnly: true,
        builder: (context, me) => _ChaptersAdmin(me: me),
      );
}

/// The editable copy of one chapter.
class _Edit {
  _Edit(Json c)
      : id = c.integer('id'),
        number = TextEditingController(text: '${c.integer('number')}'),
        title = TextEditingController(text: c.str('title')),
        en = TextEditingController(text: c.str('doc_en')),
        tr = TextEditingController(text: c.str('doc_tr')),
        open = c.flag('open'),
        savedTitle = c.str('title'),
        topics = c.list('topics');
  final int id;
  final TextEditingController number, title, en, tr;
  bool open;
  String savedTitle;
  List<Json> topics;

  int get order => int.tryParse(number.text.trim()) ?? 0;

  void dispose() {
    for (final c in [number, title, en, tr]) {
      c.dispose();
    }
  }
}

class _ChaptersAdmin extends StatefulWidget {
  const _ChaptersAdmin({required this.me});
  final PoolMe me;
  @override
  State<_ChaptersAdmin> createState() => _ChaptersAdminState();
}

class _ChaptersAdminState extends State<_ChaptersAdmin> {
  List<_Edit> _chapters = [];
  bool _loaded = false;
  String _error = '';
  int? _saved, _saving, _syncing, _synced;
  bool _busy = false;
  final _newNumber = TextEditingController(text: '1');
  final _newTitle = TextEditingController();
  bool _newOpen = true;

  int get _courseId => widget.me.courseId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _chapters) {
      c.dispose();
    }
    _newNumber.dispose();
    _newTitle.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await poolApi.chapters(_courseId);
      final full = await Future.wait([for (final c in list) poolApi.chapter(c.integer('id'))]);
      if (!mounted) return;
      final old = _chapters;
      setState(() {
        _chapters = [for (final c in full) _Edit(c)];
        var max = 0;
        for (final c in full) {
          if (c.integer('number') > max) max = c.integer('number');
        }
        _newNumber.text = '${max + 1}';
        _newTitle.clear();
        _newOpen = true;
      });
      for (final c in old) {
        c.dispose();
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
    if (mounted) setState(() => _loaded = true);
  }

  /// Reads a Markdown / text file into one of the two texts.
  Future<void> _readFile(TextEditingController target) async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['md', 'markdown', 'txt']);
      if (files.isEmpty) return;
      final bytes = await files.first.xFile.readAsBytes();
      if (!mounted) return;
      setState(() => target.text = utf8.decode(bytes, allowMalformed: true));
    } catch (_) {
      if (mounted) showToast(context, 'The file could not be read. / Dosya okunamadı.', error: true);
    }
  }

  Future<void> _save(_Edit c) async {
    setState(() {
      _error = '';
      _saved = null;
      _saving = c.id;
    });
    try {
      await poolApi.updateChapter(_courseId, c.id, {'number': c.order, 'title': c.title.text, 'doc_en': c.en.text, 'doc_tr': c.tr.text, 'open': c.open});
      // The server re-derives the topics from the new text: show what it has now.
      Json? fresh;
      try {
        fresh = await poolApi.chapter(c.id);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _saved = c.id;
        c.savedTitle = c.title.text;
        if (fresh != null && fresh['topics'] is List) c.topics = fresh.list('topics');
        // A new number moves the chapter.
        _chapters.sort((a, b) => a.order.compareTo(b.order));
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
    if (mounted) setState(() => _saving = null);
  }

  /// Re-derives the chapter's topics from its numbered headings (as saved on the server).
  Future<void> _sync(_Edit c) async {
    setState(() {
      _error = '';
      _syncing = c.id;
    });
    try {
      final topics = await poolApi.syncTopics(_courseId, c.id);
      if (mounted) {
        setState(() {
          c.topics = topics;
          _synced = c.id;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
    if (mounted) setState(() => _syncing = null);
  }

  Future<void> _create() async {
    final number = int.tryParse(_newNumber.text.trim());
    final title = _newTitle.text.trim();
    if (number == null || title.isEmpty) {
      setState(() => _error = 'Write the number and the title. / Numarayı ve başlığı yazın.');
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await poolApi.createChapter(_courseId, {'number': number, 'title': title, 'open': _newOpen});
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _remove(_Edit c) async {
    if (!await confirmDialog(context, title: PmChapters.deleteConfirm(c.savedTitle), confirmLabel: PmQuestion.delete, cancelLabel: PmReview.cancel, danger: true)) return;
    setState(() => _error = '');
    try {
      await poolApi.deleteChapter(_courseId, c.id);
      if (!mounted) return;
      setState(() => _chapters.remove(c));
      c.dispose();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(PmChapters.intro, style: context.text.bodySmall),
        const SizedBox(height: 4),
        Text(PmChapters.topicsHint, style: context.text.bodySmall),
        const SizedBox(height: 12),
        if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: Notice(_error, tone: Tone.danger)),
        if (!_loaded)
          const LoadingView()
        else if (_chapters.isEmpty)
          const EmptyView(message: PmChapters.empty, icon: Icons.article_outlined),
        for (final c in _chapters) _chapterCard(c),
        const Eyebrow(PmChapters.newTitle),
        SectionCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _numberAndTitle(_newNumber, _newTitle, onSubmitted: _create),
            _openSwitch(_newOpen, (v) => setState(() => _newOpen = v)),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(onPressed: _busy ? null : _create, icon: const Icon(Icons.add, size: 18), label: const Text(PmChapters.create)),
            ),
          ]),
        ),
      ]);

  Widget _numberAndTitle(TextEditingController number, TextEditingController title, {VoidCallback? onSubmitted}) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 118,
          child: TextField(
            controller: number,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
            style: mono(context, size: 15),
            decoration: const InputDecoration(labelText: PmChapters.number),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: title,
            maxLength: 300,
            decoration: const InputDecoration(labelText: PmChapters.titleLabel, counterText: ''),
            onSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
          ),
        ),
      ]);

  Widget _openSwitch(bool value, ValueChanged<bool> onChanged) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: value,
        onChanged: onChanged,
        title: Text(PmChapters.canSend, style: context.text.bodyMedium),
      );

  Widget _doc(String label, TextEditingController c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 10),
        Wrap(spacing: 8, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(label, style: context.text.titleSmall),
          TextButton.icon(
            onPressed: () => _readFile(c),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact, textStyle: context.text.labelMedium),
            icon: const Icon(Icons.upload_file, size: 17),
            label: const Text(PmChapters.loadFile),
          ),
        ]),
        const SizedBox(height: 4),
        TextField(
          controller: c,
          minLines: 8,
          maxLines: 18,
          style: TextStyle(fontFamily: 'PlexMono', fontSize: 13, height: 1.45, color: context.sis.ink),
          decoration: const InputDecoration(hintText: '# …'),
        ),
      ]);

  Widget _chapterCard(_Edit c) {
    final muted = context.sis.muted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: PageStorageKey('chapter-edit-${c.id}'),
            maintainState: true,
            title: Text(c.savedTitle, style: context.text.titleMedium),
            subtitle: Text(
              '${PmChapters.chars(c.en.text.length, c.tr.text.length)} · ${c.open ? PmChapters.open : PmChapters.closed} · ${PmChapters.topics(c.topics.length)}',
              style: context.text.bodySmall,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _numberAndTitle(c.number, c.title),
              _openSwitch(c.open, (v) => setState(() => c.open = v)),
              _doc(PmChapters.en, c.en),
              _doc(PmChapters.tr, c.tr),
              const SizedBox(height: 14),
              Text(PmChapters.topics(c.topics.length), style: context.text.titleSmall),
              const SizedBox(height: 6),
              if (c.topics.isEmpty)
                Text(PmChapters.noTopics, style: context.text.bodySmall)
              else
                Container(
                  decoration: BoxDecoration(border: Border.all(color: context.sis.line), borderRadius: BorderRadius.circular(10)),
                  child: Column(children: [
                    for (var i = 0; i < c.topics.length; i++) ...[
                      if (i > 0) const Divider(),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox(width: 30, child: Text('${c.topics[i].integer('number')}', style: mono(context, size: 13, color: muted))),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(c.topics[i].str('title_en').isEmpty ? '—' : c.topics[i].str('title_en'), style: context.text.bodyMedium),
                              Text(c.topics[i].str('title_tr').isEmpty ? '—' : c.topics[i].str('title_tr'), style: context.text.bodySmall),
                            ]),
                          ),
                        ]),
                      ),
                    ],
                  ]),
                ),
              const SizedBox(height: 8),
              Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                OutlinedButton.icon(
                  onPressed: _syncing == c.id ? null : () => _sync(c),
                  icon: const Icon(Icons.sync, size: 17),
                  label: const Text(PmChapters.sync),
                ),
                if (_synced == c.id) Text(PmChapters.synced(c.topics.length), style: context.text.bodySmall),
              ]),
              const SizedBox(height: 14),
              Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  FilledButton(onPressed: _saving == c.id ? null : () => _save(c), child: const Text(PmChapters.save)),
                  if (_saved == c.id) Text(PmChapters.saved, style: context.text.bodySmall!.copyWith(color: context.sis.success)),
                ]),
                TextButton.icon(
                  onPressed: () => _remove(c),
                  style: TextButton.styleFrom(foregroundColor: context.sis.danger),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text(PmChapters.delete),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
