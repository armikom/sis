import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'common.dart';
import 'session_merge_logic.dart';

class _CourseData {
  _CourseData(this.course, this.roster, this.sessions, this.exams, this.staff);
  Json course;
  List<Json> roster, sessions, exams, staff;
}

enum _Tab { sessions, exams, roster, staff }

/// `/t/courses/:id` — one course: sessions, exams, roster (import, add, remove), staff, settings.
class CourseDetailPage extends StatefulWidget {
  const CourseDetailPage({super.key, required this.id});
  final int id;
  @override
  State<CourseDetailPage> createState() => _CourseDetailPageState();
}

class _CourseDetailPageState extends State<CourseDetailPage> {
  _CourseData? _d;
  Object? _loadError;
  String _error = '';
  _Tab _tab = _Tab.sessions;
  String _importMode = 'MERGE';
  Json? _importResult;
  bool _importing = false;
  final _search = TextEditingController();

  int get id => widget.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final [course, r, s, x, st] = await Future.wait<dynamic>([
        api.getMap('/api/courses/$id'),
        api.getList('/api/courses/$id/roster'),
        api.getList('/api/sessions', query: {'courseId': id}),
        api.getList('/api/courses/$id/exams'),
        api.getList('/api/courses/$id/staff'),
      ]);
      final c = course as Json;
      if (!mounted) return;
      setState(() {
        final first = _d == null;
        _d = _CourseData(c, asJsonList(r), asJsonList(s), asJsonList(x), asJsonList(st));
        _loadError = null;
        // A course without attendance starts on its exams.
        if (first && !c.flag('attendanceEnabled', true) && _d!.sessions.isEmpty) _tab = _Tab.exams;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _d == null ? _loadError = e : _error = errorText(e));
    }
  }

  /// Runs an action and shows its failure in the banner at the top, as the web client does.
  Future<void> _run(Future<void> Function() fn) async {
    setState(() => _error = '');
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _reloadRoster() async {
    final r = asJsonList(await api.getList('/api/courses/$id/roster'));
    if (mounted) setState(() => _d!.roster = r);
  }

  Future<void> _reloadStaff() async {
    final st = asJsonList(await api.getList('/api/courses/$id/staff'));
    if (mounted) setState(() => _d!.staff = st);
  }

  /* ---------- roster ---------- */

  Future<bool> _confirmReplace(String source) async {
    if (_importMode != 'REPLACE' || _d!.roster.isEmpty) return true;
    return confirmDialog(context,
        title: 'Listede olmayanlar çıkarılsın mı?', message: '$source olmayan öğrenciler ders listesinden çıkarılacak. Devam edilsin mi?', confirmLabel: 'Devam et', danger: true);
  }

  Future<void> _importFile() async {
    final List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['csv', 'txt']);
    } catch (_) {
      if (mounted) setState(() => _error = 'Dosya seçilemedi.');
      return;
    }
    if (picked.isEmpty || !mounted) return;
    if (!await _confirmReplace('Dosyada') || !mounted) return;
    setState(() => _importing = true);
    await _run(() async {
      final bytes = await picked.first.readAsBytes();
      final r = await api.postMultipart('/api/courses/$id/roster/import', files: {'file': (picked.first.name, bytes, 'text/csv')}, query: {'mode': _importMode});
      if (mounted) setState(() => _importResult = Map<String, dynamic>.from(r as Map));
      await _load();
    });
    if (mounted) setState(() => _importing = false);
  }

  Future<void> _importPasted() async {
    final text = await promptDialog(context,
        title: 'Liste yapıştır',
        hint: 'Her satıra bir öğrenci:\nogrenciNo, Ad Soyad[, e-posta]\nveya: e-posta, Ad Soyad, ogrenciNo',
        confirmLabel: 'İçe aktar',
        maxLines: 10,
        keyboardType: TextInputType.multiline);
    if (text == null || text.trim().isEmpty || !mounted) return;
    if (!await _confirmReplace('Listede') || !mounted) return;
    setState(() => _importing = true);
    await _run(() async {
      final r = await api.post('/api/courses/$id/roster/import', {'text': text, 'mode': _importMode});
      if (mounted) setState(() => _importResult = Map<String, dynamic>.from(r as Map));
      await _load();
    });
    if (mounted) setState(() => _importing = false);
  }

  Future<void> _addStudent() async {
    final ok = await showAdaptiveSheet<bool>(context, title: 'Öğrenci ekle', builder: (_) => _AddStudentForm(courseId: id));
    if (ok == true) await _run(_reloadRoster);
  }

  Future<void> _removeStudent(Json r) async {
    final personId = r.intOrNull('personId');
    if (personId == null) return;
    if (!await confirmDialog(context, title: 'Listeden çıkar', message: '${r.str('studentNo')} — ${r.str('fullName')} listeden çıkarılsın mı?', confirmLabel: 'Çıkar', danger: true)) return;
    await _run(() async {
      await api.delete('/api/courses/$id/roster/$personId');
      await _reloadRoster();
    });
  }

  /* ---------- staff ---------- */

  Future<void> _addStaff() async {
    final ok = await showAdaptiveSheet<bool>(context, title: 'Personel ekle', builder: (_) => _AddStaffForm(courseId: id));
    if (ok != true) return;
    await _run(_reloadStaff);
    await auth.refresh();
  }

  Future<void> _removeStaff(Json m) async {
    if (!await confirmDialog(context, title: 'Personelden çıkar', message: '${m.str('fullName')}: Bu kişi ders personelinden çıkarılsın mı?', confirmLabel: 'Çıkar', danger: true)) return;
    await _run(() async {
      await api.delete('/api/courses/$id/staff/${m.integer('personId')}');
      await _reloadStaff();
    });
    await auth.refresh();
  }

  /* ---------- course ---------- */

  Future<void> _settings() async {
    final saved = await showAdaptiveSheet<bool>(context, title: 'Ders ayarları', maxWidth: 640, builder: (_) => _SettingsForm(course: _d!.course));
    if (saved != true) return;
    await _run(_load);
    // Code, name and the attendance / pool switches are part of my course list.
    await auth.refresh();
  }

  Future<void> _toggleArchive() async {
    final c = _d!.course;
    await _run(() async {
      final updated = await api.post('/api/courses/${c.integer('id')}/${c.flag('archived') ? 'unarchive' : 'archive'}');
      if (mounted) setState(() => _d!.course = Map<String, dynamic>.from(updated as Map));
    });
    await auth.refresh();
  }

  Future<void> _deleteCourse() async {
    if (!await confirmDialog(context, title: 'Dersi sil', message: 'Bu dersi silmek istediğinize emin misiniz?', confirmLabel: 'Sil', danger: true)) return;
    await _run(() async {
      await api.delete('/api/courses/$id');
      await auth.refresh();
      if (mounted) context.go('/t');
    });
  }

  /* ---------- build ---------- */

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      return PageScaffold(
        title: 'Ders',
        backTo: '/t',
        child: _loadError == null
            ? const LoadingView()
            : ErrorView(
                message: errorText(_loadError!),
                onRetry: isNotFound(_loadError!)
                    ? null
                    : () {
                        setState(() => _loadError = null);
                        _load();
                      }),
      );
    }
    final c = d.course;
    final owner = c.flag('owner');
    final role = c.strOrNull('myRole');
    final hasContent = d.sessions.isNotEmpty || d.exams.isNotEmpty;
    return PageScaffold(
      title: '${c.str('code')} — ${c.str('name')}',
      subtitle: [c.str('term'), c.str('language') == 'en' ? 'English' : 'Türkçe', if (role != null) roleLabel(role)].join(' · '),
      backTo: '/t',
      onRefresh: _load,
      actions: [
        IconButton(tooltip: 'Ders ayarları', icon: const Icon(Icons.tune), onPressed: _settings),
        if (owner)
          PopupMenuButton<String>(
            tooltip: 'Diğer işlemler',
            onSelected: (v) => v == 'archive' ? _toggleArchive() : _deleteCourse(),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'archive', child: Text(c.flag('archived') ? 'Arşivden çıkar' : 'Arşivle')),
              PopupMenuItem(
                value: 'delete',
                enabled: !hasContent,
                child: Text(d.sessions.isNotEmpty ? 'Sil (oturumu olan ders silinemez)' : d.exams.isNotEmpty ? 'Sil (sınavı olan ders silinemez)' : 'Dersi sil'),
              ),
            ],
          ),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FormError(_error),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          FilledButton.icon(
            onPressed: () => context.push('/t/sessions/new?courseId=$id'),
            icon: const Icon(Icons.qr_code_2, size: 18),
            label: const Text('Yeni oturum'),
          ),
          if (c.flag('poolEnabled'))
            OutlinedButton.icon(onPressed: () => context.push('/courses/$id/pool'), icon: const Icon(Icons.quiz_outlined, size: 18), label: const Text('Soru havuzu')),
          OutlinedButton.icon(onPressed: () => context.push('/t/courses/$id/learning'), icon: const Icon(Icons.insights, size: 18), label: const Text('Öğrenme durumu')),
          if (c.flag('archived')) const Pill('Arşivde', tone: Tone.warning),
          if (!c.flag('attendanceEnabled', true)) const Pill('Yoklama kapalı'),
        ]),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<_Tab>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: _Tab.sessions, label: Text('Oturumlar (${d.sessions.length})')),
              ButtonSegment(value: _Tab.exams, label: Text('Sınavlar (${d.exams.length})')),
              ButtonSegment(value: _Tab.roster, label: Text('Öğrenciler (${d.roster.length})')),
              ButtonSegment(value: _Tab.staff, label: Text('Personel (${d.staff.length})')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),
        const SizedBox(height: 14),
        ...switch (_tab) {
          _Tab.sessions => _sessions(d),
          _Tab.exams => _exams(d),
          _Tab.roster => _roster(d),
          _Tab.staff => _staff(d, owner),
        },
      ]),
    );
  }

  List<Widget> _sessions(_CourseData d) => [
        if (d.sessions.isEmpty)
          EmptyView(
            message: 'Bu derse ait oturum yok.',
            icon: Icons.event_available_outlined,
            action: OutlinedButton(onPressed: () => context.push('/t/sessions/new?courseId=$id'), child: const Text('Yeni oturum')),
          )
        else ...[
          if (mergeable(d.sessions).length > 1) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(onPressed: () => _openMerge(d), icon: const Icon(Icons.merge, size: 18), label: const Text('Yoklamaları birleştir')),
            ),
            const SizedBox(height: 12),
          ],
          ListCard(children: [
            for (final s in d.sessions)
              RowTile(
                title: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(s.str('title')),
                  Pill(sessionStatusLabel(s.str('status')), tone: sessionStatusTone(s.str('status'))),
                  if (s.integer('mergedCount') > 0) Pill('Birleşik (${s.integer('mergedCount')})', tone: Tone.info),
                ]),
                subtitle: Text([fmtDateTime(s.date('openedAt') ?? s.date('createdAt')), if (s.strOrNull('classroomName') != null) s.str('classroomName')].join(' · ')),
                trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                  Text('${s.integer('attendanceCount')} katılım', style: context.text.bodySmall),
                  if (s.integer('flaggedPendingCount') > 0) ...[const SizedBox(height: 4), Pill('${s.integer('flaggedPendingCount')} inceleme', tone: Tone.warning)],
                ]),
                onTap: () async {
                  await context.push('/t/sessions/${s.integer('id')}');
                  if (mounted) unawaited(_load());
                },
              ),
          ]),
        ],
      ];

  Future<void> _openMerge(_CourseData d) async {
    final mergedId = await showAdaptiveSheet<int>(context, title: 'Yoklamaları birleştir', builder: (_) => MergeForm(sessions: d.sessions));
    if (mergedId == null || !mounted) return;
    await context.push('/t/sessions/$mergedId');
    if (mounted) unawaited(_load());
  }

  List<Widget> _exams(_CourseData d) => [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(onPressed: () => context.push('/t/exams/new?courseId=$id'), icon: const Icon(Icons.add, size: 18), label: const Text('Yeni sınav')),
        ),
        const SizedBox(height: 12),
        if (d.exams.isEmpty)
          const EmptyView(message: 'Henüz sınav yok.', icon: Icons.assignment_outlined)
        else
          ListCard(children: [
            for (final x in d.exams)
              RowTile(
                title: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(x.str('title')),
                  if (x.flag('published')) const Pill('Öğrencilere açık', tone: Tone.success),
                ]),
                subtitle: Text('${x.strOrNull('examDate') == null ? 'Tarih yok' : fmtDay(x.str('examDate'))} · ${x.integer('questionCount')} soru · ${fmtNum(x.numOrNull('totalPoints'))} puan'),
                trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                  Text('${x.integer('resultCount')} sonuç', style: context.text.bodySmall),
                  if (x.numOrNull('averagePoints') != null)
                    Text('Ort. ${fmtNum(x.numOrNull('averagePoints'), digits: 1)} / ${fmtNum(x.numOrNull('totalPoints'))}', style: mono(context, size: 12.5, color: context.sis.muted)),
                ]),
                onTap: () async {
                  await context.push('/t/exams/${x.integer('id')}');
                  if (mounted) unawaited(_load());
                },
              ),
          ]),
      ];

  List<Widget> _roster(_CourseData d) {
    final q = trLower(_search.text.trim());
    final rows = q.isEmpty
        ? d.roster
        : d.roster.where((r) => r.str('studentNo').contains(q) || trLower(r.str('fullName')).contains(q) || r.str('email').toLowerCase().contains(q)).toList();
    final hasEmails = d.roster.any((r) => r.str('email').isNotEmpty);
    final res = _importResult;
    void open(Json r) => context.push('/t/courses/$id/students/${r.integer('personId')}');
    Widget remove(Json r) => IconButton(
        tooltip: '${r.str('studentNo')} öğrencisini listeden çıkar', visualDensity: VisualDensity.compact, icon: Icon(Icons.close, size: 18, color: context.sis.danger), onPressed: () => _removeStudent(r));
    return [
      SectionCard(
        title: 'Liste içe aktar',
        subtitle: 'Satır başına: ogrenciNo, Ad Soyad[, e-posta] veya e-posta, Ad Soyad, ogrenciNo. Başlık satırı isteğe bağlı; ayırıcı ; , veya sekme.',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<String>(
            initialValue: _importMode,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'İçe aktarma modu'),
            items: const [
              DropdownMenuItem(value: 'MERGE', child: Text('Mevcut listeye ekle (MERGE)')),
              DropdownMenuItem(value: 'REPLACE', child: Text('Listede olmayanları çıkar (REPLACE)')),
            ],
            onChanged: (v) => setState(() => _importMode = v ?? 'MERGE'),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            OutlinedButton.icon(onPressed: _importing ? null : _importFile, icon: const Icon(Icons.upload_file, size: 18), label: const Text('CSV dosyası yükle')),
            OutlinedButton.icon(onPressed: _importing ? null : _importPasted, icon: const Icon(Icons.content_paste, size: 18), label: const Text('Liste yapıştır')),
            FilledButton.tonalIcon(onPressed: _addStudent, icon: const Icon(Icons.person_add_alt, size: 18), label: const Text('Öğrenci ekle')),
            if (_importing) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
          if (res != null) ...[
            const SizedBox(height: 12),
            Notice(
              'İçe aktarma sonucu: ${res.integer('imported')} eklendi'
              '${res.integer('created') > 0 ? ' (${res.integer('created')} yeni kişi)' : ''}'
              '${res.integer('removed') > 0 ? ', ${res.integer('removed')} çıkarıldı' : ''}'
              ', ${res.integer('skipped')} atlandı, ${res.list('errors').length} hata',
              tone: res.list('errors').isEmpty ? Tone.success : Tone.warning,
              action: IconButton(tooltip: 'Kapat', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _importResult = null)),
            ),
            if (res.list('errors').isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(top: 8), children: [
                  for (final e in res.list('errors').take(50)) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('Satır ${e.integer('line')}: ${e.str('message')}', style: context.text.bodySmall)),
                ]),
              ),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      if (d.roster.isEmpty)
        const EmptyView(message: 'Henüz öğrenci eklenmedi.', icon: Icons.group_outlined)
      else ...[
        if (d.roster.length > 10) ...[
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Numara veya ad ara',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Temizle',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(_search.clear),
                    ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (rows.isEmpty)
          const EmptyView(message: 'Aramaya uyan öğrenci yok.', icon: Icons.search_off)
        else if (context.isCompact)
          ListCard(children: [
            for (final r in rows)
              RowTile(
                dense: true,
                title: Text(r.str('fullName')),
                subtitle: Text([r.str('studentNo'), if (r.str('email').isNotEmpty) r.str('email')].join(' · '), style: mono(context, size: 12.5, color: context.sis.muted)),
                trailing: remove(r),
                onTap: r.intOrNull('personId') == null ? null : () => open(r),
              ),
          ])
        else
          TableCard(
            columns: ['Öğrenci No', 'Ad Soyad', if (hasEmails) 'E-posta', ''],
            rows: [
              for (final r in rows)
                [
                  Text(r.str('studentNo'), style: mono(context, size: 13.5)),
                  r.intOrNull('personId') == null
                      ? Text(r.str('fullName'))
                      : InkWell(
                          onTap: () => open(r),
                          child: Tooltip(message: 'Öğrenci ayrıntıları', child: Text(r.str('fullName'), style: TextStyle(color: context.sis.primary, fontWeight: FontWeight.w500))),
                        ),
                  if (hasEmails) Text(r.str('email'), style: context.text.bodySmall),
                  Align(alignment: Alignment.centerRight, child: remove(r)),
                ],
            ],
          ),
      ],
    ];
  }

  List<Widget> _staff(_CourseData d, bool owner) => [
        if (owner) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(onPressed: _addStaff, icon: const Icon(Icons.person_add_alt, size: 18), label: const Text('Personel ekle')),
          ),
          const SizedBox(height: 12),
        ],
        if (d.staff.isEmpty)
          const EmptyView(message: 'Ders personeli yok.', icon: Icons.badge_outlined)
        else
          ListCard(children: [
            for (final m in d.staff)
              RowTile(
                title: Text(m.str('fullName')),
                subtitle: m.str('email').isEmpty ? null : Text(m.str('email')),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Pill(roleLabel(m.str('role')), tone: Tone.info),
                  if (owner && m.integer('personId') != auth.me?.id)
                    IconButton(tooltip: '${m.str('fullName')} personelden çıkar', icon: Icon(Icons.close, size: 18, color: context.sis.danger), onPressed: () => _removeStaff(m)),
                ]),
              ),
          ]),
      ];
}

/* ---------- forms ---------- */

class _AddStudentForm extends StatefulWidget {
  const _AddStudentForm({required this.courseId});
  final int courseId;
  @override
  State<_AddStudentForm> createState() => _AddStudentFormState();
}

class _AddStudentFormState extends State<_AddStudentForm> {
  final _no = TextEditingController(), _name = TextEditingController(), _email = TextEditingController();
  String _error = '';

  @override
  void dispose() {
    _no.dispose();
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final no = _no.text.trim(), name = _name.text.trim(), email = _email.text.trim();
    if (no.isEmpty || name.isEmpty) {
      setState(() => _error = 'Öğrenci numarası ve ad soyad gerekli.');
      return;
    }
    setState(() => _error = '');
    try {
      await api.post('/api/courses/${widget.courseId}/roster', {'studentNo': no, 'fullName': name, if (email.isNotEmpty) 'email': email});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: _no, autofocus: true, keyboardType: TextInputType.number, textInputAction: TextInputAction.next, style: mono(context), decoration: const InputDecoration(labelText: 'Öğrenci No')),
        const SizedBox(height: 12),
        TextField(controller: _name, textInputAction: TextInputAction.next, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Ad Soyad')),
        const SizedBox(height: 12),
        TextField(controller: _email, keyboardType: TextInputType.emailAddress, autocorrect: false, onSubmitted: (_) => _save(), decoration: const InputDecoration(labelText: 'E-posta (isteğe bağlı)')),
        const SizedBox(height: 16),
        FormError(_error),
        BusyButton(onPressed: _save, label: 'Öğrenci ekle', expand: true),
      ]);
}

class _AddStaffForm extends StatefulWidget {
  const _AddStaffForm({required this.courseId});
  final int courseId;
  @override
  State<_AddStaffForm> createState() => _AddStaffFormState();
}

class _AddStaffFormState extends State<_AddStaffForm> {
  final _email = TextEditingController(), _name = TextEditingController();
  String _role = 'INSTRUCTOR';
  String _error = '';

  @override
  void dispose() {
    _email.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_email.text.trim().isEmpty) {
      setState(() => _error = 'E-posta gerekli.');
      return;
    }
    setState(() => _error = '');
    try {
      await api.post('/api/courses/${widget.courseId}/staff', {'email': _email.text.trim(), 'fullName': _name.text.trim(), 'role': _role});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: _email, autofocus: true, keyboardType: TextInputType.emailAddress, autocorrect: false, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'E-posta')),
        const SizedBox(height: 12),
        TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Ad Soyad')),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _role,
          decoration: const InputDecoration(labelText: 'Rol'),
          items: [for (final r in const ['INSTRUCTOR', 'ASSISTANT', 'OWNER']) DropdownMenuItem(value: r, child: Text(roleLabel(r)))],
          onChanged: (v) => setState(() => _role = v ?? 'INSTRUCTOR'),
        ),
        const SizedBox(height: 16),
        FormError(_error),
        BusyButton(onPressed: _save, label: 'Personel ekle', expand: true),
      ]);
}

class _SettingsForm extends StatefulWidget {
  const _SettingsForm({required this.course});
  final Json course;
  @override
  State<_SettingsForm> createState() => _SettingsFormState();
}

class _SettingsFormState extends State<_SettingsForm> {
  late final _code = TextEditingController(text: widget.course.str('code'));
  late final _name = TextEditingController(text: widget.course.str('name'));
  late final _term = TextEditingController(text: widget.course.str('term'));
  late final _qpc = TextEditingController(text: '${widget.course.integer('questionsPerChapter', 2)}');
  late final _ai = TextEditingController(text: '${widget.course.integer('askAiPerDay', 10)}');
  late final _ctx = TextEditingController(text: widget.course.str('aiContext'));
  late String _language = widget.course.str('language', 'tr') == 'en' ? 'en' : 'tr';
  late bool _attendance = widget.course.flag('attendanceEnabled', true);
  late bool _pool = widget.course.flag('poolEnabled');
  String _error = '';

  @override
  void dispose() {
    for (final c in [_code, _name, _term, _qpc, _ai, _ctx]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final code = _code.text.trim(), name = _name.text.trim(), term = _term.text.trim();
    final qpc = int.tryParse(_qpc.text.trim()), ai = int.tryParse(_ai.text.trim());
    if (code.isEmpty || name.isEmpty || term.isEmpty) {
      setState(() => _error = 'Ders kodu, ders adı ve dönem gerekli.');
      return;
    }
    if (qpc == null || qpc < 0 || qpc > 100 || ai == null || ai < 0 || ai > 1000) {
      setState(() => _error = 'Bölüm başına soru 0–100, günlük yapay zekâ sorusu 0–1000 arasında olmalı.');
      return;
    }
    setState(() => _error = '');
    try {
      await api.put('/api/courses/${widget.course.integer('id')}', {
        'code': code,
        'name': name,
        'term': term,
        'language': _language,
        'attendanceEnabled': _attendance,
        'poolEnabled': _pool,
        'questionsPerChapter': qpc,
        'askAiPerDay': ai,
        'aiContext': _ctx.text,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        AutoGrid(minItemWidth: 200, gap: 12, children: [
          TextField(controller: _code, maxLength: 32, decoration: const InputDecoration(labelText: 'Ders kodu', counterText: '')),
          TextField(controller: _name, maxLength: 200, decoration: const InputDecoration(labelText: 'Ders adı', counterText: '')),
          TextField(controller: _term, maxLength: 16, decoration: const InputDecoration(labelText: 'Dönem', hintText: '2026-FALL', counterText: '')),
          DropdownButtonFormField<String>(
            initialValue: _language,
            decoration: const InputDecoration(labelText: 'Dil'),
            items: const [DropdownMenuItem(value: 'tr', child: Text('Türkçe')), DropdownMenuItem(value: 'en', child: Text('English'))],
            onChanged: (v) => setState(() => _language = v ?? 'tr'),
          ),
        ]),
        const SizedBox(height: 8),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Yoklama açık'), value: _attendance, onChanged: (v) => setState(() => _attendance = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Soru havuzu açık'), value: _pool, onChanged: (v) => setState(() => _pool = v)),
        const SizedBox(height: 8),
        AutoGrid(minItemWidth: 200, gap: 12, children: [
          TextField(controller: _qpc, keyboardType: TextInputType.number, style: mono(context), decoration: const InputDecoration(labelText: 'Bölüm başına soru (öğrenci)')),
          TextField(controller: _ai, keyboardType: TextInputType.number, style: mono(context), decoration: const InputDecoration(labelText: 'Günlük yapay zekâ sorusu')),
        ]),
        const SizedBox(height: 12),
        TextField(controller: _ctx, maxLines: 4, maxLength: 20000, decoration: const InputDecoration(labelText: 'Yapay zekâ için ders tanımı', alignLabelWithHint: true, counterText: '')),
        const SizedBox(height: 16),
        FormError(_error),
        BusyButton(onPressed: _save, label: 'Kaydet', expand: true),
      ]);
}

/// Picks the closed sessions to merge; pops with the id of the merged session.
class MergeForm extends StatefulWidget {
  const MergeForm({super.key, required this.sessions});
  final List<Json> sessions;
  @override
  State<MergeForm> createState() => _MergeFormState();
}

class _MergeFormState extends State<MergeForm> {
  late final List<Json> _list = mergeable(widget.sessions);
  late final Set<int> _ids = suggestMerge(widget.sessions).toSet();
  late final bool _suggested = _ids.isNotEmpty;
  bool _busy = false;
  String _error = '';

  Future<void> _merge() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final merged = await api.post('/api/sessions/merge', {'sessionIds': _ids.toList()});
      if (mounted) Navigator.pop(context, Map<String, dynamic>.from(merged as Map).integer('id'));
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          'Aynı dersin iki kez açılmış yoklamalarını seçin. Yoklamalardan herhangi birinde katılan öğrenci katılmış sayılır; listede ve raporlarda tek yoklama görünür. Asıl kayıtlar ve fotoğraflar saklanır, birleştirme geri alınabilir.',
          style: context.text.bodySmall,
        ),
        if (_suggested) ...[const SizedBox(height: 8), Text('Yakın saatlerde açılanlar seçildi; kontrol edin.', style: context.text.bodyMedium)],
        const SizedBox(height: 8),
        for (final s in _list)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _ids.contains(s.integer('id')),
            title: Text(s.str('title')),
            subtitle: Text('${fmtDateTime(s.date('openedAt') ?? s.date('createdAt'))} · ${s.integer('attendanceCount')} katılım'),
            onChanged: _busy ? null : (v) => setState(() => v == true ? _ids.add(s.integer('id')) : _ids.remove(s.integer('id'))),
          ),
        FormError(_error),
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy || _ids.length < 2 ? null : _merge, child: Text(_ids.length < 2 ? 'Birleştir' : 'Birleştir (${_ids.length})')),
      ]);
}
