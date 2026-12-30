import 'dart:async';

import 'package:flutter/material.dart';

import '../app.dart';
import '../core/updates.dart';
import '../movies/movies_page.dart';
import '../profiles/profile_store.dart';
import '../xtream/models.dart';
import '../xtream/xtream_client.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.services, required this.profile,
    required this.login, this.account});
  final Services services;
  final Profile profile;
  final XtreamLogin login;
  final Account? account;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final _client = XtreamClient(widget.login);
  late Account? _account = widget.account;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_account == null) unawaited(_check());
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final account = await _client.account();
      if (mounted) setState(() => _account = account);
    } on XtreamException catch (e) {
      widget.services.log.add('account_check_failed', {'reason': e.message});
      if (mounted) setState(() => _error = e.message);
    }
  }

  String get _summary {
    final a = _account;
    if (a == null) return _error ?? 'Checking your subscription...';
    final e = a.expires;
    return [
      a.status,
      if (e != null) 'expires ${e.year}-${'${e.month}'.padLeft(2, '0')}-${'${e.day}'.padLeft(2, '0')}',
      if (a.limit != null) '${a.active ?? 0} of ${a.limit} connections in use',
    ].join('  |  ');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.profile.name),
      actions: [VersionAndUpdate(updates: widget.services.updates)]),
    body: Center(child: SingleChildScrollView(child: Column(children: [
      Text('What do you want to watch?', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 32),
      Wrap(spacing: 20, runSpacing: 20, alignment: WrapAlignment.center, children: [
        _tile('Live TV', Icons.live_tv, null),
        _tile('Movies', Icons.movie_outlined, () => Navigator.push(context,
          MaterialPageRoute<void>(builder: (_) => MoviesPage(
            services: widget.services, client: _client, profileId: widget.profile.id)))),
        _tile('Series', Icons.video_library_outlined, null),
      ]),
      const SizedBox(height: 32),
      Text(_summary),
    ]))));

  Widget _tile(String title, IconData icon, VoidCallback? onTap) => Opacity(
    opacity: onTap == null ? 0.45 : 1,
    child: SizedBox(width: 230, height: 230, child: Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Column(
        mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 72, color: onTap == null ? null : Theme.of(context).colorScheme.primary),
          const SizedBox(height: 18),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          if (onTap == null) const Text('Coming next'),
        ])))));
}
