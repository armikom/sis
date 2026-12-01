import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/store.dart';
import '../../ui/html.dart';
import '../../ui/widgets.dart';
import 'entry_draft.dart';
import 'entry_logic.dart';
import 'exam_api.dart';
import 'models.dart';

const _unsaved = 'Kaydedilmemiş değişiklikler var. Kaydetmeden devam edilsin mi?';

/// Server copy of the drafts: send after typing pauses; retry later after a network/server error.
const _syncDelay = Duration(milliseconds: 1500);
const _syncRetry = Duration(seconds: 15);
const _soundKey = 'yoklama.examEntry.sound';

/// Leaving the entry screen with unsaved entries asks first (the route's `onExit` calls this).
/// One open entry screen per exam registers itself here.
class ExamEntryGuard {
  ExamEntryGuard._();
  static final _guards = <int, Future<bool> Function()>{};

  static Future<bool> canLeave(int examId) async => await _guards[examId]?.call() ?? true;
}

/// Fast answer-entry tool (docs/11-EXAMS.md §4.2): pick a student, type the answer sheet, save, next student.
/// State logic lives in entry_logic.dart; drafts in entry_draft.dart. `?student=` opens a student.
class ExamEntryPage extends StatefulWidget {
  const ExamEntryPage({super.key, required this.examId, this.student});
  final int examId;
  final String? student;
  @override
  State<ExamEntryPage> createState() => _ExamEntryPageState();
}

class _ExamEntryPageState extends State<ExamEntryPage> with WidgetsBindingObserver {
  Exam? _exam;
  List<ExamQuestion> _questions = const [];
  List<Run> _runs = const [];
  Map<int, ExamGroup> _groupsById = const {};
  List<RosterEntry> _roster = const [];
  List<ExamResult> _results = const [];

  /// Students added via the "not in roster" form (or a URL number nobody knows yet).
  List<RosterEntry> _extras = const [];
  List<StudentRow> _rows = const [];
  bool _loaded = false;
  String? _error;
  bool _saving = false;

  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _listCtl = ScrollController();

  /// Highlighted index in the filtered rows (-1 = none), driven by the search box arrows.
  int _hl = -1;
  final _manualNo = TextEditingController();
  final _manualName = TextEditingController();
  bool _listOpen = true;
  int? _cue;
  Timer? _cueTimer;

  String? _current;
  Sheet _sheet = emptySheet(0);
  String _baseline = '';
  ({String studentNo, ResultSummary summary})? _saved;

  /// Unsaved sheets kept on the device (entry_draft.dart), keyed by student number.
  Drafts _drafts = {};

  /// Set while the open sheet came from a draft; `changed` = the server result differs from the one it started from.
  ({String studentNo, bool changed, String? by})? _restored;

  /// The last attempt to send drafts to the server failed (they stay on this device and are retried).
  bool _syncError = false;

  /// Student numbers whose draft (or its removal) still has to reach the server.
  final _pendingSync = <String>{};
  Timer? _syncTimer;
  bool _syncing = false;
  bool _internalNav = false;
  Timer? _navTimer;
  bool _soundOn = Store.get(_soundKey) != 'off';

  final _sheetFocus = FocusNode(debugLabel: 'answer sheet');
  final _mainScroll = ScrollController();
  final _qKeys = <int, GlobalKey>{};
  final _ptsCtl = <int, TextEditingController>{};
  final _ptsFocus = <int, FocusNode>{};
  final _txtCtl = <int, TextEditingController>{};

  int get id => widget.examId;
  bool get _dirty => _current != null && sheetSignature(_questions, _sheet) != _baseline;
  List<StudentRow> get _filtered => entryOrder(filterStudents(_rows, _search.text));

  StudentRow? get _currentRow {
    for (final r in _rows) {
      if (r.studentNo == _current) return r;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ExamEntryGuard._guards[id] = _confirmLeave;
    _sheetFocus.addListener(_onFocusChange);
    _load();
  }

  void _onFocusChange() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(ExamEntryPage old) {
    super.didUpdateWidget(old);
    // URL → selection (back/forward). In-page selection sets `_current` first, so this is a no-op then.
    if (old.student != widget.student && _loaded) _applyUrlStudent(_urlStudent);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _flushDrafts();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (ExamEntryGuard._guards[id] == _confirmLeave) ExamEntryGuard._guards.remove(id);
    _cueTimer?.cancel();
    _syncTimer?.cancel();
    _navTimer?.cancel();
    _flushDrafts(); // leaving the screen: send what is still pending right away
    _search.dispose();
    _searchFocus.dispose();
    _listCtl.dispose();
    _manualNo.dispose();
    _manualName.dispose();
    _sheetFocus.removeListener(_onFocusChange);
    _sheetFocus.dispose();
    _mainScroll.dispose();
    for (final c in _ptsCtl.values) {
      c.dispose();
    }
    for (final f in _ptsFocus.values) {
      f.dispose();
    }
    for (final c in _txtCtl.values) {
      c.dispose();
    }
    super.dispose();
  }

  String? get _urlStudent {
    final s = (widget.student ?? '').trim();
    return s.isEmpty ? null : s;
  }

  /* ---------- loading ---------- */

  Future<void> _load() async {
    final serverDrafts = fetchDrafts(id).then<List<ExamDraftDto>?>((d) => d).catchError((Object _) => null);
    try {
      final both = await Future.wait<dynamic>([fetchExam(id), fetchResults(id)]);
      final exam = both[0] as Exam;
      String? rosterError;
      var roster = const <RosterEntry>[];
      try {
        roster = await fetchRoster(exam.courseId);
      } catch (e) {
        rosterError = errorText(e);
      }
      final server = await serverDrafts;
      if (!mounted) return;
      _exam = exam;
      _questions = sortQuestions(exam.questions);
      _runs = groupRuns(_questions);
      _groupsById = {for (final g in exam.groups) g.id: g};
      _results = both[1] as List<ExamResult>;
      _roster = roster;
      for (var i = 0; i < _questions.length; i++) {
        _qKeys[i] = GlobalKey();
        if (!_questions[i].isChoice) {
          _ptsCtl[i] = TextEditingController();
          _ptsFocus[i] = FocusNode();
          if (_questions[i].type == 'OPEN') _txtCtl[i] = TextEditingController();
        }
      }
      _loadDrafts(server);
      // Students outside the roster that only exist as a draft are listed again.
      _extras = [for (final e in _drafts.entries) RosterEntry(studentNo: e.key, fullName: e.value.name)];
      _rebuildRows();
      setState(() {
        _loaded = true;
        _error = rosterError;
      });
      _persistDrafts();
      if (_urlStudent != null) _applyUrlStudent(_urlStudent);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  void _rebuildRows() => _rows = buildStudentList(_roster, _results, _extras);

  /* ---------- sheet state ---------- */

  /// Every change of the open sheet goes through here: fields follow, the draft is kept or dropped.
  void _setSheet(Sheet s) {
    _sheet = s;
    _syncFields();
    _afterChange();
  }

  /// Points / answer fields show what the sheet holds (after opening a student, quick points, clearing).
  void _syncFields() {
    for (final e in _ptsCtl.entries) {
      final v = e.key < _sheet.cells.length ? _sheet.cells[e.key].points : '';
      if (e.value.text != v) e.value.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
    }
    for (final e in _txtCtl.entries) {
      final v = e.key < _sheet.cells.length ? _sheet.cells[e.key].text : '';
      if (e.value.text != v) e.value.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
    }
  }

  /// Sheet → draft: keep the open sheet while it differs from the server, drop it once it does not.
  void _afterChange() {
    final no = _current;
    if (no == null || !_loaded) return;
    final dirty = _dirty;
    final d = dirty ? makeDraft(_sheet, _baseline, _currentRow?.fullName) : null;
    final prev = _drafts[no];
    if (!sameContent(prev, d)) {
      _drafts = withDraft(_drafts, no, d);
      _persistDrafts();
      _queueSync(no);
    } else if (prev != null && d != null && prev.active != d.active) {
      // local only, still synced
      _drafts = withDraft(_drafts, no, StudentDraft(base: prev.base, name: prev.name, cells: prev.cells, active: d.active, synced: prev.synced, by: prev.by));
      _persistDrafts();
    }
    if (!dirty && _restored?.studentNo == no) _restored = null;
  }

  /// Draft map → device store.
  void _persistDrafts() {
    if (!_loaded && _exam == null) return;
    final raw = serializeDrafts(_questions, _drafts);
    raw == null ? Store.remove(draftKey(id)) : Store.set(draftKey(id), raw);
  }

  /* ---------- student selection ---------- */

  Future<void> _selectStudent(String no) async {
    if (no == _current) {
      _focusActive();
      return;
    }
    if (!await _confirmDiscard() || !mounted) return;
    setState(() => _open(no));
    _syncUrl(no);
  }

  Future<void> _applyUrlStudent(String? no) async {
    if (no == _current) return;
    if (!await _confirmDiscard() || !mounted) {
      if (mounted) _syncUrl(_current);
      return;
    }
    setState(() => _open(no));
  }

  void _open(String? no) {
    if (no != null && !_rows.any((r) => r.studentNo == no)) {
      _extras = [..._extras, RosterEntry(studentNo: no)];
      _rebuildRows();
    }
    StudentRow? row;
    for (final r in _rows) {
      if (r.studentNo == no) row = r;
    }
    final s = sheetFromResult(_questions, row?.result);
    final base = sheetSignature(_questions, s);
    final draft = no == null ? null : _drafts[no];
    _current = no;
    _baseline = base;
    _restored = draft != null && no != null ? (studentNo: no, changed: draft.base != base, by: draft.by) : null;
    _saved = null;
    _error = null;
    _hl = -1;
    _setSheet(draft != null ? draftSheet(draft) : s);
    if (no != null) {
      _listOpen = false;
      _focusActive();
    }
  }

  void _syncUrl(String? no) {
    // The router asks the leave guard for this change of the query too (a little later): let it pass.
    _internalNav = true;
    _navTimer?.cancel();
    _navTimer = Timer(const Duration(milliseconds: 800), () => _internalNav = false);
    context.replace(Uri(path: '/t/exams/$id/entry', queryParameters: no == null ? null : {'student': no}).toString());
  }

  void _addManual() {
    final no = _manualNo.text.trim();
    if (no.isEmpty) return;
    final name = _manualName.text.trim();
    String prev = '';
    for (final x in _extras) {
      if (x.studentNo == no) prev = x.fullName;
    }
    setState(() {
      _extras = [..._extras.where((x) => x.studentNo != no), RosterEntry(studentNo: no, fullName: name.isNotEmpty ? name : prev)];
      _rebuildRows();
      _manualNo.clear();
      _manualName.clear();
    });
    _selectStudent(no);
  }

  /* ---------- search box ---------- */

  void _onSearchOutcome(SearchOutcome? o) {
    if (o == null) return;
    if (o.open != null) {
      setState(() => _hl = -1);
      _selectStudent(o.open!);
      return;
    }
    setState(() => _hl = o.hl!);
    _revealHighlight();
  }

  KeyEventResult _onSearchKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hk = HardwareKeyboard.instance;
    if (hk.isAltPressed || hk.isControlPressed || hk.isMetaPressed || hk.isShiftPressed) return KeyEventResult.ignored;
    final key = e.logicalKey == LogicalKeyboardKey.arrowDown ? 'ArrowDown' : (e.logicalKey == LogicalKeyboardKey.arrowUp ? 'ArrowUp' : null);
    if (key == null) return KeyEventResult.ignored;
    final o = searchKey(key, _hl, _filtered, _search.text);
    if (o == null) return KeyEventResult.ignored;
    _onSearchOutcome(o);
    return KeyEventResult.handled;
  }

  static const _studentRowHeight = 46.0;

  void _revealHighlight() {
    if (_hl < 0 || !_listCtl.hasClients) return;
    final top = _hl * _studentRowHeight;
    final pos = _listCtl.position;
    if (top < pos.pixels) {
      _listCtl.jumpTo(top);
    } else if (top + _studentRowHeight > pos.pixels + pos.viewportDimension) {
      _listCtl.jumpTo((top + _studentRowHeight - pos.viewportDimension).clamp(0, pos.maxScrollExtent));
    }
  }

  /// After saving the next step is finding a student: focus the search box with its text selected.
  void _focusSearch() {
    final next = nextStudent(_rows, _current);
    setState(() {
      _listOpen = true;
      _hl = next == null ? -1 : _filtered.indexWhere((r) => r.studentNo == next.studentNo);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // On a phone the keyboard would cover the result; the "next student" button is the way on there.
      if (!context.isCompact) {
        _searchFocus.requestFocus();
        _search.selection = TextSelection(baseOffset: 0, extentOffset: _search.text.length);
      }
      _revealHighlight();
    });
  }

  /* ---------- sheet interaction ---------- */

  static String? _keyName(KeyEvent e) {
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) return 'Enter';
    if (k == LogicalKeyboardKey.arrowLeft) return 'ArrowLeft';
    if (k == LogicalKeyboardKey.arrowRight) return 'ArrowRight';
    if (k == LogicalKeyboardKey.arrowUp) return 'ArrowUp';
    if (k == LogicalKeyboardKey.arrowDown) return 'ArrowDown';
    if (k == LogicalKeyboardKey.tab) return 'Tab';
    if (k == LogicalKeyboardKey.backspace) return 'Backspace';
    if (k == LogicalKeyboardKey.space) return ' ';
    final ch = e.character;
    if (ch != null && ch.runes.length == 1 && ch.runes.first > 0x20) return ch;
    final label = k.keyLabel;
    return label.runes.length == 1 ? label : null;
  }

  /// Sheet-level keys: letters, blank, navigation, save. Fields and buttons inside the sheet keep their own keys.
  KeyEventResult _onSheetKey(FocusNode node, KeyEvent e) {
    if (!node.hasPrimaryFocus || (e is! KeyDownEvent && e is! KeyRepeatEvent) || _current == null) return KeyEventResult.ignored;
    final key = _keyName(e);
    if (key == null) return KeyEventResult.ignored;
    final hk = HardwareKeyboard.instance;
    final o = reduceKey(_questions, _sheet, KeyLike(key, ctrl: hk.isControlPressed, meta: hk.isMetaPressed, alt: hk.isAltPressed, shift: hk.isShiftPressed));
    if (!o.handled) return KeyEventResult.ignored;
    final before = _sheet;
    setState(() => _setSheet(o.sheet!));
    _feedback(before, o.sheet!);
    if (o.rejected != null) _flashCue(o.rejected!);
    if (o.save) {
      _save();
      return KeyEventResult.handled;
    }
    _focusActive();
    return KeyEventResult.handled;
  }

  /// Ctrl/⌘+Enter anywhere on the page saves (the sheet handles its own).
  KeyEventResult _onPageKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || _current == null) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final hk = HardwareKeyboard.instance;
    if ((k != LogicalKeyboardKey.enter && k != LogicalKeyboardKey.numpadEnter) || !(hk.isControlPressed || hk.isMetaPressed)) return KeyEventResult.ignored;
    _save();
    return KeyEventResult.handled;
  }

  void _activate(int i, {bool focus = true}) {
    setState(() => _setSheet(setActive(_sheet, i)));
    if (focus) _focusActive();
  }

  void _onBubble(int i, String letter) {
    final before = _sheet;
    setState(() => _setSheet(clickBubble(_questions, before, i, letter)));
    _feedback(before, _sheet);
    _focusActive();
  }

  /// Touch has no Space key: the "–" mark of a row enters an explicit blank (a second tap clears it).
  void _onBlank(int i) {
    final before = _sheet;
    final cell = before.cells[i];
    final next = cell.entered && cell.answer == null ? updateCell(before, i, (_) => const Cell()) : updateCell(before, i, (c) => c.copyWith(entered: true, answer: null));
    setState(() => _setSheet(next.withActive(i)));
    _feedback(before, _sheet);
    _focusActive();
  }

  /// Cue for the CHOICE question whose entry just changed: a click when it matches the key, an alert when not.
  /// (The web client speaks the correct letter; without an audio package the app only signals right / wrong.)
  void _feedback(Sheet before, Sheet after) {
    if (!_soundOn) return;
    var i = -1;
    for (var k = 0; k < before.cells.length && k < after.cells.length; k++) {
      if (before.cells[k] != after.cells[k]) {
        i = k;
        break;
      }
    }
    if (i < 0) return;
    final f = entryFeedback(_questions[i], before.cells[i], after.cells[i]);
    if (f == null) return;
    if (f == 'ok') {
      SystemSound.play(SystemSoundType.click);
      HapticFeedback.selectionClick();
    } else {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.heavyImpact();
    }
  }

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    Store.set(_soundKey, _soundOn ? 'on' : 'off');
  }

  void _onPoints(int i, String value) => setState(() => _setSheet(updateCell(_sheet, i, (c) => c.copyWith(points: value))));

  void _onText(int i, String value) => setState(() => _setSheet(updateCell(_sheet, i, (c) => c.copyWith(text: value))));

  /// Enter in a points field: next question, or save on the last one.
  void _onPointsSubmit(int i) {
    final hk = HardwareKeyboard.instance;
    if (hk.isControlPressed || hk.isMetaPressed || hk.isShiftPressed) return; // Ctrl/⌘+Enter is the page's save key
    if (i >= _questions.length - 1) {
      _save();
    } else {
      _activate(i + 1);
    }
  }

  KeyEventResult _onPointsKey(int i, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hk = HardwareKeyboard.instance;
    if (hk.isAltPressed) return KeyEventResult.ignored;
    final mod = hk.isControlPressed || hk.isMetaPressed;
    final k = e.logicalKey;
    if (!mod && (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown)) {
      _activate(i + (k == LogicalKeyboardKey.arrowUp ? -1 : 1));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      _sheetFocus.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _quickPoints(int i, double value) {
    setState(() => _setSheet(updateCell(_sheet, i, (c) => c.copyWith(points: formatPoints(value)))));
    _activate(i < _questions.length - 1 ? i + 1 : i);
  }

  void _flashCue(int i) {
    _cueTimer?.cancel();
    setState(() => _cue = i);
    HapticFeedback.vibrate();
    _cueTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _cue = null);
    });
  }

  /// Focuses the sheet (CHOICE) or the points field (OPEN/FREE) of the active question and scrolls it into view.
  void _focusActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _current == null) return;
      final i = _sheet.active;
      if (i < 0 || i >= _questions.length) return;
      if (_questions[i].isChoice) {
        if (!_sheetFocus.hasPrimaryFocus) _sheetFocus.requestFocus();
      } else {
        final f = _ptsFocus[i], c = _ptsCtl[i];
        // On a phone the keyboard opens only when the field itself is tapped.
        if (f != null && c != null && !f.hasFocus && !context.isCompact) {
          f.requestFocus();
          c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
        }
      }
      final ctx = _qKeys[i]?.currentContext;
      if (ctx != null) {
        // "nearest": scroll only as far as needed, whichever edge the row is beyond.
        Scrollable.ensureVisible(ctx, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
        Scrollable.ensureVisible(ctx, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
      }
    });
  }

  /* ---------- save / delete ---------- */

  Future<void> _save() async {
    final no = _current;
    final exam = _exam;
    if (no == null || exam == null || _saving) return;
    final qs = _questions;
    final invalid = invalidQuestions(qs, _sheet);
    if (invalid.isNotEmpty) {
      setState(() => _error = 'Geçersiz puan: ${invalid.map((i) => qs[i].printed).join(', ')}. soru');
      _activate(invalid.first);
      return;
    }
    final missing = unenteredChoices(qs, _sheet);
    if (missing.isNotEmpty) {
      final list = missing.take(15).map((i) => qs[i].printed).join(', ') + (missing.length > 15 ? '…' : '');
      final ok = await confirmDialog(context,
          title: 'Girilmeyen sorular var', message: '${missing.length} seçenekli soru girilmedi ($list). Bu sorular boş olarak kaydedilsin mi?', confirmLabel: 'Boş kaydet');
      if (!mounted) return;
      if (!ok) {
        _activate(missing.first);
        return;
      }
      if (_current != no || _saving) return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await saveResult(exam.id, no, buildResultRequest(qs, _sheet, _currentRow?.fullName));
      if (!mounted) return;
      _results = upsertResult(_results, res);
      _rebuildRows();
      if (_current != no) {
        setState(() {});
        return; // switched away while saving
      }
      final s = sheetFromResult(qs, res).withActive(_sheet.active);
      _baseline = sheetSignature(qs, s);
      _saved = (studentNo: no, summary: summarize(qs, exam.totalPoints, res));
      setState(() => _setSheet(s));
      _focusSearch();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteResult() async {
    final no = _current;
    final exam = _exam;
    final row = _currentRow;
    if (no == null || exam == null || row?.result == null) return;
    final ok = await confirmDialog(context,
        title: 'Sonuç silinsin mi?', message: '$no numaralı öğrencinin bu sınavdaki sonucu silinsin mi? Bu işlem geri alınamaz.', confirmLabel: 'Sonucu sil', danger: true);
    if (!ok || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await deleteResult(exam.id, no);
      if (!mounted) return;
      // Keep a non-roster student listed (and selected) after their only trace, the result, is gone.
      if (!row!.inRoster && !_extras.any((x) => x.studentNo == no)) _extras = [..._extras, RosterEntry(studentNo: no, fullName: row.fullName)];
      _results = _results.where((r) => r.studentNo != no).toList();
      _rebuildRows();
      if (_current == no) {
        final s = emptySheet(_questions.length);
        _baseline = sheetSignature(_questions, s);
        _saved = null;
        _setSheet(s);
        _focusActive();
      }
      setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /* ---------- drafts ---------- */

  void _dropDraft(String no) {
    _drafts = withDraft(_drafts, no, null);
    _persistDrafts();
    _queueSync(no);
    _restored = null;
  }

  /// Asks before throwing away unsaved entries; a confirmed discard also removes the stored draft.
  Future<bool> _confirmDiscard() async {
    final no = _current;
    if (!_dirty || no == null) return true;
    if (!await confirmDialog(context, title: 'Kaydedilmedi', message: _unsaved, confirmLabel: 'Devam et', danger: true)) return false;
    if (!mounted) return false;
    // The sheet goes back to the saved state so the draft is not written again on the way out.
    final s = sheetFromResult(_questions, _currentRow?.result);
    _sheet = s;
    _baseline = sheetSignature(_questions, s);
    _dropDraft(no);
    return true;
  }

  /// Leaving the screen (back arrow, another page): asks like a student change does.
  Future<bool> _confirmLeave() async {
    if (_internalNav || !mounted) return true;
    final ok = await _confirmDiscard();
    if (ok) await _flushDrafts();
    return ok;
  }

  /// Back to the saved result (or an empty sheet); the draft is dropped.
  void _discardDraft() {
    final no = _current;
    if (no == null) return;
    final s = sheetFromResult(_questions, _currentRow?.result);
    setState(() {
      _baseline = sheetSignature(_questions, s);
      _dropDraft(no);
      _setSheet(s);
    });
    _focusActive();
  }

  /// This device's drafts merged with the server copy (null = server unreachable: local drafts only).
  void _loadDrafts(List<ExamDraftDto>? server) {
    final local = parseDrafts(Store.get(draftKey(id)), _questions);
    if (server != null) {
      final m = mergeDrafts(local, server, _questions);
      _drafts = m.drafts;
      m.push.forEach(_queueSync);
    } else {
      _drafts = local;
      _syncError = true;
      local.keys.where((no) => local[no]!.synced == null).forEach(_queueSync);
    }
  }

  void _queueSync(String no) {
    _pendingSync.add(no);
    _scheduleSync(_syncDelay);
  }

  void _scheduleSync(Duration d) {
    _syncTimer?.cancel();
    _syncTimer = Timer(d, _flushDrafts);
  }

  /// Sends pending drafts one at a time (PUT, or DELETE once gone), so a removal never overtakes an older PUT.
  Future<void> _flushDrafts() async {
    _syncTimer?.cancel();
    if (_syncing || _pendingSync.isEmpty) return;
    _syncing = true;
    final qs = _questions;
    final nos = _pendingSync.toList();
    _pendingSync.clear();
    var failed = false;
    for (final no in nos) {
      final d = _drafts[no];
      try {
        if (d != null) {
          final updatedAt = await saveDraft(id, no, toServerSheet(qs, d));
          final now = _drafts[no];
          if (now != null && sameContent(now, d)) {
            _drafts = withDraft(_drafts, no, now.withSync(updatedAt, null));
            if (mounted) _persistDrafts();
          }
        } else {
          await deleteDraft(id, no);
        }
      } catch (e) {
        // Rejected requests (validation, access) are not retried; the draft stays on this device.
        final status = e is ApiException ? e.status : 0;
        if (e is! ApiException || status == 0 || status == 408 || status == 429 || status >= 500) {
          failed = true;
          _pendingSync.add(no);
        }
      }
    }
    _syncing = false;
    if (!mounted) return;
    if (_syncError != failed) setState(() => _syncError = failed);
    if (_pendingSync.isNotEmpty) _scheduleSync(failed ? _syncRetry : _syncDelay);
  }

  /* ---------- build ---------- */

  String _pct(double v) => '%${formatPoints((v * 1000).round() / 10)}';

  /// First line of the question's content (rich content first), for the compact row/heading.
  String _summaryOf(ExamQuestion q) {
    if ((q.html ?? '').trim().isNotEmpty) return richSummary(q.html);
    final line = (q.text ?? '').trim().split('\n').first;
    return line.length > 160 ? line.substring(0, 160) : line;
  }

  /// The group whose header belongs right before question i (its first question), else null.
  ExamGroup? _groupHead(int i) {
    final gid = _questions[i].groupId;
    if (gid == null || (i > 0 && _questions[i - 1].groupId == gid)) return null;
    return _groupsById[gid] ?? ExamGroup(id: gid, label: _questions[i].printed.replaceFirst(RegExp(r'[a-zA-Z].*$'), ''));
  }

  String _groupTitle(ExamGroup g) {
    if ((g.html ?? '').trim().isNotEmpty) return richSummary(g.html, 120);
    final line = (g.text ?? '').trim().split('\n').first;
    return line.length > 120 ? line.substring(0, 120) : line;
  }

  @override
  Widget build(BuildContext context) {
    final e = _exam;
    final Widget body;
    if (!_loaded) {
      body = _error != null
          ? ErrorView(
              message: _error!,
              onRetry: () {
                setState(() => _error = null);
                _load();
              })
          : const LoadingView();
    } else if (_questions.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.all(24),
        child: SectionCard(
          child: EmptyView(
            message: 'Bu sınavda henüz soru yok.',
            icon: Icons.quiz_outlined,
            action: FilledButton(onPressed: () => context.push('/t/exams/$id/edit'), child: const Text('Soruları tanımla')),
          ),
        ),
      );
    } else {
      final wide = MediaQuery.sizeOf(context).width >= 900;
      final main = SingleChildScrollView(
        controller: _mainScroll,
        padding: EdgeInsets.fromLTRB(wide ? 8 : 12, 8, wide ? 24 : 12, 48),
        child: _main(),
      );
      body = wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 340, child: Padding(padding: const EdgeInsets.fromLTRB(24, 8, 8, 16), child: _studentsPanel(fill: true))),
              Expanded(child: main),
            ])
          : Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                child: OutlinedButton(
                  onPressed: () => setState(() => _listOpen = !_listOpen),
                  child: Row(children: [
                    Expanded(child: Text('Öğrenciler · ${_rows.where((r) => r.result != null).length}/${_rows.length} girildi')),
                    Icon(_listOpen ? Icons.expand_less : Icons.expand_more, size: 20),
                  ]),
                ),
              ),
              if (_listOpen) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _studentsPanel(fill: false)),
              Expanded(child: main),
            ]);
    }
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onPageKey,
      child: PageScaffold(
        title: 'Cevap girişi',
        subtitle: e == null ? null : '${e.courseCode} · ${e.title} · ${_questions.length} soru · ${formatNumber(e.totalPoints)} puan',
        backTo: '/t/exams/$id',
        actions: [
          if (_syncError)
            Tooltip(
              message: 'Kaydedilmemiş taslaklar sunucuya gönderilemedi; bu cihazda duruyor ve yeniden denenecek',
              child: Pill(context.isCompact ? 'Çevrimdışı taslak' : 'Taslaklar yalnızca bu cihazda', tone: Tone.warning, icon: Icons.cloud_off_outlined),
            ),
        ],
        body: body,
      ),
    );
  }

  /* ---------- students ---------- */

  Widget _studentsPanel({required bool fill}) {
    final c = context.sis;
    final rows = _filtered;
    final list = rows.isEmpty
        ? Padding(padding: const EdgeInsets.all(16), child: Text('Eşleşen öğrenci yok', style: context.text.bodySmall))
        : ListView.builder(
            controller: _listCtl,
            itemExtent: _studentRowHeight,
            itemCount: rows.length,
            itemBuilder: (context, k) => _studentTile(rows[k], k),
          );
    return Container(
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
      padding: const EdgeInsets.all(8),
      child: Column(mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (fill)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
            child: Text('Öğrenciler · ${_rows.where((r) => r.result != null).length}/${_rows.length} girildi', style: context.text.labelMedium),
          ),
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onSearchKey,
          child: TextField(
            controller: _search,
            focusNode: _searchFocus,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(hintText: 'Numara veya ad ara', prefixIcon: Icon(Icons.search, size: 20), isDense: true),
            onChanged: (_) => setState(() => _hl = -1),
            onEditingComplete: () {}, // keep the focus: Enter opens a student
            onSubmitted: (_) => _onSearchOutcome(searchKey('Enter', _hl, _filtered, _search.text)),
          ),
        ),
        const SizedBox(height: 6),
        if (fill) Expanded(child: list) else SizedBox(height: rows.isEmpty ? 56 : (rows.length * _studentRowHeight).clamp(_studentRowHeight, 230).toDouble(), child: list),
        const Divider(height: 16),
        Text('Listede olmayan öğrenci', style: context.text.bodySmall),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            flex: 2,
            child: TextField(
              controller: _manualNo,
              keyboardType: TextInputType.number,
              autocorrect: false,
              decoration: const InputDecoration(hintText: 'Öğrenci no', isDense: true),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _addManual(),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 3,
            child: TextField(controller: _manualName, decoration: const InputDecoration(hintText: 'Ad soyad (isteğe bağlı)', isDense: true), onSubmitted: (_) => _addManual()),
          ),
          const SizedBox(width: 6),
          OutlinedButton(onPressed: _manualNo.text.trim().isEmpty ? null : _addManual, child: const Text('Seç')),
        ]),
      ]),
    );
  }

  Widget _studentTile(StudentRow r, int k) {
    final c = context.sis;
    final selected = r.studentNo == _current;
    final status = studentStatus(r);
    return Material(
      color: selected ? c.primarySoft : Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: k == _hl ? BorderSide(color: c.primary, width: 2) : BorderSide.none),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        canRequestFocus: false,
        onTap: () => _selectStudent(r.studentNo),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            Text(r.studentNo, style: mono(context, size: 13, weight: selected ? FontWeight.w700 : FontWeight.w500)),
            const SizedBox(width: 8),
            Expanded(
              child: Text('${r.fullName.isEmpty ? '—' : r.fullName}${r.inRoster ? '' : ' *'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
            ),
            if (_drafts.containsKey(r.studentNo)) const Padding(padding: EdgeInsets.only(left: 4), child: Tooltip(message: 'Kaydedilmemiş taslak', child: Pill('Taslak', tone: Tone.info))),
            if (r.result != null)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Tooltip(
                  message: studentStatusLabel[status]!,
                  child: Pill('${status == StudentStatus.partial ? 'Eksik · ' : ''}${formatNumber(r.result!.totalPoints)}', tone: status == StudentStatus.partial ? Tone.warning : Tone.success),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  /* ---------- main column ---------- */

  Widget _main() {
    final row = _currentRow;
    if (row == null) return _pickCard();
    final c = context.sis;
    final dirty = _dirty;
    final prog = progress(_questions, _sheet);
    final rs = _restored;
    final summary = row.result == null && prog.entered == 0 ? null : sheetSummary(_questions, _exam?.totalPoints ?? 0, _sheet);
    final shown = _saved != null && _saved!.studentNo == _current && !dirty;
    final next = nextStudent(_rows, _current);
    final q = _sheet.active < _questions.length ? _questions[_sheet.active] : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Notice(_error!, tone: Tone.danger, action: IconButton(tooltip: 'Kapat', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _error = null))),
        ),
      // student bar
      Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, alignment: WrapAlignment.spaceBetween, children: [
        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(row.studentNo, style: mono(context, size: 17, weight: FontWeight.w700)),
          Text(row.fullName, style: context.text.titleMedium),
          if (!row.inRoster) const Pill('Listede yok', tone: Tone.warning),
        ]),
        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: '${prog.entered}/${prog.total}', style: mono(context, weight: FontWeight.w700)),
            const TextSpan(text: ' girildi'),
          ])),
          if (dirty) const Pill('Kaydedilmedi', tone: Tone.warning),
        ]),
        Wrap(spacing: 8, children: [
          if (row.result != null)
            OutlinedButton(onPressed: _saving ? null : _deleteResult, style: OutlinedButton.styleFrom(foregroundColor: c.danger), child: const Text('Sonucu sil')),
          FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Kaydediliyor…' : 'Kaydet')),
        ]),
      ]),
      if (rs != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Notice(
            'Kaydedilmemiş taslak geri yüklendi${(rs.by ?? '').isNotEmpty ? ' (${rs.by})' : ''}; kaydetmeyi unutmayın.'
            '${rs.changed ? ' Bu öğrencinin sonucu taslaktan sonra değişti; kaydederseniz taslaktaki cevaplar geçerli olur.' : ''}',
            tone: rs.changed ? Tone.warning : Tone.info,
            action: TextButton(onPressed: _saving ? null : _discardDraft, child: const Text('Taslağı at')),
          ),
        ),
      if (summary != null) Padding(padding: const EdgeInsets.only(top: 10), child: _resultCard(summary, dirty: dirty, shown: shown, next: next)),
      const SizedBox(height: 10),
      if (q != null)
        Text.rich(
          TextSpan(children: [
            TextSpan(text: 'Soru ${q.printed}', style: const TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(
              text: ' · ${questionTypeLabels[q.type] ?? q.type} · ${formatNumber(q.maxPoints)} p${q.isChoice ? ' · ${q.letters.join('/')}' : ''}',
              style: TextStyle(color: c.muted),
            ),
            if ((q.topic ?? '').isNotEmpty) TextSpan(text: '  ${q.topic}', style: TextStyle(color: c.primary)),
            if (_summaryOf(q).isNotEmpty) TextSpan(text: '  ${_summaryOf(q)}', style: TextStyle(color: c.muted)),
          ]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: context.text.bodyMedium,
        ),
      const SizedBox(height: 6),
      _hint(q),
      const SizedBox(height: 8),
      Focus(
        focusNode: _sheetFocus,
        onKeyEvent: _onSheetKey,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => _sheetFocus.requestFocus(),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _sheetFocus.hasPrimaryFocus ? c.primary : c.line, width: _sheetFocus.hasPrimaryFocus ? 2 : 1),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final run in _runs) run.choice ? _bubbleBlock(run.indices) : _scoreBlock(run.indices),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _hint(ExamQuestion? q) {
    final c = context.sis;
    final toggle = TextButton.icon(
      onPressed: _toggleSound,
      style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: c.muted),
      icon: Icon(_soundOn ? Icons.volume_up_outlined : Icons.volume_off_outlined, size: 16),
      label: Text(_soundOn ? 'Uyarı açık' : 'Uyarı kapalı'),
    );
    final soundTip = Tooltip(message: 'Cevap anahtarı olan seçenekli sorularda doğruysa kısa tık, yanlışsa uyarı sesi / titreşim', child: toggle);
    if (context.isCompact) {
      return Row(children: [
        Expanded(child: Text('Şıkka dokunun; “–” boş bırakır. Aynı şıkka tekrar dokunmak siler.', style: context.text.bodySmall)),
        soundTip,
      ]);
    }
    Widget kbd(String s) => Container(
          margin: const EdgeInsets.symmetric(horizontal: 1),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(color: c.paper, borderRadius: BorderRadius.circular(4), border: Border.all(color: c.line)),
          child: Text(s, style: mono(context, size: 11)),
        );
    Widget t(String s) => Text(s, style: context.text.bodySmall);
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 4, children: [
      kbd('A'), t('–'), kbd('F'), t(' / '), kbd('D'), kbd('Y'), t(' / '), kbd('1'), kbd('0'), t(' (sorunun etiketi) işaretle · '),
      kbd('Boşluk'), t('/'), kbd('-'), t(' boş · '), kbd('⌫'), t(' geri dön ve sil · '),
      kbd('←'), kbd('→'), t('/'), kbd('Tab'), t(' gezin · '), kbd('Enter'), t(' son soruda kaydet · '), kbd('Ctrl/⌘'), t('+'), kbd('Enter'), t(' kaydet'),
      if (!_sheetFocus.hasPrimaryFocus && (q?.isChoice ?? false)) Text(' · yazmak için kağıda tıklayın', style: context.text.bodySmall!.copyWith(color: c.warning, fontWeight: FontWeight.w600)),
      const SizedBox(width: 6),
      soundTip,
    ]);
  }

  Widget _resultCard(ResultSummary s, {required bool dirty, required bool shown, required StudentRow? next}) {
    final c = context.sis;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dirty ? c.warningSoft : c.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dirty ? c.warning : c.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 16, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: formatNumber(s.total), style: mono(context, size: 26, weight: FontWeight.w700)),
            TextSpan(text: ' / ${formatNumber(s.max)}', style: mono(context, size: 15, color: c.muted)),
            if (s.percent != null) TextSpan(text: '   ${_pct(s.percent!)}', style: mono(context, size: 15, weight: FontWeight.w600)),
          ])),
          if (s.choiceCount > 0)
            Text.rich(TextSpan(style: context.text.bodyMedium, children: [
              if (s.pendingKey < s.choiceCount) ...[
                TextSpan(text: 'Doğru ', style: TextStyle(color: c.success)),
                TextSpan(text: '${s.correct}', style: TextStyle(color: c.success, fontWeight: FontWeight.w700)),
                TextSpan(text: '   Yanlış ', style: TextStyle(color: c.danger)),
                TextSpan(text: '${s.wrong}   ', style: TextStyle(color: c.danger, fontWeight: FontWeight.w700)),
              ],
              const TextSpan(text: 'Boş '),
              TextSpan(text: '${s.blank}', style: const TextStyle(fontWeight: FontWeight.w700)),
            ])),
        ]),
        if (s.pendingKey > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('${s.pendingKey} seçenekli sorunun cevap anahtarı yok; bu soruların puanı anahtar girilince hesaplanacak.', style: context.text.bodySmall),
          ),
        if (s.ungraded > 0) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${s.ungraded} açık uçlu/serbest soru puanlanmadı.', style: context.text.bodySmall)),
        if (shown)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: next != null
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: () => _selectStudent(next.studentNo),
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.arrow_forward, size: 18),
                      label: Text('Sonraki öğrenci: ${next.studentNo} ${next.fullName}', overflow: TextOverflow.ellipsis),
                    ),
                  )
                : Text('Sonucu girilmemiş başka liste öğrencisi kalmadı.', style: context.text.bodySmall),
          ),
      ]),
    );
  }

  Widget _pickCard() {
    final next = nextStudent(_rows, _current);
    final draftRows = _rows.where((r) => _drafts.containsKey(r.studentNo)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Notice(_error!, tone: Tone.danger)),
      SectionCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Cevaplarını girmek için listeden bir öğrenci seçin.', style: context.text.bodyLarge),
          if (draftRows.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Kaydedilmemiş taslağı olan öğrenciler:', style: context.text.bodySmall),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final d in draftRows) OutlinedButton(onPressed: () => _selectStudent(d.studentNo), child: Text('${d.studentNo} ${d.fullName}')),
            ]),
          ],
          if (next != null) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
              autofocus: true,
              onPressed: () => _selectStudent(next.studentNo),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.arrow_forward, size: 18),
              label: Text('Başla: ${next.studentNo} ${next.fullName}', overflow: TextOverflow.ellipsis),
            ),
          ],
        ]),
      ),
    ]);
  }

  /* ---------- answer sheet ---------- */

  Widget _groupHeadRow(ExamGroup g) {
    final title = _groupTitle(g);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
      child: Row(children: [
        Text(g.label, style: mono(context, size: 13, weight: FontWeight.w700, color: context.sis.primary)),
        const SizedBox(width: 8),
        Expanded(child: Text(title.isEmpty ? 'Soru grubu' : title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall)),
      ]),
    );
  }

  /// Consecutive CHOICE questions: rows of bubbles in columns read top to bottom, like the paper form.
  Widget _bubbleBlock(List<int> indices) {
    final compact = context.isCompact;
    final size = compact ? 46.0 : 34.0;
    final gap = compact ? 8.0 : 5.0;
    var maxLetters = 2;
    for (final i in indices) {
      final n = _questions[i].letters.length;
      if (n > maxLetters) maxLetters = n;
    }
    final rowWidth = 52 + (maxLetters + 1) * (size + gap) + 16;
    return LayoutBuilder(builder: (context, box) {
      final cols = compact ? 1 : (box.maxWidth / (rowWidth + 12)).floor().clamp(1, 6);
      final perCol = (indices.length / cols).ceil();
      final columns = <Widget>[];
      for (var cI = 0; cI < cols; cI++) {
        final part = indices.skip(cI * perCol).take(perCol).toList();
        if (part.isEmpty) break;
        columns.add(SizedBox(
          width: compact ? box.maxWidth : rowWidth,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final i in part) ...[
              if (_groupHead(i) != null) _groupHeadRow(_groupHead(i)!),
              _bubbleRow(i, size, gap),
            ],
          ]),
        ));
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.start, children: columns),
      );
    });
  }

  Widget _bubbleRow(int i, double size, double gap) {
    final c = context.sis;
    final q = _questions[i];
    final cell = _sheet.cells[i];
    final active = i == _sheet.active;
    final wrong = rowMark(q, cell) == false;
    final cue = _cue == i;
    final summary = [if ((q.topic ?? '').isNotEmpty) q.topic!, if (_summaryOf(q).isNotEmpty) _summaryOf(q)].join(' — ');
    Widget row = AnimatedContainer(
      key: _qKeys[i],
      duration: const Duration(milliseconds: 120),
      margin: EdgeInsets.only(left: q.groupId != null ? 8 : 0, top: 1, bottom: 1),
      padding: EdgeInsets.symmetric(horizontal: 6, vertical: context.isCompact ? 4 : 2),
      decoration: BoxDecoration(
        color: cue ? c.dangerSoft : (active ? c.primarySoft : (wrong ? c.dangerSoft.withValues(alpha: 0.45) : null)),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cue ? c.danger : (active ? c.primary : Colors.transparent), width: 1.5),
      ),
      child: Row(children: [
        SizedBox(
          width: 40,
          child: Text(q.printed, textAlign: TextAlign.right, style: mono(context, size: 13, weight: active ? FontWeight.w700 : FontWeight.w500, color: cell.entered ? c.ink : c.muted)),
        ),
        SizedBox(width: gap + 4),
        for (final l in q.letters) Padding(padding: EdgeInsets.only(right: gap), child: _bubble(i, q, cell, l, size)),
        _blankMark(i, cell, size),
      ]),
    );
    if (summary.isNotEmpty) row = Tooltip(message: summary, waitDuration: const Duration(milliseconds: 700), child: row);
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _activate(i), child: row);
  }

  Widget _bubble(int i, ExamQuestion q, Cell cell, String letter, double size) {
    final c = context.sis;
    final on = cell.entered && cell.answer == letter;
    final mark = bubbleMark(q, cell, letter);
    final Color fill, border, text;
    switch (mark) {
      case BubbleMark.correct:
        fill = c.success;
        border = c.success;
        text = c.surface;
      case BubbleMark.wrong:
        fill = c.danger;
        border = c.danger;
        text = c.surface;
      case BubbleMark.key:
        fill = c.successSoft;
        border = c.success;
        text = c.success;
      case null:
        fill = on ? c.primary : c.surface;
        border = on ? c.primary : c.line;
        text = on ? c.surface : c.ink;
    }
    return Semantics(
      button: true,
      selected: on,
      label: 'Soru ${q.printed} $letter',
      child: Material(
        color: fill,
        shape: CircleBorder(side: BorderSide(color: border, width: mark == BubbleMark.key ? 2 : 1.2)),
        child: InkWell(
          canRequestFocus: false,
          customBorder: const CircleBorder(),
          onTap: () => _onBubble(i, letter),
          child: SizedBox(
            width: size,
            height: size,
            child: Center(child: ExcludeSemantics(child: Text(letter, style: mono(context, size: size > 40 ? 17 : 14, weight: FontWeight.w600, color: text)))),
          ),
        ),
      ),
    );
  }

  Widget _blankMark(int i, Cell cell, double size) {
    final c = context.sis;
    final blank = cell.entered && cell.answer == null;
    return Tooltip(
      message: blank ? 'Boş bırakıldı' : 'Boş bırak',
      child: Material(
        color: blank ? c.ink : Colors.transparent,
        shape: CircleBorder(side: BorderSide(color: blank ? c.ink : c.line, width: 1.2, style: blank ? BorderStyle.solid : BorderStyle.solid)),
        child: InkWell(
          canRequestFocus: false,
          customBorder: const CircleBorder(),
          onTap: () => _onBlank(i),
          child: SizedBox(width: size, height: size, child: Center(child: Text('–', style: mono(context, size: size > 40 ? 17 : 14, weight: FontWeight.w700, color: blank ? c.surface : c.muted)))),
        ),
      ),
    );
  }

  /// OPEN / FREE questions: one card each with the points field (and the answer text for OPEN).
  Widget _scoreBlock(List<int> indices) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final i in indices) ...[
          if (_groupHead(i) != null) _groupHeadRow(_groupHead(i)!),
          _scoreCard(i),
        ],
      ]);

  Widget _scoreCard(int i) {
    final c = context.sis;
    final q = _questions[i];
    final cell = _sheet.cells[i];
    final err = pointsError(q, cell.points);
    final active = i == _sheet.active;
    final summary = _summaryOf(q);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _activate(i),
      child: Container(
        key: _qKeys[i],
        margin: EdgeInsets.only(left: q.groupId != null ? 8 : 0, top: 4, bottom: 4),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: active ? c.primarySoft : null,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? c.primary : c.line, width: active ? 1.5 : 1),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(q.printed, style: mono(context, size: 14, weight: FontWeight.w700)),
            Pill(questionTypeLabels[q.type] ?? q.type, tone: Tone.info),
            if ((q.topic ?? '').isNotEmpty) Text(q.topic!, style: context.text.bodySmall!.copyWith(color: c.primary)),
            if (summary.isNotEmpty) Text(summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 96,
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: (_, e) => _onPointsKey(i, e),
                onFocusChange: (has) {
                  if (has && _sheet.active != i) _activate(i, focus: false);
                },
                child: TextField(
                  controller: _ptsCtl[i],
                  focusNode: _ptsFocus[i],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  style: mono(context, size: 16, weight: FontWeight.w600),
                  decoration: InputDecoration(isDense: true, hintText: 'Puan', errorText: err == null ? null : '', errorStyle: const TextStyle(height: 0, fontSize: 0)),
                  onChanged: (v) => _onPoints(i, v),
                  onEditingComplete: () {}, // keep the focus; the submit handler moves on
                  onSubmitted: (_) => _onPointsSubmit(i),
                ),
              ),
            ),
            Text('/ ${formatNumber(q.maxPoints)}', style: mono(context, size: 14, color: c.muted)),
            // The quick buttons never take the focus away from the points field.
            ExcludeFocus(child: OutlinedButton(onPressed: () => _quickPoints(i, q.maxPoints), child: const Text('Tam'))),
            ExcludeFocus(child: OutlinedButton(onPressed: () => _quickPoints(i, 0), child: const Text('0'))),
          ]),
          if (err != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(err, style: context.text.bodySmall!.copyWith(color: c.danger))),
          if (q.type == 'OPEN')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onFocusChange: (has) {
                  if (has && _sheet.active != i) _activate(i, focus: false);
                },
                child: TextField(
                  controller: _txtCtl[i],
                  minLines: 2,
                  maxLines: 6,
                  decoration: const InputDecoration(hintText: 'Cevap (isteğe bağlı)', isDense: true),
                  onChanged: (v) => _onText(i, v),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
