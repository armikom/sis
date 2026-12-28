import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/json.dart';
import '../../core/platform.dart' as platform;
import '../../core/sse.dart';
import '../../ui/widgets.dart';
import 'clock_sync.dart';
import 'common.dart';
import 'manual_pick_logic.dart';
import 'slot.dart';

final _clockTime = DateFormat('HH:mm:ss', 'tr_TR');
String _time(DateTime? d) => d == null ? '' : _clockTime.format(d);

String decisionLabel(Json a) => switch (a.str('teacherDecision')) {
      'APPROVED' => a.str('source') == 'MANUAL' ? 'Manuel' : 'Onaylandı',
      'REJECTED' => 'Reddedildi',
      'EXCUSED' => 'İzinli',
      _ => switch (a.str('status')) { 'ACCEPTED' => 'Kabul', 'FLAGGED' => 'Şüpheli', final s => s },
    };

Tone decisionTone(Json a) {
  if (a.str('teacherDecision') == 'REJECTED') return Tone.danger;
  if (a.flag('excused')) return Tone.info;
  if (a.flag('pending')) return Tone.warning;
  if (a.flag('present')) return Tone.success;
  return Tone.neutral;
}

const _geoLabels = <String, String>{'OFF': 'Kapalı', 'OK': 'Uygun', 'OUTSIDE': 'Alan dışı', 'LOW_ACCURACY': 'Doğruluk düşük', 'UNAVAILABLE': 'Alınamadı'};
const _reasonLabels = <String, String>{
  'NOT_ENOUGH_SCANS': 'Yetersiz tarama',
  'ATTEMPT_EXPIRED': 'Süre doldu',
  'SESSION_NOT_OPEN': 'Yoklama kapalı',
  'ALREADY_CHECKED_IN': 'Numara zaten kayıtlı',
  'DEVICE_ALREADY_USED': 'Cihaz zaten kullanıldı',
};

bool _overThreshold(Json a) {
  final l = a.intOrNull('minLatencyMs'), t = a.intOrNull('latencyThresholdMs');
  return l != null && t != null && l > t;
}

/// `/t/sessions/:id` — the live dashboard of one attendance session: counts, the list as it grows (SSE),
/// decisions on flagged records, manual / bulk / excused entries, CSV export.
class SessionDashboardPage extends StatefulWidget {
  const SessionDashboardPage({super.key, required this.id});
  final int id;
  @override
  State<SessionDashboardPage> createState() => _SessionDashboardPageState();
}

class _SessionDashboardPageState extends State<SessionDashboardPage> {
  Json? _session;
  List<Json> _attendances = const [], _attempts = const [], _roster = const [];
  Object? _loadError;
  String _error = '', _info = '';
  String _filter = 'all';
  bool _showAbsent = false, _clockReady = false, _busy = false;
  String _remaining = '';
  int? _highlightId;
  final _search = TextEditingController();

  /// The record open in the detail sheet; kept current by live events, null closes the sheet.
  final _selected = ValueNotifier<Json?>(null);

  SseSubscription? _sse;
  Timer? _timer, _highlightTimer;

  int get id => widget.id;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _sse?.close();
    _timer?.cancel();
    _highlightTimer?.cancel();
    _search.dispose();
    _selected.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      await _load();
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
      return;
    }
    if (!mounted) return;
    _connect();
    // Remaining time uses the server-synced clock, never the device clock.
    unawaited(serverClock.measure(4).then((_) {
      if (!mounted) return;
      _clockReady = true;
      _updateRemaining();
    }).catchError((Object _) {}));
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _updateRemaining());
  }

  Future<void> _load() async {
    final [session, a, att] = await Future.wait<dynamic>([
      api.getMap('/api/sessions/$id'),
      api.getList('/api/sessions/$id/attendances'),
      api.getList('/api/sessions/$id/attempts', query: {'state': 'REJECTED'}).catchError((Object _) => const <dynamic>[]),
    ]);
    if (!mounted) return;
    final s = session as Json;
    setState(() {
      _session = s;
      _attendances = asJsonList(a);
      _attempts = asJsonList(att);
      _loadError = null;
    });
    _updateRemaining();
    unawaited(api.getList('/api/courses/${s.integer('courseId')}/roster').then((r) {
      if (mounted) setState(() => _roster = asJsonList(r));
    }).catchError((Object _) {}));
  }

  void _connect() {
    _sse?.close();
    _sse = SseSubscription.session(
      id,
      {
        'attendance': (data) {
          if (!mounted || data is! Map) return;
          final d = Map<String, dynamic>.from(data);
          final isNew = !_attendances.any((a) => a['id'] == d['id']);
          _upsert(d);
          if (_selected.value?['id'] == d['id']) _selected.value = d;
          if (isNew) {
            setState(() => _highlightId = d.integer('id'));
            _highlightTimer?.cancel();
            _highlightTimer = Timer(const Duration(milliseconds: 1500), () {
              if (mounted) setState(() => _highlightId = null);
            });
          }
        },
        'attendance-deleted': (data) {
          if (!mounted || data is! Map) return;
          final gone = data['id'];
          setState(() => _attendances = _attendances.where((a) => a['id'] != gone).toList());
          if (_selected.value?['id'] == gone) _selected.value = null;
        },
        'session': (data) {
          if (!mounted || data is! Map || _session == null) return;
          setState(() => _session = {
                ..._session!,
                'status': data['status'],
                'closesAt': data['closesAt'] ?? _session!['closesAt'],
                'attendanceCount': data['attendanceCount'],
                'flaggedPendingCount': data['flaggedPendingCount'],
              });
          _updateRemaining();
        },
        'attempt-rejected': (data) {
          if (!mounted || data is! Map) return;
          setState(() => _attempts = [
                {'studentNo': data['studentNo'], 'resultCode': data['code'], 'deviceHint': data['deviceHint'], 'conflictStudentNo': data['conflictStudentNo'], 'createdAt': data['at']},
                ..._attempts,
              ]);
        },
      },
      onReconnect: () => unawaited(_load().catchError((Object _) {})),
    );
  }

  void _updateRemaining() {
    final s = _session;
    final closesAt = s?.date('closesAt');
    var text = '';
    if (_clockReady && s != null && closesAt != null && s.str('status') == 'OPEN') {
      text = formatRemaining(serverClock.now(), closesAt.millisecondsSinceEpoch);
      if (text.isEmpty) text = '0:00';
    }
    if (text != _remaining && mounted) setState(() => _remaining = text);
  }

  /// Inserts or replaces a record; SSE may deliver the same one, so this must be idempotent.
  void _upsert(Json d) {
    if (!mounted) return;
    setState(() {
      final i = _attendances.indexWhere((a) => a['id'] == d['id']);
      _attendances = i < 0 ? [d, ..._attendances] : ([..._attendances]..[i] = d);
    });
  }

  /* ---------- session actions ---------- */

  /// Runs a toolbar action and reports failures in the banner.
  Future<void> _act(Future<void> Function() fn) async {
    if (_busy) return;
    setState(() {
      _error = '';
      _busy = true;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _setSession(dynamic json) {
    if (!mounted) return;
    setState(() => _session = Map<String, dynamic>.from(json as Map));
    _updateRemaining();
  }

  Future<void> _open() => _act(() async => _setSession(await api.post('/api/sessions/$id/open')));
  Future<void> _extend() => _act(() async => _setSession(await api.post('/api/sessions/$id/extend', {'minutes': 5})));

  Future<void> _close() async {
    if (!await confirmDialog(context, title: 'Yoklamayı kapat', message: 'Yoklamayı şimdi kapatmak istediğinize emin misiniz?', confirmLabel: 'Kapat', danger: true)) return;
    await _act(() async => _setSession(await api.post('/api/sessions/$id/close')));
  }

  Future<void> _reopen() async {
    if (!await confirmDialog(context, title: 'Tekrar aç', message: 'Yoklamayı tekrar açmak istediğinize emin misiniz? Yeni bir kod oluşturulacak.', confirmLabel: 'Tekrar aç')) return;
    await _act(() async {
      _setSession(await api.post('/api/sessions/$id/reopen', {'minutes': 15}));
      _connect();
    });
  }

  Future<void> _delete() async {
    if (!await confirmDialog(context, title: 'Oturumu sil', message: 'Bu oturumu silmek istediğinize emin misiniz?', confirmLabel: 'Sil', danger: true)) return;
    await _act(() async {
      final courseId = _session!.integer('courseId');
      await api.delete('/api/sessions/$id');
      if (mounted) context.go('/t/courses/$courseId');
    });
  }

  static String _hm(DateTime? d) => d == null ? '' : DateFormat('HH:mm').format(d);

  Future<void> _unmerge() async {
    if (!await confirmDialog(context,
        title: 'Birleştirmeyi geri al',
        message: 'Birleşik yoklama kaldırılıp asıl yoklamalar geri getirilecek. Birleştirmeden sonra burada verdiğiniz kararlar ve elle eklediğiniz kayıtlar silinir. Devam edilsin mi?',
        confirmLabel: 'Geri al',
        danger: true)) {
      return;
    }
    await _act(() async {
      final courseId = _session!.integer('courseId');
      await api.post('/api/sessions/$id/unmerge');
      if (mounted) context.go('/t/courses/$courseId');
    });
  }

  Future<void> _reevaluate() => _act(() async {
        final r = await api.post('/api/sessions/$id/reevaluate');
        await _load();
        if (mounted) setState(() => _info = '${(r as Map)['updated']} kayıt yeniden değerlendirildi.');
      });

  Future<void> _downloadCsv() => _act(() async {
        final s = _session!;
        final bytes = await api.getBytes('/api/sessions/$id/export.csv');
        // Same name as the server's Content-Disposition: yoklama_<course>_<opened>.csv
        final at = s.date('openedAt') ?? s.date('createdAt');
        final code = s.str('courseCode').replaceAll(RegExp(r'[^\w.-]+', unicode: true), '_');
        final stamp = at == null ? '$id' : DateFormat('yyyyMMdd-HHmm').format(at);
        await platform.saveFile('yoklama_${code}_$stamp.csv', bytes, 'text/csv');
        if (mounted && kIsWeb) showToast(context, 'CSV indirildi.');
      });

  void _showCalibration() {
    // The calibration page is opened on a phone in front of the projector; the link goes to this server.
    final url = serverUrl('/t/sessions/$id/calibrate');
    showAdaptiveSheet<void>(
      context,
      title: 'Kalibrasyon',
      maxWidth: 420,
      builder: (sheet) => Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Bu kodu telefonunuzla okutup kalibrasyon sayfasını açın:', style: context.text.bodyMedium, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(8),
          child: QrImageView(data: url, size: 224, errorCorrectionLevel: QrErrorCorrectLevel.M, backgroundColor: Colors.white, semanticsLabel: 'Kalibrasyon adresi QR kodu'),
        ),
        const SizedBox(height: 12),
        SelectableText(url, style: mono(context, size: 12.5), textAlign: TextAlign.center),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          OutlinedButton(
            onPressed: () {
              Navigator.pop(sheet);
              context.push('/t/sessions/$id/calibrate');
            },
            child: const Text('Bu cihazda aç'),
          ),
          FilledButton(onPressed: () => Navigator.pop(sheet), child: const Text('Kapat')),
        ]),
      ]),
    );
  }

  /* ---------- records ---------- */

  Future<void> _quickDecide(Json a, String decision) async {
    setState(() => _error = '');
    try {
      final r = await api.patch('/api/sessions/$id/attendances/${a.integer('id')}', {'decision': decision, 'note': ?a.strOrNull('teacherNote')});
      _upsert(Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _openDetail(Json a) async {
    _selected.value = a;
    await showAdaptiveSheet<void>(
      context,
      title: a.str('fullName').isEmpty ? a.str('studentNo') : '${a.str('studentNo')} — ${a.str('fullName')}',
      maxWidth: 640,
      builder: (_) => _RecordDetail(
        sessionId: id,
        selected: _selected,
        onChanged: _upsert,
        onDeleted: (attId) {
          if (mounted) setState(() => _attendances = _attendances.where((x) => x['id'] != attId).toList());
        },
      ),
    );
    if (mounted) _selected.value = null;
  }

  Future<void> _openManual(String studentNo, {bool excused = false}) async {
    final created = await showAdaptiveSheet<Json>(
      context,
      title: excused ? 'İzinli ekle' : 'Manuel ekle',
      maxWidth: 440,
      builder: (_) => _ManualForm(sessionId: id, roster: _roster, present: {for (final a in _attendances) a.str('studentNo')}, studentNo: studentNo, excused: excused),
    );
    if (created != null) _upsert(created);
  }

  Future<void> _openBulk() async {
    final added = await showAdaptiveSheet<bool>(context, title: 'Toplu yoklama', maxWidth: 480, builder: (_) => _BulkForm(sessionId: id, onAdded: () => unawaited(_load().catchError((Object _) {}))));
    if (added == true && mounted) unawaited(_load().catchError((Object _) {}));
  }

  /* ---------- build ---------- */

  @override
  Widget build(BuildContext context) {
    final s = _session;
    if (s == null) {
      return PageScaffold(
        title: 'Yoklama',
        backTo: '/t',
        child: _loadError == null
            ? const LoadingView()
            : ErrorView(
                message: errorText(_loadError!),
                onRetry: isNotFound(_loadError!)
                    ? null
                    : () {
                        setState(() => _loadError = null);
                        _start();
                      }),
      );
    }
    final status = s.str('status');
    final present = _attendances.where((a) => a.flag('present')).length;
    final pending = _attendances.where((a) => a.flag('pending')).length;
    final excused = _attendances.where((a) => a.flag('excused')).length;
    // Roster students with no attendance record at all (same rule as the CSV's GELMEDI rows).
    final seen = {for (final a in _attendances) a.str('studentNo')};
    final absent = _roster.where((r) => !seen.contains(r.str('studentNo'))).toList();
    final q = trLower(_search.text.trim());
    final filtered = _attendances.where((a) {
      if (q.isNotEmpty && !a.str('studentNo').contains(q) && !trLower(a.str('fullName')).contains(q)) return false;
      return switch (_filter) {
        'flagged' => a.flag('pending'),
        'accepted' => a.flag('present'),
        'rejected' => a.str('teacherDecision') == 'REJECTED',
        'excused' => a.flag('excused'),
        _ => true,
      };
    }).toList();
    final c = context.sis;

    return PageScaffold(
      title: '${s.str('courseCode')} · ${s.str('title')}',
      subtitle: sessionStatusLabel(status),
      backTo: '/t/courses/${s.integer('courseId')}',
      maxWidth: 1200,
      onRefresh: () => _load().catchError((Object e) {
        if (mounted) setState(() => _error = errorText(e));
      }),
      actions: [
        PopupMenuButton<String>(
          tooltip: 'Diğer işlemler',
          onSelected: (v) {
            switch (v) {
              case 'csv':
                _downloadCsv();
              case 'calibrate':
                _showCalibration();
              case 'course':
                context.push('/t/courses/${s.integer('courseId')}');
              default:
                _delete();
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'csv', child: Text('CSV indir')),
            if (status == 'OPEN') const PopupMenuItem(value: 'calibrate', child: Text('Kalibrasyon')),
            PopupMenuItem(value: 'course', child: Text('Ders: ${s.str('courseCode')}')),
            if (status == 'DRAFT') const PopupMenuItem(value: 'delete', child: Text('Oturumu sil')),
          ],
        ),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Notice(_error, tone: Tone.danger, action: IconButton(tooltip: 'Kapat', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _error = ''))),
          ),
        if (_info.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Notice(_info, action: IconButton(tooltip: 'Kapat', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _info = ''))),
          ),
        if (s.intOrNull('mergedIntoId') != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Notice(
              'Bu yoklama başka bir yoklamayla birleştirildi; burada değişiklik yapılamaz.',
              action: TextButton(onPressed: () => context.push('/t/sessions/${s.integer('mergedIntoId')}'), child: const Text('Birleşik yoklamayı aç')),
            ),
          ),
        if (s.list('mergedFrom').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Notice(
              'Birleştirilen yoklamalar: ${s.list('mergedFrom').map((p) => '${p.str('title')} ${_hm(p.date('openedAt'))} (${p.integer('attendanceCount')} kayıt)').join(', ')}',
              action: status == 'CLOSED' ? TextButton(onPressed: _busy ? null : _unmerge, child: const Text('Geri al')) : null,
            ),
          ),
        _statusCard(s, status),
        const SizedBox(height: 12),
        AutoGrid(minItemWidth: 130, gap: 10, children: [
          _Counter(
            value: '$present',
            suffix: _roster.isEmpty ? null : '/ ${_roster.length}',
            label: 'Katılan',
            tone: Tone.success,
            active: _filter == 'accepted',
            onTap: () => setState(() => _filter = _filter == 'accepted' ? 'all' : 'accepted'),
          ),
          _Counter(
            value: '$pending',
            label: 'İnceleme bekleyen',
            tone: pending > 0 ? Tone.warning : Tone.neutral,
            active: _filter == 'flagged',
            onTap: () => setState(() => _filter = _filter == 'flagged' ? 'all' : 'flagged'),
          ),
          if (excused > 0)
            _Counter(value: '$excused', label: 'İzinli', tone: Tone.info, active: _filter == 'excused', onTap: () => setState(() => _filter = _filter == 'excused' ? 'all' : 'excused')),
          if (_roster.isNotEmpty) _Counter(value: '${absent.length}', label: 'Gelmeyen', tone: Tone.neutral, active: _showAbsent, onTap: () => setState(() => _showAbsent = !_showAbsent)),
        ]),
        if (_showAbsent && _roster.isNotEmpty) ...[const SizedBox(height: 12), _absentCard(absent)],
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final (key, label) in const [('all', 'Tümü'), ('flagged', 'İnceleme'), ('accepted', 'Kabul'), ('rejected', 'Reddedilen'), ('excused', 'İzinli')])
            ChoiceChip(label: Text(label), selected: _filter == key, onSelected: (_) => setState(() => _filter = key)),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: context.isCompact ? double.infinity : 280,
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Numara veya ad ara',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _search.text.isEmpty ? null : IconButton(tooltip: 'Temizle', icon: const Icon(Icons.close, size: 18), onPressed: () => setState(_search.clear)),
              ),
            ),
          ),
          OutlinedButton.icon(onPressed: () => _openManual(''), icon: const Icon(Icons.person_add_alt, size: 18), label: const Text('Manuel ekle')),
          OutlinedButton.icon(onPressed: _openBulk, icon: const Icon(Icons.playlist_add, size: 18), label: const Text('Toplu yoklama')),
        ]),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          EmptyView(message: _attendances.isEmpty ? 'Henüz katılım yok.' : 'Filtreye uyan kayıt yok.', icon: Icons.how_to_reg_outlined)
        else if (context.isCompact)
          ListCard(children: [for (final a in filtered) _compactRow(a)])
        else
          _table(filtered),
        const SizedBox(height: 14),
        Card(
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              title: Text('Reddedilen denemeler (${_attempts.length})', style: context.text.titleSmall),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [
                if (_attempts.isEmpty)
                  Padding(padding: const EdgeInsets.all(12), child: Text('Yok', style: context.text.bodySmall))
                else
                  for (final a in _attempts)
                    RowTile(
                      dense: true,
                      leading: Text(a.str('studentNo'), style: mono(context, size: 13.5)),
                      title: Text(_reasonLabels[a.str('resultCode')] ?? a.str('resultCode')),
                      subtitle: Text(
                        [
                          'Cihaz: ${a.strOrNull('deviceHint') ?? '-'}',
                          if (a.strOrNull('conflictStudentNo') != null) 'Çakışan no: ${a.str('conflictStudentNo')}',
                        ].join(' · '),
                        style: mono(context, size: 12, color: c.muted),
                      ),
                      trailing: Text(_time(a.date('createdAt')), style: mono(context, size: 12.5, color: c.muted)),
                    ),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _statusCard(Json s, String status) {
    final c = context.sis;
    final joinUrl = s.strOrNull('joinUrl');
    final calibrated = s.str('thresholdSource') == 'CALIBRATED';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 14, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Pill(sessionStatusLabel(status), tone: sessionStatusTone(status), icon: status == 'OPEN' ? Icons.sensors : null),
            if (status == 'OPEN')
              Tooltip(
                message: 'Katılım kodu (kopyalamak için dokunun)',
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => copyToClipboard(context, s.str('code')),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: c.primarySoft, borderRadius: BorderRadius.circular(8)),
                    child: Text(s.str('code'), style: mono(context, size: 24, weight: FontWeight.w600, color: c.primary).copyWith(letterSpacing: 3)),
                  ),
                ),
              ),
            if (_remaining.isNotEmpty)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.timer_outlined, size: 18, color: c.muted),
                const SizedBox(width: 6),
                Text('Kalan süre: ', style: context.text.bodySmall),
                Text(_remaining, style: mono(context, size: 18, weight: FontWeight.w600)),
              ]),
          ]),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (status == 'DRAFT') ...[
              FilledButton.icon(onPressed: _busy ? null : _open, icon: const Icon(Icons.play_arrow, size: 18), label: const Text('Başlat')),
              OutlinedButton(onPressed: _busy ? null : _delete, style: OutlinedButton.styleFrom(foregroundColor: c.danger), child: const Text('Sil')),
            ],
            if (status == 'OPEN') ...[
              FilledButton.icon(onPressed: () => context.push('/t/sessions/$id/display'), icon: const Icon(Icons.qr_code_2, size: 18), label: const Text('Projeksiyon')),
              OutlinedButton.icon(onPressed: _busy ? null : _extend, icon: const Icon(Icons.more_time, size: 18), label: const Text('Uzat (+5 dk)')),
              OutlinedButton(onPressed: _busy ? null : _close, style: OutlinedButton.styleFrom(foregroundColor: c.danger), child: const Text('Kapat')),
              OutlinedButton(onPressed: _showCalibration, child: const Text('Kalibrasyon')),
            ],
            if (status == 'CLOSED' && s.intOrNull('mergedIntoId') == null) FilledButton.icon(onPressed: _busy ? null : _reopen, icon: const Icon(Icons.replay, size: 18), label: const Text('Tekrar aç')),
            OutlinedButton.icon(onPressed: _busy ? null : _downloadCsv, icon: const Icon(Icons.download, size: 18), label: const Text('CSV indir')),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 14, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Gecikme eşiği: ${s.integer('effectiveLatencyThresholdMs')} ms · ${calibrated ? 'kalibre' : 'varsayılan'}', style: context.text.bodySmall),
            if (status == 'OPEN' && joinUrl != null && joinUrl.isNotEmpty)
              InkWell(
                onTap: () => copyToClipboard(context, joinUrl, message: 'Bağlantı kopyalandı.'),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: Text(joinUrl, style: mono(context, size: 12.5, color: c.primary), overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 6),
                  Icon(Icons.copy, size: 14, color: c.primary),
                ]),
              ),
            if (calibrated && _attendances.isNotEmpty && s.intOrNull('mergedIntoId') == null && s.list('mergedFrom').isEmpty) TextButton(onPressed: _busy ? null : _reevaluate, child: const Text('Kalibrasyona göre yeniden değerlendir')),
          ]),
        ]),
      ),
    );
  }

  Widget _absentCard(List<Json> absent) => SectionCard(
        title: 'Gelmeyen (${absent.length})',
        trailing: IconButton(tooltip: 'Kapat', icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _showAbsent = false)),
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: absent.isEmpty
            ? Padding(padding: const EdgeInsets.all(16), child: Text('Listedeki herkes katıldı.', style: context.text.bodySmall))
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: absent.length,
                  separatorBuilder: (_, _) => const Divider(),
                  itemBuilder: (context, i) {
                    final r = absent[i];
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                      child: Row(children: [
                        Text(r.str('studentNo'), style: mono(context, size: 13.5)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(r.str('fullName'), overflow: TextOverflow.ellipsis)),
                        IconButton(tooltip: 'Manuel ekle', icon: Icon(Icons.person_add_alt, size: 20, color: context.sis.success), onPressed: () => _openManual(r.str('studentNo'))),
                        IconButton(tooltip: 'İzinli ekle', icon: Icon(Icons.event_busy_outlined, size: 20, color: context.sis.primary), onPressed: () => _openManual(r.str('studentNo'), excused: true)),
                      ]),
                    );
                  },
                ),
              ),
      );

  List<Widget> _quickButtons(Json a) => [
        IconButton.outlined(
            tooltip: 'Onayla', visualDensity: VisualDensity.compact, icon: Icon(Icons.check, size: 20, color: context.sis.success), onPressed: () => _quickDecide(a, 'APPROVED')),
        const SizedBox(width: 4),
        IconButton.outlined(
            tooltip: 'Reddet', visualDensity: VisualDensity.compact, icon: Icon(Icons.close, size: 20, color: context.sis.danger), onPressed: () => _quickDecide(a, 'REJECTED')),
      ];

  Widget _compactRow(Json a) {
    final c = context.sis;
    final flags = a.strings('flags');
    final latency = a.intOrNull('minLatencyMs');
    return AnimatedContainer(
      duration: const Duration(milliseconds: 600),
      color: _highlightId == a['id'] ? c.warningSoft : c.warningSoft.withValues(alpha: 0),
      child: InkWell(
        onTap: () => _openDetail(a),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.str('fullName').isEmpty ? a.str('studentNo') : a.str('fullName'), style: context.text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(a.str('studentNo'), style: mono(context, size: 12.5, color: c.muted)),
                  Text(_time(a.date('createdAt')), style: mono(context, size: 12.5, color: c.muted)),
                  if (latency != null) Text('$latency ms', style: mono(context, size: 12.5, color: _overThreshold(a) ? c.danger : c.muted)),
                  if (a.flag('bleVerified')) Icon(Icons.bluetooth_connected, size: 14, color: c.success),
                  if (a.flag('hasSelfie')) Icon(Icons.face_outlined, size: 14, color: c.muted),
                  if (a.flag('hasFrame')) Icon(Icons.image_outlined, size: 14, color: c.muted),
                ]),
                if (flags.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Wrap(spacing: 4, runSpacing: 4, children: [for (final f in flags) FlagPill(f)])),
              ]),
            ),
            const SizedBox(width: 8),
            if (a.flag('pending')) ..._quickButtons(a) else Pill(decisionLabel(a), tone: decisionTone(a)),
          ]),
        ),
      ),
    );
  }

  Widget _table(List<Json> rows) {
    final c = context.sis;
    Widget cell(Widget child, {double v = 9}) => Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: v), child: child);
    return Card(
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          // A fixed width, so the name column can take what the others leave.
          child: SizedBox(
            width: box.maxWidth < 760 ? 760 : box.maxWidth,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              columnWidths: const {1: FlexColumnWidth()},
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              border: TableBorder(horizontalInside: BorderSide(color: c.line)),
              children: [
                TableRow(children: [
                  for (final h in const ['No', 'Ad', 'Saat', 'Durum', 'Bayraklar', 'Gecikme', 'BLE', '']) cell(Text(h.toUpperCase(), style: context.text.labelSmall), v: 11),
                ]),
                for (final a in rows)
                  TableRow(
                    decoration: BoxDecoration(color: _highlightId == a['id'] ? c.warningSoft : null),
                    children: [
                      for (final w in <Widget>[
                        Text(a.str('studentNo'), style: mono(context, size: 13.5)),
                        Text(a.str('fullName'), overflow: TextOverflow.ellipsis),
                        Text(_time(a.date('createdAt')), style: mono(context, size: 12.5, color: c.muted)),
                        Align(alignment: Alignment.centerLeft, child: Pill(decisionLabel(a), tone: decisionTone(a))),
                        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 260), child: Wrap(spacing: 4, runSpacing: 4, children: [for (final f in a.strings('flags')) FlagPill(f)])),
                        Text(a.intOrNull('minLatencyMs') == null ? '' : '${a.integer('minLatencyMs')} ms', style: mono(context, size: 13, color: _overThreshold(a) ? c.danger : c.ink)),
                        a.flag('bleVerified') ? Tooltip(message: 'BLE doğrulandı', child: Icon(Icons.bluetooth_connected, size: 16, color: c.success)) : const SizedBox.shrink(),
                        Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.end, children: [
                          if (a.flag('hasSelfie')) Tooltip(message: 'Selfie var', child: Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.face_outlined, size: 18, color: c.muted))),
                          if (a.flag('hasFrame')) Tooltip(message: 'Kamera karesi var', child: Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.image_outlined, size: 18, color: c.muted))),
                          if (a.flag('pending')) ..._quickButtons(a),
                        ]),
                      ])
                        TableRowInkWell(onTap: () => _openDetail(a), child: cell(w)),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One of the big numbers at the top; tapping filters the list.
class _Counter extends StatelessWidget {
  const _Counter({required this.value, required this.label, required this.tone, required this.active, required this.onTap, this.suffix});
  final String value, label;
  final String? suffix;
  final Tone tone;
  final bool active;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.sis;
    final fg = tone == Tone.neutral ? c.ink : toneColors(context, tone).$1;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: active ? c.primary : c.line, width: active ? 1.6 : 1)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text(value, style: mono(context, size: 32, weight: FontWeight.w600, color: fg)),
              if (suffix != null) ...[const SizedBox(width: 6), Text(suffix!, style: mono(context, size: 15, color: c.muted))],
            ]),
            Text(label, style: context.text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ),
    );
  }
}

/* ---------- record details ---------- */

class _RecordDetail extends StatefulWidget {
  const _RecordDetail({required this.sessionId, required this.selected, required this.onChanged, required this.onDeleted});
  final int sessionId;
  final ValueNotifier<Json?> selected;
  final void Function(Json record) onChanged;
  final void Function(int id) onDeleted;
  @override
  State<_RecordDetail> createState() => _RecordDetailState();
}

class _RecordDetailState extends State<_RecordDetail> {
  late Json _a = widget.selected.value!;
  late final _note = TextEditingController(text: _a.str('teacherNote'));
  String _error = '';
  bool _busy = false;
  Uint8List? _frame, _selfie;
  String _frameError = '', _selfieError = '';

  @override
  void initState() {
    super.initState();
    widget.selected.addListener(_onLive);
    if (_a.flag('hasFrame')) _loadFrame();
    if (_a.flag('hasSelfie')) _loadSelfie();
  }

  @override
  void dispose() {
    widget.selected.removeListener(_onLive);
    _note.dispose();
    super.dispose();
  }

  /// A live event changed (or removed) the record while the sheet is open.
  void _onLive() {
    if (!mounted) return;
    final v = widget.selected.value;
    if (v == null) {
      Navigator.maybePop(context);
    } else {
      setState(() => _a = v);
    }
  }

  Future<void> _loadFrame() async {
    try {
      final bytes = await api.getBytes('/api/sessions/${widget.sessionId}/attendances/${_a.integer('id')}/frame');
      if (mounted) setState(() => _frame = bytes);
    } catch (e) {
      if (mounted) setState(() => _frameError = 'Kamera karesi yüklenemedi.');
    }
  }

  Future<void> _loadSelfie() async {
    try {
      final bytes = await api.getBytes('/api/sessions/${widget.sessionId}/attendances/${_a.integer('id')}/selfie');
      if (mounted) setState(() => _selfie = bytes);
    } catch (e) {
      if (mounted) setState(() => _selfieError = 'Selfie yüklenemedi.');
    }
  }

  Future<void> _decide(String decision) async {
    setState(() {
      _error = '';
      _busy = true;
    });
    try {
      final note = _note.text.trim();
      final r = Map<String, dynamic>.from(await api.patch('/api/sessions/${widget.sessionId}/attendances/${_a.integer('id')}', {'decision': decision, if (note.isNotEmpty) 'note': note}) as Map);
      widget.onChanged(r);
      widget.selected.value = r;
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    if (!await confirmDialog(context, title: 'Kaydı sil', message: 'Bu yoklama kaydı ve kamera karesi silinecek. Emin misiniz?', confirmLabel: 'Sil', danger: true)) return;
    try {
      final attId = _a.integer('id');
      await api.delete('/api/sessions/${widget.sessionId}/attendances/$attId');
      widget.onDeleted(attId);
      // Closes this sheet through the listener.
      widget.selected.value = null;
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final c = context.sis;
    String fixed(String key, int digits) => a.numOrNull(key)?.toStringAsFixed(digits) ?? '-';
    final source = a.str('thresholdSource') == 'CALIBRATED' ? 'kalibre' : 'varsayılan';
    final facts = <(String, String, bool)>[
      ('Gecikme', '${a.intOrNull('minLatencyMs') ?? '-'} ms', _overThreshold(a)),
      ('Eşik', '${a.intOrNull('latencyThresholdMs') ?? '-'} ms ($source)', false),
      ('Alan oranı', fixed('areaRatioMax', 3), false),
      ('Alan eşiği', fixed('areaThreshold', 2), false),
      ('Konum', '${_geoLabels[a.str('geoState')] ?? a.str('geoState')}${a.numOrNull('geoDistanceM') != null ? ' (${fixed('geoDistanceM', 0)} m)' : ''}', false),
      ('Konum doğruluğu', a.numOrNull('geoAccuracyM') != null ? '${fixed('geoAccuracyM', 0)} m' : '-', false),
      ('Saat RTT', '${a.intOrNull('clockRttMs') ?? '-'} ms', false),
      ('BLE', a.flag('bleVerified') ? 'Doğrulandı' : 'Hayır', false),
      ('Kaynak', a.str('source') == 'MANUAL' ? 'Manuel' : 'Check-in', false),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Pill(decisionLabel(a), tone: decisionTone(a)),
        const SizedBox(width: 10),
        Text(_time(a.date('createdAt')), style: mono(context, size: 13, color: c.muted)),
      ]),
      const SizedBox(height: 12),
      if (a.flag('hasSelfie')) ...[
        Text('Selfie', style: context.text.bodySmall),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: _selfie != null
              ? ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: Image.memory(_selfie!, fit: BoxFit.contain, gaplessPlayback: true, semanticLabel: 'Yoklama tamamlanırken ön kameradan çekilen fotoğraf'),
                )
              : Container(
                  height: 160,
                  color: c.paper,
                  alignment: Alignment.center,
                  child: _selfieError.isEmpty ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) : Text(_selfieError, style: context.text.bodySmall),
                ),
        ),
        const SizedBox(height: 12),
      ],
      if (a.flag('hasFrame')) ...[
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: _frame != null
              ? Image.memory(_frame!, fit: BoxFit.contain, gaplessPlayback: true, semanticLabel: 'Okutma anındaki kamera karesi')
              : Container(
                  height: 160,
                  color: c.paper,
                  alignment: Alignment.center,
                  child: _frameError.isEmpty ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) : Text(_frameError, style: context.text.bodySmall),
                ),
        ),
        const SizedBox(height: 12),
      ],
      AutoGrid(minItemWidth: 200, gap: 6, children: [
        for (final (label, value, alert) in facts)
          Row(children: [
            Text('$label: ', style: context.text.bodySmall),
            Flexible(child: Text(value, style: mono(context, size: 13, color: alert ? c.danger : c.ink), overflow: TextOverflow.ellipsis)),
          ]),
      ]),
      for (final f in a.strings('flags'))
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Pill(flagLabel(f), tone: Tone.warning),
            const SizedBox(width: 8),
            Expanded(child: Text(flagDescription(f), style: context.text.bodySmall)),
          ]),
        ),
      if (a.str('userAgent').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(a.str('userAgent'), style: context.text.bodySmall)),
      if (a.str('cameraLabel').isNotEmpty) Text('Kamera: ${a.str('cameraLabel')}', style: context.text.bodySmall),
      if (a.str('deviceHint').isNotEmpty)
        Row(children: [Text('Cihaz ipucu: ', style: context.text.bodySmall), Text(a.str('deviceHint'), style: mono(context, size: 12.5))]),
      const SizedBox(height: 14),
      TextField(controller: _note, maxLength: 500, decoration: const InputDecoration(labelText: 'Not', counterText: '')),
      const SizedBox(height: 12),
      FormError(_error),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(onPressed: _busy ? null : () => _decide('APPROVED'), icon: const Icon(Icons.check, size: 18), label: const Text('Onayla')),
        FilledButton.icon(
            onPressed: _busy ? null : () => _decide('REJECTED'), style: FilledButton.styleFrom(backgroundColor: c.danger), icon: const Icon(Icons.close, size: 18), label: const Text('Reddet')),
        if (!a.flag('excused')) OutlinedButton(onPressed: _busy ? null : () => _decide('EXCUSED'), child: const Text('İzinli say')),
        if (a.str('teacherDecision', 'NONE') != 'NONE') OutlinedButton(onPressed: _busy ? null : () => _decide('NONE'), child: const Text('Kararı kaldır')),
        TextButton(onPressed: _busy ? null : _delete, style: TextButton.styleFrom(foregroundColor: c.danger), child: const Text('Kaydı sil')),
      ]),
    ]);
  }
}

/* ---------- manual / bulk entry ---------- */

class _ManualForm extends StatefulWidget {
  const _ManualForm({required this.sessionId, required this.roster, required this.present, required this.studentNo, required this.excused});
  final int sessionId;
  final List<Json> roster;
  final Set<String> present;
  final String studentNo;
  final bool excused;
  @override
  State<_ManualForm> createState() => _ManualFormState();
}

class _ManualFormState extends State<_ManualForm> {
  late final _no = TextEditingController(text: widget.studentNo);
  final _note = TextEditingController();
  final _noteFocus = FocusNode();
  late bool _excused = widget.excused;
  String _error = '';

  @override
  void dispose() {
    _no.dispose();
    _note.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  /// Roster name for the number typed, as a confirmation.
  String? get _name {
    final no = _no.text.trim();
    if (no.isEmpty) return null;
    for (final r in widget.roster) {
      if (r.str('studentNo') == no) return r.str('fullName');
    }
    return null;
  }

  void _pick(String no) {
    _no.text = no;
    setState(() {});
    _noteFocus.requestFocus();
  }

  Future<void> _add() async {
    final note = _note.text.trim();
    if (_no.text.trim().isEmpty) {
      setState(() => _error = 'Geçersiz öğrenci numarası.');
      return;
    }
    final no = resolveManualNo(widget.roster, _no.text, widget.present);
    if (no == null) {
      setState(() => _error = 'Listeden bir öğrenci seçin ya da tam öğrenci numarasını yazın.');
      return;
    }
    setState(() => _error = '');
    try {
      final r = await api.post('/api/sessions/${widget.sessionId}/attendances/manual', {'studentNo': no, if (note.isNotEmpty) 'note': note, 'excused': _excused});
      if (mounted) Navigator.pop(context, Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = _name;
    final picks = name == null ? rosterMatches(widget.roster, _no.text, widget.present) : const <RosterPick>[];
    final typed = _no.text.trim();
    final noMatch = name == null && picks.isEmpty && typed.isNotEmpty && widget.roster.isNotEmpty && !RegExp(r'^\d+$').hasMatch(typed);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      TextField(
        controller: _no,
        autofocus: widget.studentNo.isEmpty,
        autocorrect: false,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => name == null && picks.isNotEmpty ? _pick(picks.first.studentNo) : _add(),
        decoration: InputDecoration(
          labelText: 'Öğrenci (numara ya da isim)',
          hintText: 'Numara ya da isim yazın',
          helperText: name ?? (noMatch ? 'Sınıf listesinde eşleşme yok.' : null),
        ),
      ),
      if (picks.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 4),
          constraints: const BoxConstraints(maxHeight: 240),
          decoration: BoxDecoration(border: Border.all(color: Theme.of(context).dividerColor), borderRadius: BorderRadius.circular(6)),
          child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
            for (final p in picks)
              ListTile(
                dense: true,
                title: Text.rich(TextSpan(children: [TextSpan(text: p.studentNo, style: mono(context)), TextSpan(text: '  ${p.fullName}')])),
                trailing: p.present ? const Text('Yoklamada var', style: TextStyle(fontSize: 12)) : null,
                onTap: () => _pick(p.studentNo),
              ),
          ]),
        ),
      const SizedBox(height: 12),
      TextField(controller: _note, focusNode: _noteFocus, maxLength: 500, onSubmitted: (_) => _add(), decoration: InputDecoration(labelText: 'Not', counterText: '', hintText: _excused ? 'İzin sebebi, örn. müsabaka, rapor' : null)),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('İzinli (devamsızlık sayılmaz)'),
        value: _excused,
        onChanged: (v) => setState(() => _excused = v ?? false),
      ),
      const SizedBox(height: 8),
      FormError(_error),
      BusyButton(onPressed: _add, label: 'Ekle', expand: true),
    ]);
  }
}

class _BulkForm extends StatefulWidget {
  const _BulkForm({required this.sessionId, required this.onAdded});
  final int sessionId;
  final VoidCallback onAdded;
  @override
  State<_BulkForm> createState() => _BulkFormState();
}

class _BulkFormState extends State<_BulkForm> {
  final _list = TextEditingController();
  final _note = TextEditingController(text: 'Toplu ekleme');
  bool _excused = false;
  String _error = '';
  Json? _result;

  @override
  void dispose() {
    _list.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final lines = _list.text.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    if (lines.isEmpty) {
      setState(() => _error = 'Liste boş.');
      return;
    }
    setState(() => _error = '');
    try {
      final note = _note.text.trim();
      final r = Map<String, dynamic>.from(await api.post('/api/sessions/${widget.sessionId}/attendances/bulk', {'studentNumbers': lines, if (note.isNotEmpty) 'note': note, 'excused': _excused}) as Map);
      if (!mounted) return;
      setState(() => _result = r);
      if (r.integer('added') > 0) {
        widget.onAdded();
        _list.clear();
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final errors = r?.strings('errors') ?? const <String>[];
    final notInRoster = r?.strings('notInRoster') ?? const <String>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      TextField(
        controller: _list,
        autofocus: true,
        maxLines: 10,
        minLines: 6,
        keyboardType: TextInputType.multiline,
        autocorrect: false,
        style: mono(context, size: 14),
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Öğrenci Numaraları', alignLabelWithHint: true, hintText: 'Her satıra bir öğrenci numarası yazın veya yapıştırın.\nTire (-) satırları atlanır.'),
      ),
      const SizedBox(height: 12),
      TextField(controller: _note, maxLength: 500, decoration: const InputDecoration(labelText: 'Not', counterText: '', hintText: 'Toplu ekleme')),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('İzinli (devamsızlık sayılmaz)'),
        value: _excused,
        onChanged: (v) => setState(() => _excused = v ?? false),
      ),
      if (r != null) ...[
        Notice('${r.integer('added')} eklendi, ${r.integer('skipped')} zaten kayıtlı.', tone: Tone.success),
        if (errors.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final e in errors) Text(e, style: context.text.bodySmall!.copyWith(color: context.sis.danger))]),
          ),
        if (notInRoster.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('${notInRoster.length} numara ders listesinde değil (eklenmedi):', style: context.text.bodySmall),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 4, children: [for (final n in notInRoster) Text(n, style: mono(context, size: 13, color: context.sis.danger))]),
        ],
        const SizedBox(height: 12),
      ],
      FormError(_error),
      Row(children: [
        Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Kapat'))),
        const SizedBox(width: 10),
        Expanded(child: BusyButton(onPressed: _list.text.trim().isEmpty ? null : _add, label: 'Ekle')),
      ]),
    ]);
  }
}
