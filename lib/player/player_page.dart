import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../movies/movie_title.dart';
import '../xtream/models.dart';
import 'movie_list.dart';
import 'player_controller.dart';
import 'stall_diagnosis.dart';
import 'stats_overlay.dart';
import 'video_engine.dart';

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.create, required this.folder, required this.movies});

  /// The page owns the controller, so closing the page always stops the video.
  final PlayerController Function() create;

  /// The folder the movie was opened from, for the list at the right edge.
  final String folder;
  final List<Movie> movies;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final PlayerController player = widget.create();
  late final Widget video = player.engine.view();
  final _focus = FocusNode();
  Timer? _hide;
  bool _controls = true;
  bool _list = false;
  double? _dragging;

  @override
  void initState() {
    super.initState();
    unawaited(player.begin());
    _wake();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _focus.dispose();
    player.dispose();
    super.dispose();
  }

  void _wake() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && player.playing && _dragging == null) {
        setState(() => _controls = false);
      }
    });
    if (!_controls) setState(() => _controls = true);
  }

  void _mark() {
    player.markProblem();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Problem marked in the activity log.'),
        duration: Duration(seconds: 2), width: 340,
        behavior: SnackBarBehavior.floating));
  }

  /// One wheel notch is about 100, which matches the arrow keys' 5%.
  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    player.setVolume(player.volume - event.scrollDelta.dy / 20);
    _wake(); // Shows the volume slider.
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final step = keys.isControlPressed
        ? const Duration(minutes: 5)
        : keys.isShiftPressed ? const Duration(minutes: 1) : const Duration(seconds: 10);
    final repeat = event is KeyRepeatEvent;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft: player.skip(-step);
      case LogicalKeyboardKey.arrowRight: player.skip(step);
      case LogicalKeyboardKey.arrowUp: player.setVolume(player.volume + 5);
      case LogicalKeyboardKey.arrowDown: player.setVolume(player.volume - 5);
      case LogicalKeyboardKey.space when !repeat: player.togglePlay();
      case LogicalKeyboardKey.keyF when !repeat: player.setFullscreen(!player.fullscreen);
      case LogicalKeyboardKey.keyI when !repeat: player.toggleStats();
      case LogicalKeyboardKey.keyM when !repeat: _mark();
      case LogicalKeyboardKey.escape when !repeat:
        player.fullscreen ? player.setFullscreen(false) : Navigator.pop(context);
      default: return KeyEventResult.ignored;
    }
    _wake();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) player.leaving();
    },
    child: Scaffold(
    backgroundColor: Colors.black,
    body: Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final show = _controls || !player.playing || player.failed || player.finished;
          return MouseRegion(
            cursor: show ? SystemMouseCursors.basic : SystemMouseCursors.none,
            onHover: (_) => _wake(),
            child: Stack(fit: StackFit.expand, children: [
              Listener(
                behavior: HitTestBehavior.opaque,
                onPointerSignal: _onWheel,
                child: GestureDetector(
                  onTap: () { _focus.requestFocus(); _wake(); },
                  onDoubleTap: () => player.setFullscreen(!player.fullscreen),
                  child: PlayerPageProbe(player: player, child: video))),
              if (player.showStats)
                Positioned(top: 72, left: 16, child: StatsOverlay(player: player)),
              // The key makes the box appear again for each new movie.
              Positioned(top: 72, left: 16,
                  child: OpeningInfo(key: ValueKey(player.movie.id), player: player)),
              _status(),
              IgnorePointer(
                ignoring: !show,
                child: AnimatedOpacity(
                  opacity: show ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  // Every control has a key, so arrows always mean "skip".
                  child: ExcludeFocus(child: _controlLayer()))),
              _movieList(),
            ]),
          );
        }),
    ),
  ));

  /// Opens when the mouse touches the right edge, closes when it leaves the list.
  Widget _movieList() => Positioned(
    top: 0, right: 0, bottom: 0, width: _list ? 360 : 16,
    child: MouseRegion(
      cursor: _list ? SystemMouseCursors.basic : MouseCursor.defer,
      onEnter: (_) => setState(() => _list = true),
      onExit: (_) => setState(() => _list = false),
      child: _list
          ? ExcludeFocus(child: MovieList(folder: widget.folder, movies: widget.movies,
              current: player.movie, onPick: player.playMovie))
          : const SizedBox.expand()));

  Widget _status() {
    if (player.failed) {
      return Center(child: _card([
        const Text('This video stopped', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(player.diagnosis.message.isEmpty
            ? 'The player could not open it.' : player.diagnosis.message,
            textAlign: TextAlign.center),
        const SizedBox(height: 16),
        FilledButton(onPressed: player.retry, child: const Text('Try again')),
      ]));
    }
    final cause = player.diagnosis.cause;
    if (cause == StallCause.none || player.finished) return const SizedBox.shrink();
    return Center(child: _card([
      if (cause != StallCause.pcTooSlow)
        const SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3)),
      const SizedBox(height: 12),
      Text(player.diagnosis.message, textAlign: TextAlign.center),
      if (player.slow) ...[
        const SizedBox(height: 12),
        // Without focus, so the arrow keys keep meaning "skip".
        ExcludeFocus(child: OutlinedButton(onPressed: player.retry, child: const Text('Try again'))),
      ],
    ]));
  }

  Widget _card(List<Widget> children) => Container(
    constraints: const BoxConstraints(maxWidth: 420),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(12)),
    child: Column(mainAxisSize: MainAxisSize.min, children: children));

  Widget _controlLayer() {
    final total = player.duration.inMilliseconds.toDouble();
    final now = _dragging ??
        player.shownPosition.inMilliseconds.toDouble().clamp(0.0, total);
    Widget skip(IconData icon, String tip, Duration by) => IconButton(
      icon: Icon(icon), tooltip: tip, onPressed: total == 0 ? null : () => player.skip(by));
    Widget label(String text, String tip, Duration by) => Tooltip(
      message: tip,
      child: TextButton(
        onPressed: total == 0 ? null : () => player.skip(by), child: Text(text)));
    return Column(children: [
      Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 24),
        decoration: const BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Colors.black87, Colors.transparent])),
        child: Row(children: [
          IconButton(tooltip: 'Back (Esc)', icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.pop(context)),
          const SizedBox(width: 8),
          Expanded(child: MovieTitle(player.movie, maxLines: 1,
              style: const TextStyle(fontSize: 18))),
          TextButton.icon(onPressed: _mark, icon: const Icon(Icons.flag_outlined, size: 18),
              label: const Text('Mark a problem')),
        ])),
      const Spacer(),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 32, 16, 12),
        decoration: const BoxDecoration(gradient: LinearGradient(
          begin: Alignment.bottomCenter, end: Alignment.topCenter,
          colors: [Colors.black87, Colors.transparent])),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text(formatTime(Duration(milliseconds: now.round()))),
            Expanded(child: Slider(
              value: now, max: total == 0 ? 1 : total,
              onChanged: total == 0 ? null : (v) => setState(() => _dragging = v),
              onChangeEnd: (v) {
                setState(() => _dragging = null);
                player.seekTo(Duration(milliseconds: v.round()));
                _wake();
              })),
            Text(formatTime(player.duration)),
          ]),
          Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4, children: [
            label('-5m', 'Back 5 minutes (Ctrl+Left)', const Duration(minutes: -5)),
            label('-1m', 'Back 1 minute (Shift+Left)', const Duration(minutes: -1)),
            skip(Icons.replay_10, 'Back 10 seconds (Left)', const Duration(seconds: -10)),
            IconButton.filled(
              iconSize: 30, tooltip: player.playing ? 'Pause (Space)' : 'Play (Space)',
              icon: Icon(player.playing ? Icons.pause : Icons.play_arrow),
              onPressed: player.togglePlay),
            skip(Icons.forward_10, 'Forward 10 seconds (Right)', const Duration(seconds: 10)),
            label('+1m', 'Forward 1 minute (Shift+Right)', const Duration(minutes: 1)),
            label('+5m', 'Forward 5 minutes (Ctrl+Right)', const Duration(minutes: 5)),
            const SizedBox(width: 24),
            _tracks(Icons.audiotrack, 'Audio', () => player.engine.audioTracks, player.selectAudio),
            _tracks(Icons.subtitles_outlined, 'Subtitles',
                () => player.engine.subtitleTracks, player.selectSubtitle),
            const Icon(Icons.volume_up, size: 20),
            SizedBox(width: 120, child: Slider(
                value: player.volume, max: 100, onChanged: player.setVolume)),
            IconButton(
              tooltip: 'Stream info (I)', isSelected: player.showStats,
              icon: const Icon(Icons.info_outline), selectedIcon: const Icon(Icons.info),
              onPressed: player.toggleStats),
            IconButton(
              tooltip: 'Fullscreen (F)',
              icon: Icon(player.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen),
              onPressed: () => player.setFullscreen(!player.fullscreen)),
          ]),
        ])),
    ]);
  }

  Widget _tracks(IconData icon, String name, List<TrackOption> Function() options,
      Future<void> Function(TrackOption) choose) => PopupMenuButton<TrackOption>(
    icon: Icon(icon), tooltip: name,
    onSelected: (track) => unawaited(choose(track)),
    itemBuilder: (_) {
      final list = options();
      return [
        if (list.isEmpty) PopupMenuItem(enabled: false, child: Text('No $name found')),
        for (final t in list)
          CheckedPopupMenuItem(value: t, checked: t.selected, child: Text(t.label)),
      ];
    });
}

/// Lets tests reach the controller of the open player.
class PlayerPageProbe extends StatelessWidget {
  const PlayerPageProbe({super.key, required this.player, required this.child});
  final PlayerController player;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
