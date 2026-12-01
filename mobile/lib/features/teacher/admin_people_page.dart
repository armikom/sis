import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/json.dart';
import '../../ui/widgets.dart';
import 'common.dart';

/// `/t/admin/people` — system admins: list, search, create, edit and soft-delete people.
class AdminPeoplePage extends StatefulWidget {
  const AdminPeoplePage({super.key});
  @override
  State<AdminPeoplePage> createState() => _AdminPeoplePageState();
}

class _AdminPeoplePageState extends State<AdminPeoplePage> {
  final _query = TextEditingController();
  List<Json>? _people;
  String _error = '';
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _error = '';
      _loading = true;
    });
    try {
      final r = asJsonList(await api.getList('/api/admin/persons', query: {'q': _query.text.trim()}));
      if (mounted) setState(() => _people = r);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([Json? person]) async {
    final saved = await showAdaptiveSheet<bool>(context, title: person == null ? 'Yeni kişi' : 'Kişiyi düzenle', maxWidth: 620, builder: (_) => _PersonForm(person: person));
    if (saved == true) await _load();
  }

  Future<void> _remove(Json p) async {
    if (!await confirmDialog(context,
        title: '${p.str('fullName')} silinsin mi?', message: 'Bu kişi silinsin mi? Giriş yapamaz ve tüm ders listelerinden düşer; kayıtları kalır.', confirmLabel: 'Sil', danger: true)) {
      return;
    }
    try {
      await api.delete('/api/admin/persons/${p.integer('id')}');
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Widget _status(Json p) => p.flag('deleted') ? const Pill('Silindi', tone: Tone.danger) : Pill(p.flag('active') ? 'Aktif' : 'Pasif', tone: p.flag('active') ? Tone.success : Tone.danger);

  @override
  Widget build(BuildContext context) {
    final people = _people;
    final me = auth.me?.id;
    final c = context.sis;
    Widget actions(Json p) => Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(tooltip: 'Düzenle', visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => _edit(p)),
          if (!p.flag('deleted'))
            IconButton(
              tooltip: p.integer('id') == me ? 'Kendinizi silemezsiniz' : 'Sil',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.delete_outline, size: 18, color: p.integer('id') == me ? c.line : c.danger),
              onPressed: p.integer('id') == me ? null : () => _remove(p),
            ),
        ]);
    return PageScaffold(
      title: 'Kişiler',
      maxWidth: 1100,
      onRefresh: _load,
      actions: [
        if (context.isCompact)
          IconButton(tooltip: 'Yeni kişi', icon: const Icon(Icons.person_add_alt), onPressed: _edit)
        else
          FilledButton.icon(onPressed: _edit, icon: const Icon(Icons.person_add_alt, size: 18), label: const Text('Yeni kişi')),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: TextField(
                controller: _query,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _load(),
                decoration: const InputDecoration(hintText: 'Ad, e-posta, numara ara', prefixIcon: Icon(Icons.search, size: 20)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: _loading ? null : _load, child: const Text('Ara')),
        ]),
        const SizedBox(height: 12),
        FormError(_error),
        if (people == null)
          _error.isEmpty ? const LoadingView() : const SizedBox.shrink()
        else if (people.isEmpty)
          const EmptyView(message: 'Kişi bulunamadı.', icon: Icons.person_search_outlined)
        else if (context.isCompact)
          ListCard(children: [
            for (final p in people)
              Opacity(
                opacity: p.flag('deleted') || !p.flag('active') ? 0.6 : 1,
                child: RowTile(
                  title: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(p.str('fullName')),
                    if (p.flag('systemAdmin')) const Pill('Yönetici', tone: Tone.info),
                    _status(p),
                  ]),
                  subtitle: Text([
                    if (p.str('email').isNotEmpty) p.str('email'),
                    if (p.str('studentNo').isNotEmpty) 'No ${p.str('studentNo')}',
                    if (p.str('username').isNotEmpty) '@${p.str('username')}',
                    if (p.str('nickname').isNotEmpty) p.str('nickname'),
                  ].join(' · ')),
                  trailing: actions(p),
                  onTap: () => _edit(p),
                ),
              ),
          ])
        else
          TableCard(
            minWidth: 860,
            columns: const ['Ad Soyad', 'E-posta', 'Öğrenci No', 'Kullanıcı adı', 'Takma ad', 'Durum', ''],
            rows: [
              for (final p in people)
                [
                  Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(p.str('fullName'), style: TextStyle(color: p.flag('deleted') || !p.flag('active') ? c.muted : c.ink, fontWeight: FontWeight.w500)),
                    if (p.flag('systemAdmin')) const Pill('Yönetici', tone: Tone.info),
                  ]),
                  Text(p.str('email'), style: context.text.bodySmall),
                  Text(p.str('studentNo'), style: mono(context, size: 13.5)),
                  Text(p.str('username')),
                  Text(p.str('nickname'), style: context.text.bodySmall),
                  Align(alignment: Alignment.centerLeft, child: _status(p)),
                  Align(alignment: Alignment.centerRight, child: actions(p)),
                ],
            ],
          ),
      ]),
    );
  }
}

class _PersonForm extends StatefulWidget {
  const _PersonForm({this.person});
  final Json? person;
  @override
  State<_PersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends State<_PersonForm> {
  late final _name = TextEditingController(text: widget.person?.str('fullName') ?? '');
  late final _email = TextEditingController(text: widget.person?.str('email') ?? '');
  late final _no = TextEditingController(text: widget.person?.str('studentNo') ?? '');
  late final _username = TextEditingController(text: widget.person?.str('username') ?? '');
  final _password = TextEditingController();
  late bool _active = widget.person == null || (widget.person!.flag('active') && !widget.person!.flag('deleted'));
  late bool _admin = widget.person?.flag('systemAdmin') ?? false;
  String _error = '';

  int? get _editId => widget.person?.integer('id');
  bool get _isMe => _editId != null && _editId == auth.me?.id;

  @override
  void dispose() {
    for (final c in [_name, _email, _no, _username, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Ad Soyad gerekli.');
      return;
    }
    if (_password.text.isNotEmpty && _password.text.length < 8) {
      setState(() => _error = 'Şifre en az 8 karakter olmalı.');
      return;
    }
    setState(() => _error = '');
    // Empty strings clear e-mail / number / username on the server; the password is only sent when typed.
    final body = <String, dynamic>{
      'fullName': _name.text.trim(),
      'email': _email.text.trim(),
      'studentNo': _no.text.trim(),
      'username': _username.text.trim(),
      'active': _active,
      'systemAdmin': _admin,
      if (_password.text.isNotEmpty) 'password': _password.text,
    };
    try {
      if (_editId != null) {
        await api.patch('/api/admin/persons/$_editId', body);
      } else {
        await api.post('/api/admin/persons', body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        AutoGrid(minItemWidth: 220, gap: 12, children: [
          TextField(controller: _name, autofocus: widget.person == null, maxLength: 200, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Ad Soyad', counterText: '')),
          TextField(controller: _email, keyboardType: TextInputType.emailAddress, autocorrect: false, decoration: const InputDecoration(labelText: 'E-posta')),
          TextField(controller: _no, keyboardType: TextInputType.number, style: mono(context), decoration: const InputDecoration(labelText: 'Öğrenci No')),
          TextField(controller: _username, autocorrect: false, decoration: const InputDecoration(labelText: 'Kullanıcı adı')),
          TextField(
            controller: _password,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(labelText: 'Şifre', helperText: _editId != null ? 'Değiştirmek için doldurun' : 'İsteğe bağlı, en az 8 karakter'),
          ),
        ]),
        const SizedBox(height: 4),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Aktif'), value: _active, onChanged: _isMe ? null : (v) => setState(() => _active = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Sistem yöneticisi'), value: _admin, onChanged: _isMe ? null : (v) => setState(() => _admin = v)),
        const SizedBox(height: 8),
        FormError(_error),
        BusyButton(onPressed: _save, label: 'Kaydet', expand: true),
      ]);
}
