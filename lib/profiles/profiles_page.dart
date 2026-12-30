import 'package:flutter/material.dart';

import '../app.dart';
import '../core/updates.dart';
import '../home/home_page.dart';
import '../xtream/models.dart';
import '../xtream/xtream_client.dart';
import 'profile_store.dart';

class ProfilesPage extends StatefulWidget {
  const ProfilesPage({super.key, required this.services});
  final Services services;

  @override
  State<ProfilesPage> createState() => _ProfilesPageState();
}

class _ProfilesPageState extends State<ProfilesPage> {
  late List<Profile> _profiles = widget.services.profiles.all();

  void _reload() => setState(() => _profiles = widget.services.profiles.all());

  Future<void> _open(Profile profile, [Account? account]) async {
    final XtreamLogin login;
    try {
      login = widget.services.profiles.login(profile);
    } on StateError {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(
        'This login was saved by another Windows user or PC. Remove it and add it again.')));
      return;
    }
    widget.services.log.add('profile_opened', {'profile': profile.name});
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HomePage(
      services: widget.services, profile: profile, login: login, account: account)));
  }

  Future<void> _add() async {
    final result = await showDialog<(Profile, Account)>(
      context: context, barrierDismissible: false,
      builder: (_) => _LoginDialog(services: widget.services));
    if (result == null || !mounted) return;
    _reload();
    await _open(result.$1, result.$2);
  }

  Future<void> _remove(Profile profile) async {
    final yes = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text('Remove ${profile.name}?'),
      content: const Text('This deletes its saved login, favorites and resume points from this PC.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
      ]));
    if (yes != true) return;
    widget.services.profiles.remove(profile);
    widget.services.log.add('profile_removed', {'profile': profile.name});
    _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: SingleChildScrollView(
    padding: const EdgeInsets.all(32),
    child: Column(children: [
      Text('Choose a profile', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 32),
      Wrap(spacing: 16, runSpacing: 16, alignment: WrapAlignment.center, children: [
        for (final p in _profiles) _tile(p.name, p.server.host, Icons.person,
            () => _open(p), onRemove: () => _remove(p)),
        _tile('Add profile', 'Xtream Codes login', Icons.add, _add),
      ]),
      const SizedBox(height: 24),
      VersionAndUpdate(updates: widget.services.updates),
    ]))));

  Widget _tile(String title, String subtitle, IconData icon, VoidCallback onTap,
      {VoidCallback? onRemove}) => SizedBox(width: 210, height: 190, child: Card(
    clipBehavior: Clip.antiAlias,
    child: Stack(children: [
      Positioned.fill(child: InkWell(onTap: onTap, child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 52),
          const SizedBox(height: 14),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium),
          Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall),
        ])))),
      if (onRemove != null) Positioned(top: 4, right: 4, child: IconButton(
        tooltip: 'Remove profile', icon: const Icon(Icons.close, size: 18), onPressed: onRemove)),
    ])));
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog({required this.services});
  final Services services;

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  final _name = TextEditingController(), _server = TextEditingController();
  final _user = TextEditingController(), _password = TextEditingController();
  bool _busy = false, _hidden = true;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _server, _user, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _unencrypted =>
      XtreamLogin.parseServer(_server.text)?.isScheme('http') ?? false;

  Future<void> _submit() async {
    if (_busy) return;
    final server = XtreamLogin.parseServer(_server.text);
    final user = _user.text.trim(), password = _password.text.trim();
    if (server == null || user.isEmpty || password.isEmpty) {
      return setState(() => _error = 'Enter a server address, username and password.');
    }
    setState(() { _busy = true; _error = null; });
    final login = XtreamLogin(server, user, password);
    widget.services.redactor..addSecret(user)..addSecret(password);
    final client = XtreamClient(login);
    try {
      final account = await client.account();
      final name = _name.text.trim();
      final profile = widget.services.profiles.add(name.isEmpty ? server.host : name, login);
      widget.services.log.add('login_ok', {'server': server.host, 'status': account.status});
      if (mounted) Navigator.pop(context, (profile, account));
    } on XtreamException catch (e) {
      widget.services.log.add('login_failed', {'server': server.host, 'reason': e.message});
      if (mounted) setState(() { _busy = false; _error = e.message; });
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add a profile'),
    content: SizedBox(width: 400, child: Column(mainAxisSize: MainAxisSize.min, children: [
      _field(_name, 'Profile name (optional)', autofocus: true),
      _field(_server, 'Server address', hint: 'example.com:8080', onChanged: (_) => setState(() {}),
        // Shown as part of this field, so the fields below keep their place.
        warning: _unencrypted ? 'This address is not encrypted, so others on your network could read '
            'the login. If your provider offers an https:// address, use that.' : null),
      _field(_user, 'Username'),
      _field(_password, 'Password', obscure: _hidden, suffix: IconButton(
        tooltip: _hidden ? 'Show password' : 'Hide password',
        icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
        onPressed: () => setState(() => _hidden = !_hidden))),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(
        _error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
    ])),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Connecting...' : 'Log in')),
    ]);

  Widget _field(TextEditingController controller, String label, {String? hint,
      bool obscure = false, bool autofocus = false, Widget? suffix, String? warning,
      ValueChanged<String>? onChanged}) =>
    Padding(padding: const EdgeInsets.only(top: 12), child: TextField(
      controller: controller, obscureText: obscure, autofocus: autofocus,
      enableSuggestions: false, autocorrect: false, onChanged: onChanged,
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(labelText: label, hintText: hint, suffixIcon: suffix,
          helperText: warning, helperMaxLines: 3, helperStyle: const TextStyle(color: Colors.amber),
          border: const OutlineInputBorder())));
}
