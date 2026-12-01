import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/json.dart';
import '../../ui/topics.dart';
import '../../ui/widgets.dart';
import 'pool_api.dart';
import 'pool_frame.dart';
import 'pool_messages.dart';
import 'pool_util.dart';
import 'pool_widgets.dart';

enum _Tab { read, questions }

enum _Filter { all, todo, mine }

/// One chapter: 1. read the text (EN/TR) with its topic sections, 2. its questions.
///
/// Deep links (the shared topic preview uses them): `?tab=questions&topic=<id>` opens the question list filtered
/// by a topic, `?lang=en|tr#<fragment>` opens the text at a section.
class ChapterPage extends StatelessWidget {
  const ChapterPage({super.key, required this.courseId, required this.chapterId, this.tab, this.topic, this.lang, this.fragment = ''});
  final int courseId;
  final int chapterId;
  final String? tab, topic, lang;
  final String fragment;

  @override
  Widget build(BuildContext context) => PoolPage(
        courseId: courseId,
        title: PmChapter.title,
        builder: (context, me) => _Chapter(me: me, chapterId: chapterId, tab: tab, topic: topic, lang: lang, fragment: fragment),
      );
}

class _Chapter extends StatefulWidget {
  const _Chapter({required this.me, required this.chapterId, this.tab, this.topic, this.lang, required this.fragment});
  final PoolMe me;
  final int chapterId;
  final String? tab, topic, lang;
  final String fragment;
  @override
  State<_Chapter> createState() => _ChapterState();
}

class _ChapterState extends State<_Chapter> {
  Json? _chapter;
  List<Json> _questions = const [];
  String _error = '';
  _Tab _tab = _Tab.read;
  String _lang = preferredLang();
  _Filter _filter = _Filter.all;

  /// Topic filter of the question list and its list (null while loading / without a filter).
  int? _topicId;
  List<Json>? _topicQuestions;

  /// The text of [_lang] cut at its headings, one key per section to scroll to.
  List<DocSection> _sections = const [];
  List<GlobalKey> _keys = const [];
  final _docTop = GlobalKey();

  PoolMe get me => widget.me;

  @override
  void initState() {
    super.initState();
    _tab = widget.tab == 'questions' ? _Tab.questions : _Tab.read;
    _topicId = int.tryParse(widget.topic ?? '');
    _load();
    _loadTopicQuestions();
  }

  @override
  void didUpdateWidget(_Chapter old) {
    super.didUpdateWidget(old);
    // A link to the chapter that is already open (topic preview): follow its parameters.
    if (old.tab != widget.tab) _tab = widget.tab == 'questions' ? _Tab.questions : _Tab.read;
    if (old.topic != widget.topic) {
      _topicId = int.tryParse(widget.topic ?? '');
      _loadTopicQuestions();
    }
    if ((old.fragment != widget.fragment || old.lang != widget.lang) && widget.fragment.isNotEmpty && _chapter != null) {
      _goToFragment(widget.fragment, widget.lang);
    }
  }

  Future<void> _load() async {
    try {
      final id = widget.chapterId;
      final r = await Future.wait<Object>([poolApi.chapter(id), poolApi.chapterQuestions(id)]);
      final c = r[0] as Json, qs = r[1] as List<Json>;
      if (!mounted) return;
      setState(() {
        _error = '';
        _chapter = c;
        _questions = qs;
        _cut();
      });
      if (widget.fragment.isNotEmpty) _goToFragment(widget.fragment, widget.lang);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  /// The question lists again (after writing, answering or deleting a question).
  Future<void> _reloadQuestions() async {
    try {
      final qs = await poolApi.chapterQuestions(widget.chapterId);
      if (!mounted) return;
      setState(() => _questions = qs);
      await _loadTopicQuestions(keep: true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _loadTopicQuestions({bool keep = false}) async {
    final topic = _topicId;
    if (!keep && mounted) setState(() => _topicQuestions = null);
    if (topic == null) return;
    try {
      final list = await poolApi.chapterQuestions(widget.chapterId, topicId: topic);
      if (mounted && topic == _topicId) setState(() => _topicQuestions = list);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  String? _doc(String lang) => lang == 'tr' ? _chapter?.strOrNull('doc_tr') : _chapter?.strOrNull('doc_en');

  void _cut() {
    _sections = splitDocSections(_doc(_lang));
    _keys = [for (final _ in _sections) GlobalKey()];
  }

  List<Topic> get _topics {
    final c = _chapter;
    return c == null ? const [] : Topic.listFromPool(c['topics'], chapterId: c.integer('id'), chapterNumber: c.integer('number'), chapterTitle: c.str('title'));
  }

  /// A #fragment (from the topic preview or a shared link): the language that has the section, the text tab, and
  /// scroll there.
  void _goToFragment(String fragment, String? langParam) {
    var lang = langParam == 'tr' || langParam == 'en' ? langParam! : _lang;
    final other = lang == 'en' ? 'tr' : 'en';
    bool has(String l) => findSection(splitDocSections(_doc(l)), fragment, exactOnly: true) >= 0;
    if (!has(lang) && has(other)) lang = other;
    setState(() {
      if (lang != _lang) {
        _lang = lang;
        _cut();
      }
      _tab = _Tab.read;
    });
    _scrollToSection(fragment);
  }

  /// Scrolls after the next frame (the text may just have been built or switched language).
  void _scrollToSection(String fragment) {
    bool go() {
      if (!mounted) return false;
      final i = findSection(_sections, fragment);
      final target = i < 0 || i >= _keys.length ? null : _keys[i].currentContext;
      if (target == null) return false;
      Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic, alignment: 0.02);
      return true;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!go()) Timer(const Duration(milliseconds: 150), go);
    });
  }

  /// Topic list → its section in the text.
  void _jumpTo(Topic t) {
    setState(() => _tab = _Tab.read);
    _scrollToSection(t.fragment(_lang));
  }

  void _showTopicQuestions(Topic t) {
    setState(() {
      _tab = _Tab.questions;
      _topicId = t.id;
    });
    _loadTopicQuestions();
    _toTop();
  }

  void _clearTopic() {
    setState(() {
      _topicId = null;
      _topicQuestions = null;
    });
  }

  void _setTab(_Tab t) {
    setState(() => _tab = t);
    if (t == _Tab.questions) _toTop();
  }

  void _toTop() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _docTop.currentContext;
        if (mounted && target != null) Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 200), alignment: 0);
      });

  void _setLang(String l) {
    setState(() {
      _lang = l;
      _cut();
    });
    setPreferredLang(l);
  }

  int get _mineCount => _questions.where((q) => q.flag('mine') && q.str('status') != 'REJECTED').length;
  bool get _canWrite => me.staff || ((_chapter?.flag('open') ?? false) && _mineCount < me.target);

  List<Json> get _shown => [
        for (final q in _topicQuestions ?? (_topicId == null ? _questions : const <Json>[]))
          if (switch (_filter) {
            _Filter.mine => q.flag('mine'),
            _Filter.todo => q.str('status') == 'APPROVED' && !q.flag('mine') && !q.flag('attempted'),
            _Filter.all => true,
          })
            q,
      ];

  /// Students open their own questions and approved ones. Staff open everything.
  bool _canOpen(Json q) => q.flag('mine') || q.str('status') == 'APPROVED' || me.staff;

  Future<void> _open(String path) async {
    await context.push(path);
    if (mounted) await _reloadQuestions();
  }

  @override
  Widget build(BuildContext context) {
    final ch = _chapter;
    if (ch == null) {
      return _error.isEmpty
          ? const LoadingView()
          : ErrorView(
              message: _error,
              onRetry: () {
                setState(() => _error = '');
                _load();
              });
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(ch.str('title'), key: _docTop, style: context.text.headlineSmall),
      const SizedBox(height: 12),
      ChoiceTabs<_Tab>(
        items: [(_Tab.read, PmChapter.read), (_Tab.questions, PmChapter.questions(_questions.length))],
        selected: _tab,
        onSelected: _setTab,
      ),
      const SizedBox(height: 14),
      if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: Notice(_error, tone: Tone.danger)),
      if (_tab == _Tab.read) ..._read() else ..._questionList(ch),
    ]);
  }

  List<Widget> _read() {
    final topics = _topics;
    return [
      if (topics.isNotEmpty) ...[
        SectionCard(
          title: PmChapter.topicsTitle,
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final t in topics)
              Row(children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _jumpTo(t),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                      child: Text(t.heading(_lang), style: context.text.bodyMedium!.copyWith(color: context.sis.primary, fontWeight: FontWeight.w500)),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _showTopicQuestions(t),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: context.sis.muted, textStyle: context.text.labelMedium),
                  child: const Text(PmChapter.topicQuestions),
                ),
              ]),
          ]),
        ),
        const SizedBox(height: 14),
      ],
      Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(PmChapter.language, style: context.text.bodySmall),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'tr', label: Text('Türkçe'))],
          selected: {_lang},
          onSelectionChanged: (s) => _setLang(s.first),
        ),
      ]),
      const SizedBox(height: 12),
      if (_sections.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(PmChapter.notReady, style: context.text.bodyMedium!.copyWith(color: context.sis.muted)),
        )
      else
        SectionCard(
          padding: EdgeInsets.symmetric(horizontal: context.isCompact ? 14 : 22, vertical: 14),
          child: SelectionArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < _sections.length; i++)
                KeyedSubtree(key: _keys[i], child: DocHtml(_sections[i].markdown, onAnchor: _scrollToSection)),
            ]),
          ),
        ),
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: () => _setTab(_Tab.questions),
          icon: const Icon(Icons.arrow_forward, size: 18),
          iconAlignment: IconAlignment.end,
          label: const Text(PmChapter.toQuestions),
        ),
      ),
    ];
  }

  List<Widget> _questionList(Json ch) {
    final shown = _shown;
    final topicId = _topicId;
    Topic? filterTopic;
    for (final t in _topics) {
      if (t.id == topicId) filterTopic = t;
    }
    return [
      Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
        ChoiceTabs<_Filter>(
          items: [
            (_Filter.all, PmChapter.all),
            if (!me.staff) ...[(_Filter.todo, PmChapter.todo), (_Filter.mine, PmChapter.mine)],
          ],
          selected: _filter,
          onSelected: (f) => setState(() => _filter = f),
        ),
        if (_canWrite)
          FilledButton.icon(
            onPressed: () => _open('${me.base}/chapters/${ch.integer('id')}/new'),
            icon: const Icon(Icons.add, size: 18),
            label: const Text(PmChapter.write),
          ),
      ]),
      if (topicId != null) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(PmChapter.filteredBy, style: context.text.bodySmall),
          InputChip(
            label: Text(filterTopic?.heading(_lang) ?? '#$topicId'),
            onDeleted: _clearTopic,
            deleteButtonTooltipMessage: PmChapter.clearFilter,
            selected: true,
          ),
        ]),
      ],
      if (!me.staff) ...[
        const SizedBox(height: 10),
        Text(
          [PmChapter.wrote(_mineCount, me.target), if (!ch.flag('open')) PmChapter.closed, PmChapter.readFirst].join(' '),
          style: context.text.bodySmall,
        ),
      ],
      const SizedBox(height: 12),
      if (topicId != null && _topicQuestions == null && _error.isEmpty)
        const LoadingView()
      else if (shown.isEmpty)
        const EmptyView(message: PmChapter.empty, icon: Icons.quiz_outlined),
      for (final q in shown)
        TapCard(
          onTap: _canOpen(q) ? () => _open('${me.base}/questions/${q.integer('id')}') : null,
          child: _QuestionItem(q: q, staff: me.staff),
        ),
    ];
  }
}

class _QuestionItem extends StatelessWidget {
  const _QuestionItem({required this.q, required this.staff});
  final Json q;
  final bool staff;

  @override
  Widget build(BuildContext context) {
    final topics = Topic.listFromPool(q['topics']);
    final status = q.str('status');
    final mine = q.flag('mine');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(q.str('stem'), style: context.text.bodyLarge),
      if (topics.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: TopicChips(topics)),
      const SizedBox(height: 8),
      MetaRow(children: [
        Text('#${q.integer('id')}', style: mono(context, size: 12, color: context.sis.muted)),
        if (mine) const Pill(PmChapter.mine, tone: Tone.info) else Text('${PmChapter.by} ${q.str('author')}'),
        if (status != 'APPROVED')
          StatusBadge(status)
        else if (!mine && !staff)
          if (!q.flag('attempted'))
            const Pill(PmChapter.notAnswered)
          else if (q.flag('my_correct'))
            const Pill(PmChapter.right, tone: Tone.success, icon: Icons.check)
          else
            const Pill(PmChapter.wrong, tone: Tone.danger, icon: Icons.close),
        if (q.integer('comments') > 0) CommentCount(q.integer('comments')),
      ]),
    ]);
  }
}
