import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

import 'api.dart';
import 'ui/theme/app_colors.dart';
import 'ui/widgets/theme_sheet.dart';

class WatchScreen extends StatefulWidget {
  const WatchScreen({super.key, this.embedded = false});

  /// Bottom-nav tab ke andar embed hone par: back button nahi, title 'Videos'.
  final bool embedded;

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> {
  static const _folders = ['news', 'naat', 'cartoon'];
  static const _titles = {'news': 'News', 'naat': 'Naat', 'cartoon': 'Cartoon'};

  String _folder = 'news';
  final List<Map<String, dynamic>> _items = [];
  int _total = 0;
  int _start = 0;
  bool _loading = true;
  bool _serverDown = false;
  bool _hasMore = false;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    // Load-more double-tap par do request chal kar items skip/duplicate karti
    // thin — chalte request ke dauran dobara enter na karo.
    if (_loading && !reset) return;
    if (reset) {
      _start = 0;
    }
    setState(() {
      _loading = true;
      _serverDown = false;
    });
    try {
      final r = await http
          .get(Uri.parse('$kWatchBase/dlna.sh?folder=$_folder&start=$_start'))
          .timeout(const Duration(seconds: 12));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final items = (j['items'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      setState(() {
        if (reset) _items.clear();
        _items.addAll(items);
        _total = (j['total'] ?? items.length) as int;
        _hasMore = _items.length < _total;
        _serverDown = false;
        _loading = false;
      });
    } catch (_) {
      setState(() {
        _loading = false;
        _serverDown = true;
      });
    }
  }

  void _switchFolder(String f) {
    if (f == _folder) return;
    _folder = f;
    _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      appBar: _header(context),
      body: SafeArea(
        child: Column(
          children: [
            _heroHeader(context),
            _tabs(context),
            Expanded(child: _body(context)),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _header(BuildContext context) {
    return AppBar(
      automaticallyImplyLeading: false,
      leading: widget.embedded
          ? null
          : IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: 'Back',
            ),
      title: Text(widget.embedded ? 'Videos' : 'Watch / Videos'),
      actions: [
        IconButton(
          onPressed: () => _load(reset: true),
          icon: const Icon(Icons.refresh_rounded),
          tooltip: 'Refresh',
        ),
        const ThemeButton(),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _heroHeader(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final appColors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              cs.primaryContainer,
              appColors.bannerStart.withValues(alpha: .5),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: .5)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLowest.withValues(alpha: .55),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.play_circle_fill_rounded,
                    size: 32, color: cs.onPrimaryContainer),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Watch & Enjoy',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: cs.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_titles[_folder]} · $_total videos',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: cs.onPrimaryContainer.withValues(alpha: .82),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabs(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          for (final f in _folders) ...[
            Expanded(
              child: Material(
                color: _folder == f
                    ? cs.secondaryContainer
                    : cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  onTap: () => _switchFolder(f),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    child: Text(
                      _titles[f]!,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _folder == f
                            ? cs.onSecondaryContainer
                            : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (f != _folders.last) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Server Down tabhi jab list bhi khaali ho — "load more" ki ek fail par
    // poori list chhup jati thi.
    if (_serverDown && _items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 52, color: cs.error),
              const SizedBox(height: 14),
              Text('Server Down',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: cs.onSurface)),
              const SizedBox(height: 6),
              Text(
                'Videos server tak nahee pohanch sakte',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => _load(reset: true),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Dobara koshish'),
              ),
            ],
          ),
        ),
      );
    }

    if (_loading && _items.isEmpty) {
      return Center(child: CircularProgressIndicator(color: cs.primary));
    }

    if (_items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.video_library_outlined,
                size: 48, color: cs.onSurfaceVariant),
            const SizedBox(height: 12),
            Text('Koi video nahi',
                style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
          ],
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 0.78,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: _items.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= _items.length) {
          return Center(
            child: FilledButton.icon(
              onPressed: _loading
                  ? null
                  : () {
                      _start = _items.length;
                      _load();
                    },
              icon: const Icon(Icons.expand_more_rounded),
              label: const Text('Aur videos'),
            ),
          );
        }
        return _videoCard(context, _items[i]);
      },
    );
  }

  Widget _videoCard(BuildContext context, Map<String, dynamic> item) {
    final cs = Theme.of(context).colorScheme;
    final title = (item['title'] ?? '') as String;
    final dur = (item['dur'] ?? '') as String;
    final thumb = (item['thumb'] ?? '') as String;
    final url = (item['url'] ?? '') as String;
    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (url.isEmpty) return;
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => VideoPlayerScreen(url: url, title: title),
          ));
        },
        borderRadius: BorderRadius.circular(28),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (thumb.isNotEmpty)
                        Image.network(
                          thumb,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _thumbFallback(),
                        )
                      else
                        _thumbFallback(),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer.withValues(alpha: .9),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.play_arrow_rounded,
                              size: 24, color: cs.onPrimaryContainer),
                        ),
                      ),
                      if (dur.isNotEmpty)
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: .65),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              dur,
                              style: const TextStyle(
                                  fontSize: 10,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface),
                    ),
                    if (dur.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(Icons.schedule_rounded,
                              size: 13, color: cs.onSurfaceVariant),
                          const SizedBox(width: 4),
                          Text(
                            dur,
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _thumbFallback() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(Icons.play_circle_outline_rounded,
          size: 44, color: cs.onSurfaceVariant),
    );
  }
}

class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({super.key, required this.url, required this.title});
  final String url;
  final String title;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late VideoPlayerController _c;
  bool _ready = false;
  bool _showControls = true;
  bool _landscape = false;
  String? _err;
  double _speed = 1.0;
  bool _ended = false;
  bool _buffering = false;
  Timer? _hideTimer;
  Offset? _dblPos;
  String? _seekHint;
  Timer? _seekHintTimer;

  static const _speeds = [0.5, 1.0, 1.25, 1.5, 2.0];

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  void _initPlayer() {
    _c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _c.addListener(_onTick);
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() => _ready = true);
      _c.play();
      _scheduleHide();
    }).catchError((_) {
      if (mounted) setState(() => _err = 'Video load nahi hui');
    });
  }

  void _onTick() {
    if (!mounted) return;
    final v = _c.value;
    final ended =
        v.duration.inMilliseconds > 0 && v.position >= v.duration;
    final buffering = v.isBuffering && v.isPlaying && !ended;
    if (ended != _ended || buffering != _buffering) {
      setState(() {
        _ended = ended;
        _buffering = buffering;
      });
    } else {
      setState(() {});
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _c.value.isPlaying) {
        setState(() => _showControls = false);
      }
    });
  }

  void _showControlsNow() {
    if (!_showControls) setState(() => _showControls = true);
    _scheduleHide();
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHide();
  }

  void _seekBy(int seconds) {
    final v = _c.value;
    var t = v.position + Duration(seconds: seconds);
    if (t < Duration.zero) t = Duration.zero;
    if (v.duration.inMilliseconds > 0 && t > v.duration) t = v.duration;
    _c.seekTo(t);
    _showSeekHint(seconds);
    _showControlsNow();
    if (_ended) setState(() => _ended = false);
  }

  void _showSeekHint(int seconds) {
    setState(() => _seekHint = seconds > 0 ? '+${seconds}s' : '−${-seconds}s');
    _seekHintTimer?.cancel();
    _seekHintTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _seekHint = null);
    });
  }

  void _cycleSpeed() {
    final i = _speeds.indexOf(_speed);
    _speed = _speeds[(i + 1) % _speeds.length];
    _c.setPlaybackSpeed(_speed);
    _showControlsNow();
    setState(() {});
  }

  void _togglePlay() {
    final v = _c.value;
    if (v.isPlaying) {
      _c.pause();
      setState(() {
        _showControls = true;
        _ended = false;
      });
    } else {
      if (_ended) _c.seekTo(Duration.zero);
      _c.play();
      setState(() {
        _ended = false;
        _showControls = true;
      });
      _scheduleHide();
    }
    setState(() {});
  }

  void _toggleMute() {
    _c.setVolume(_c.value.volume > 0 ? 0 : 1);
    _showControlsNow();
    setState(() {});
  }

  void _retry() {
    setState(() {
      _err = null;
      _ready = false;
    });
    _c.removeListener(_onTick);
    _c.dispose();
    _initPlayer();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _seekHintTimer?.cancel();
    _c.removeListener(_onTick);
    _c.dispose();
    _restoreOrient();
    super.dispose();
  }

  void _restoreOrient() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  void _toggleLandscape() {
    setState(() => _landscape = !_landscape);
    SystemChrome.setPreferredOrientations([
      if (_landscape) DeviceOrientation.landscapeLeft,
      if (_landscape) DeviceOrientation.landscapeRight,
      if (!_landscape) DeviceOrientation.portraitUp,
    ]);
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Center(child: _videoArea()),
            if (_ready && _showControls) ...[
              _topBar(),
              _bottomBar(),
            ],
            if (_seekHint != null) _seekHintOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _videoArea() {
    if (!_ready) {
      if (_err != null) return _errorBox();
      return const Center(
          child: CircularProgressIndicator(color: Colors.white70));
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleControls,
      onDoubleTapDown: (d) => _dblPos = d.localPosition,
      onDoubleTap: () {
        final w = MediaQuery.of(context).size.width;
        final x = _dblPos?.dx ?? 0;
        _seekBy(x < w / 2 ? -10 : 10);
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          AspectRatio(
            aspectRatio:
                _c.value.aspectRatio == 0 ? 16 / 9 : _c.value.aspectRatio,
            child: VideoPlayer(_c),
          ),
          if (_buffering)
            const Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: CircularProgressIndicator(color: Colors.white70),
                ),
              ),
            ),
          if (_ended)
            Positioned.fill(
              child: InkWell(
                onTap: _togglePlay,
                child: Container(
                  color: Colors.black45,
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: const BoxDecoration(
                          color: Colors.white12,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.replay_rounded,
                            size: 44, color: Colors.white),
                      ),
                      const SizedBox(height: 10),
                      const Text('Dobara chalayein',
                          style: TextStyle(
                              fontSize: 12,
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _errorBox() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.error_outline_rounded,
            size: 44, color: Colors.white54),
        const SizedBox(height: 10),
        Text(_err!,
            style: const TextStyle(fontSize: 13, color: Colors.white70)),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _retry,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Dobara koshish'),
        ),
      ],
    );
  }

  Widget _topBar() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        color: Colors.black.withValues(alpha: .5),
        child: Row(
          children: [
            IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
            ),
            Expanded(
              child: Text(widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomBar() {
    final cs = Theme.of(context).colorScheme;
    final p = _c.value.position;
    final d = _c.value.duration;
    final buffered = _c.value.buffered.isNotEmpty
        ? _c.value.buffered.last.end
        : Duration.zero;
    final bufPct = d.inMilliseconds == 0
        ? 0.0
        : (buffered.inMilliseconds / d.inMilliseconds).clamp(0.0, 1.0);
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
        color: Colors.black.withValues(alpha: .55),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: _togglePlay,
                  icon: Icon(
                      _c.value.isPlaying ? Icons.pause : Icons.play_arrow,
                      color: Colors.white),
                ),
                Text(_fmt(p),
                    style: const TextStyle(
                        fontSize: 11, color: Colors.white70)),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6),
                      overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 12),
                      activeTrackColor: cs.primary,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                    ),
                    child: Slider(
                      value: d.inMilliseconds == 0
                          ? 0.0
                          : p.inMilliseconds
                              .clamp(0, d.inMilliseconds)
                              .toDouble(),
                      max: d.inMilliseconds == 0
                          ? 1.0
                          : d.inMilliseconds.toDouble(),
                      onChanged: (v) {
                        _c.seekTo(Duration(milliseconds: v.round()));
                        _showControlsNow();
                      },
                    ),
                  ),
                ),
                Text(_fmt(d),
                    style: const TextStyle(
                        fontSize: 11, color: Colors.white70)),
              ],
            ),
            const SizedBox(height: 2),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: bufPct,
                minHeight: 2,
                backgroundColor: Colors.white12,
                color: Colors.white38,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                IconButton(
                  onPressed: _toggleMute,
                  icon: Icon(
                      _c.value.volume > 0
                          ? Icons.volume_up
                          : Icons.volume_off,
                      color: Colors.white),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _cycleSpeed,
                  style: TextButton.styleFrom(
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                  ),
                  child: Text('${_speed}x',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 4),
                IconButton(
                  onPressed: _toggleLandscape,
                  icon: Icon(
                      _landscape
                          ? Icons.fullscreen_exit
                          : Icons.fullscreen,
                      color: Colors.white),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _seekHintOverlay() {
    return Positioned.fill(
      child: IgnorePointer(
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                    _seekHint!.startsWith('+')
                        ? Icons.fast_forward_rounded
                        : Icons.fast_rewind_rounded,
                    color: Colors.white,
                    size: 22),
                const SizedBox(width: 8),
                Text(_seekHint!,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
