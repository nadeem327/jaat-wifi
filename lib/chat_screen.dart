import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';

import 'api.dart';
import 'chat_friends_logic.dart';
import 'chat_ui_logic.dart';
import 'friend_rename.dart';
import 'notif.dart';
import 'sync_service.dart';
import 'theme.dart';
import 'ui/theme/app_colors.dart';
import 'ui/widgets/theme_sheet.dart';
import 'ui/chat/chat_bubble.dart';
import 'ui/chat/chat_chrome.dart';
import 'ui/chat/chat_composer.dart';
import 'ui/chat/chat_emoji.dart';
import 'ui/chat/chat_header.dart';
import 'ui/chat/chat_list.dart';
import 'ui/chat/chat_reactions.dart';
import 'ui/chat/chat_selection.dart';
import 'ui/chat/chat_theme.dart';
import 'ui/chat/chat_typing.dart';
import 'ui/chat/chat_unread.dart';

// Chat screen — sirf UI. Saara Matrix data (messages, receipts, presence,
// unread) SyncService (global loop) se aata hai. Ye screen service se listen
// karti hai aur send/read operations service ko delegate karti hai.
class ChatScreen extends StatefulWidget {
  final MatrixSession session;
  // Admin chat = null. Friend chat = us friend room ka id; UI/admin jaisa hi.
  final String? friendRoomId;
  const ChatScreen({super.key, required this.session, this.friendRoomId});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late MatrixSession s = widget.session;
  final SyncService svc = SyncService.I;
  bool get _friendMode => widget.friendRoomId != null;
  FriendRoom? get _friendRoom =>
      _friendMode ? svc.friendRooms[widget.friendRoomId] : null;
  ValueNotifier<List<ChatMsg>> get _msgNotifier =>
      _friendRoom?.msgs ?? svc.msgs;

  /// Doosre taraf ka naam — reply/quote mein dikhane ke liye.
  String get _peerName {
    if (!_friendMode) return 'Admin';
    final n = _friendRoom?.displayName.trim() ?? '';
    if (n.isNotEmpty) return n;
    // friendId abhi resolve nahi hua — room id (!xxxx) na dikhao, dost.
    return 'Dost';
  }

  final _scroll = ScrollController();
  final _input = TextEditingController();
  final _focus = FocusNode();

  bool _syncing = false;
  bool _adminOnline = false;
  int _adminLastAgo = 0;
  int _consecFail = 0;
  bool _histLoaded = false;
  bool _histFailed = false;
  bool _hasMore = false;
  int _prevCount = 0;
  bool _prevHistLoaded = false;
  String? _lastMsgId;
  bool _didInitialJump = false;
  bool _userNearBottom = true;

  /// Is timestamp ke baad wale messages "unread" — separator wahi lagta hai.
  int _unreadFrom = 0;
  double _lastScrollPixels = 0;
  double _lastMaxExtent = 0;
  int _newMsgCount = 0;
  // Multi-select delete (long press).
  bool _selecting = false;
  final Set<String> _selected = {};
  // Reply/quote — jis message ka jawab de rahe hain (null = normal send).
  ReplyRef? _replyTo;
  // Typing — faisla nextTypingAction() karta hai (chat_ui_logic.dart).
  int _lastTypingSentMs = 0;
  int _lastKeystrokeMs = 0;
  bool _typingActive = false;
  Timer? _typingStopT;

  // WhatsApp-style recording state
  bool _recording = false;
  bool _recordStarting = false; // guard across awaits (no double start)
  bool _recordStopping = false; // guard across await in stop()
  bool _recordLocked = false; // upar slide -> lock (trash/send/pause)
  bool _recordCancel = false; // left slide -> cancel
  bool _lockJustSet = false; // release after lock must keep recording
  // Drag/timer ke liye alag notifier — poori screen (message list) rebuild NAHI
  // hoti, sirf recording bar/mic repaint hota hai (pehle 200ms setState = jank).
  final ValueNotifier<Offset> _dragRev = ValueNotifier(Offset.zero);
  final ValueNotifier<int> _recRev = ValueNotifier(0);
  bool _recordPaused = false; // locked mode pause/play
  bool _gestureReleasedDuringStart =
      false; // finger release ho gayi par start abhi pending
  VoiceElapsed? _voiceElapsed; // excludes paused time from duration
  List<int> _recWave = [];
  Timer? _recT;
  StreamSubscription<Amplitude>? _ampSub;
  // playback — ek waqt mein ek hi audio
  String? _playingUrl;
  Duration _audioPos = Duration.zero;
  Duration _audioDur = Duration.zero;
  String? _playbackTempPath;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlayerState>? _playerSub;
  final List<ValueNotifier> _svcListens = [];

  final _recorder = AudioRecorder();
  final _audio = AudioPlayer();
  final Map<String, List<int>> _voiceCache = {};

  // Media (image/video) ka per-url future cache — FutureBuilder mein seedha
  // Api.mxDownload dene se har rebuild (keyboard, typing tick, scroll) par naya
  // download shuru hota tha. Ab ek url = ek future.
  final Map<String, Future<List<int>>> _mediaFut = {};

  Future<List<int>> _mediaFuture(String url) {
    final f = _mediaFut.putIfAbsent(
      url,
      () => Api.mxDownload(s.hs, s.token, url),
    );
    if (_mediaFut.length > 24) {
      _mediaFut.remove(_mediaFut.keys.first);
    }
    return f;
  }

  /// Retry par cache se hatao, phir rebuild — warna wahi failed future dobara
  /// dikhta rehta hai.
  void _mediaRetry(String url) {
    _mediaFut.remove(url);
    if (mounted) setState(() {});
  }

  static const _quickChips = [
    'Shukriya',
    'Payment kar di',
    'Internet nahi chal raha',
    'Voucher chahiye',
  ];

  @override
  void initState() {
    super.initState();
    _input.addListener(_onInput);
    _bindSync();
    // Chat khulne ke waqt ka "last read" — iske baad ke messages unread
    // (WhatsApp jaisa: visit ke dauran separator apni jagah rehta hai).
    _unreadFrom = _friendMode
        ? (_friendRoom?.readTs ?? 0)
        : svc.adminReadTs.value;
    _playerSub = _audio.playerStateStream.listen((ps) {
      if (!mounted) return;
      if (ps.processingState == ProcessingState.completed) {
        setState(() {
          _playingUrl = null;
          _audioPos = Duration.zero;
          _audioDur = Duration.zero;
        });
      } else if (ps.processingState == ProcessingState.idle) {
        if (_playingUrl != null) setState(() => _playingUrl = null);
      }
    });
    _posSub = _audio.positionStream.listen((p) {
      if (mounted) setState(() => _audioPos = p);
    });
    _scroll.addListener(_onScroll);
    // service se session sync (agar main_screen ne attach nahi kiya)
    if (svc.session == null || svc.session!.token != s.token) {
      svc.attachSession(s);
    }
    // chat khula -> visible; jo messages hain sab read (badge 0)
    svc.chatVisible.value = true;
    // WhatsApp jaisa: chat kholte hi us chat ki notification hata do.
    if (_friendMode) {
      cancelRoomNotif(widget.friendRoomId!);
      svc.activeFriendRoom.value = widget.friendRoomId!;
      svc.markFriendRead(widget.friendRoomId!);
      svc.loadFriendHistory(widget.friendRoomId!);
    } else {
      cancelAdminNotif();
    }
    // pehle se load messages par "grew" ka false alarm nahi; histLoaded transition bhi track
    _prevCount = _msgNotifier.value.length;
    _prevHistLoaded = _friendMode
        ? (_friendRoom?.histLoaded ?? false)
        : svc.histLoaded.value;
    final existing = _msgNotifier.value;
    _lastMsgId = existing.isNotEmpty ? existing.last.id : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sendReadLatest();
      if (!_didInitialJump) _scrollToBottom(markInitial: true);
    });
  }

  void _bindSync() {
    final listens = <ValueNotifier>[
      _msgNotifier,
      svc.syncing,
      svc.consecFail,
      svc.histLoaded,
      svc.histFailed,
      svc.hasMore,
      svc.adminOnline,
      svc.adminLastActiveAgo,
      svc.adminReadTs,
      svc.adminReadEventId,
      svc.reactionRev,
    ];
    if (_friendMode)
      listens.addAll([
        svc.friendRoomsRev,
        svc.friendOnline,
        svc.friendLastActiveAgo,
      ]);
    for (final n in listens) {
      n.addListener(_onSync);
      _svcListens.add(n);
    }
  }

  void _onSync() {
    if (!mounted) return;
    final list = _msgNotifier.value;
    final lastId = list.isNotEmpty ? list.last.id : null;
    final grew = list.length > _prevCount;
    // Purane messages list ke START me prepend hote hain, naye END me append.
    // Last id same rahe to ye history prepend hai — bottom par nahi jana.
    final appended = grew && lastId != null && lastId != _lastMsgId;
    final prepended = grew && lastId != null && lastId == _lastMsgId;
    final fr = _friendRoom;
    final histLoaded = _friendMode
        ? (fr?.histLoaded ?? false)
        : svc.histLoaded.value;
    final histFailed = _friendMode
        ? (fr?.histFailed ?? false)
        : svc.histFailed.value;
    final hasMore = _friendMode ? (fr?.hasMore ?? false) : svc.hasMore.value;
    final historyJustLoaded = histLoaded && !_prevHistLoaded;
    final intent = decideScrollIntent(
      initialJumpDone: _didInitialJump,
      appendedNewMessage: appended,
      prependedOlderMessage: prepended,
      userNearBottom: _userNearBottom,
      historyJustLoaded: historyJustLoaded,
    );
    final nextNewCount = _userNearBottom
        ? 0
        : (appended && intent == ChatScrollIntent.none
              ? _newMsgCount + 1
              : _newMsgCount);
    _prevCount = list.length;
    _lastMsgId = lastId;
    _prevHistLoaded = histLoaded;
    setState(() {
      _syncing = _friendMode ? false : svc.syncing.value;
      if (_friendMode) {
        _adminOnline = svc.friendOnline.value;
        _adminLastAgo = svc.friendLastActiveAgo.value;
      } else {
        _adminOnline = svc.adminOnline.value;
        _adminLastAgo = svc.adminLastActiveAgo.value;
      }
      _consecFail = _friendMode ? 0 : svc.consecFail.value;
      _histLoaded = histLoaded;
      _histFailed = histFailed;
      _hasMore = hasMore;
      _newMsgCount = nextNewCount;
    });
    if (intent == ChatScrollIntent.jumpToLatest) {
      _scrollToBottom(markInitial: !_didInitialJump);
    } else if (intent == ChatScrollIntent.preserveAnchor) {
      _preserveScrollAnchor();
    }
    // chat khula hai -> aakhri INCOMING message read (double-tick + badge 0).
    // Apne message par read receipt nahi jata — wo peer parhta hai, hum nahi.
    if (list.isNotEmpty && svc.chatVisible.value && !svc.background) {
      _markLatestIncoming(list);
    }
  }

  /// Aakhri incoming (peer) message ko read mark karo. Sab apne hi hon to kuch
  /// nahi karta (pehle har non-pending apne message par bhi receipt jata tha).
  void _markLatestIncoming(List<ChatMsg> list) {
    for (final m in list.reversed) {
      if (!m.mine) {
        _mark(m.id);
        return;
      }
    }
  }

  void _mark(String eventId) {
    if (_friendMode) {
      svc.markFriendRead(widget.friendRoomId!, eventId: eventId);
    } else {
      svc.markRead(eventId);
    }
  }

  void _sendReadLatest() {
    final list = _msgNotifier.value;
    if (list.isNotEmpty) _markLatestIncoming(list);
  }

  void _onInput() {
    if (mounted) setState(() {}); // mic<->send toggle (task 2)
  }

  @override
  void dispose() {
    svc.chatVisible.value = false;
    if (_friendMode) {
      svc.markFriendRead(widget.friendRoomId!);
      if (svc.activeFriendRoom.value == widget.friendRoomId) {
        svc.activeFriendRoom.value = '';
      }
    }
    for (final n in _svcListens) {
      n.removeListener(_onSync);
    }
    _playerSub?.cancel();
    _posSub?.cancel();
    _ampSub?.cancel();
    _recT?.cancel();
    _dragRev.dispose();
    _recRev.dispose();
    _typingStopT?.cancel();
    if (_typingActive) svc.setTyping(false, roomId: widget.friendRoomId);
    _scroll.dispose();
    _input.dispose();
    _focus.dispose();
    if (_playbackTempPath != null) deleteFileQuietly(_playbackTempPath!);
    if (_recording) {
      final rec = _recorder;
      rec
          .stop()
          .then((p) async {
            if (p != null) await deleteFileQuietly(p);
          })
          .catchError((_) {})
          .whenComplete(() => rec.dispose());
    } else {
      _recorder.dispose();
    }
    _audio.dispose();
    super.dispose();
  }

  // ---------- send ----------
  void _sendText(String text) {
    if (text.trim().isEmpty) return;
    _input.clear();
    _focus.unfocus();
    final reply = _replyTo;
    if (reply != null) setState(() => _replyTo = null);
    svc.sendText(text, roomId: widget.friendRoomId, reply: reply);
    _scrollToBottom();
  }

  // ---------- attach (photo / video / document → Matrix) ----------
  // Pehle sirf image ka option tha. Ab bottom sheet: Photo, Video, Document.
  Future<void> _attach() async {
    if (!mounted) return;
    final cs = Theme.of(context).colorScheme;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: cs.surfaceContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(Icons.photo_library_outlined, color: cs.primary),
              title: const Text('Photo'),
              onTap: () => Navigator.pop(ctx, 'image'),
            ),
            ListTile(
              leading: Icon(Icons.videocam_outlined, color: cs.primary),
              title: const Text('Video'),
              onTap: () => Navigator.pop(ctx, 'video'),
            ),
            ListTile(
              leading: Icon(
                Icons.insert_drive_file_outlined,
                color: cs.primary,
              ),
              title: const Text('Document'),
              onTap: () => Navigator.pop(ctx, 'file'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'image':
        await _attachImage();
      case 'video':
        await _attachVideo();
      case 'file':
        await _attachFile();
    }
  }

  /// Shared upload path: file → bytes → mxc:// → sendContent.
  /// `build` msgtype ke hisaab se content banata hai (m.image / m.video / m.file).
  Future<void> _uploadAttachment({
    required String path,
    required String name,
    required String mime,
    required Map<String, dynamic> Function(String uri, int bytes) build,
    required String failMsg,
  }) async {
    try {
      final f = File(path);
      if (!f.existsSync()) return;
      final len = f.lengthSync();
      final sizeErr = attachmentSizeError(len);
      if (sizeErr != null) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(sizeErr)));
        }
        return;
      }
      final bytes = await f.readAsBytes();
      final uri = await Api.mxUpload(s.hs, s.token, name, mime, bytes);
      if (!mounted) return;
      await svc.sendContent(
        build(uri, bytes.length),
        roomId: widget.friendRoomId,
      );
      await deleteFileQuietly(path);
    } catch (e) {
      // Asli wajah snackbar + log mein — 413 (server limit) / timeout / etc.
      final msg = e.toString();
      debugPrint('[attach] fail name=$name len=? err=$msg');
      if (mounted) {
        final short = msg.length > 120 ? '${msg.substring(0, 120)}…' : msg;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$failMsg ($short)')),
        );
      }
    }
  }

  Future<void> _attachImage() async {
    try {
      final picker = ImagePicker();
      final x = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (x == null || !mounted) return;
      final mime = mimeForAttachment(x.name);
      await _uploadAttachment(
        path: x.path,
        name: x.name,
        mime: mime,
        build: (uri, bytes) => imageAttachmentContent(
          uri: uri,
          name: x.name,
          bytes: bytes,
          mime: mime,
        ),
        failMsg: 'Image attach nahi hui — dobara koshish karein',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Image attach nahi hui — dobara koshish karein'),
          ),
        );
      }
    }
  }

  Future<void> _attachVideo() async {
    try {
      final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (x == null || !mounted) return;
      final mime = mimeForAttachment(x.name);
      await _uploadAttachment(
        path: x.path,
        name: x.name,
        mime: mime,
        build: (uri, bytes) => videoAttachmentContent(
          uri: uri,
          name: x.name,
          bytes: bytes,
          mime: mime,
        ),
        failMsg: 'Video attach nahi hua — dobara koshish karein',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Video attach nahi hua — dobara koshish karein'),
          ),
        );
      }
    }
  }

  Future<void> _attachFile() async {
    try {
      // file_picker 13 mein `FilePicker.platform` hata diya gaya — ab static
      // pickFile() hai (single file, allowMultiple bhi remove ho gaya).
      final pf = await FilePicker.pickFile(type: FileType.any);
      if (pf == null || pf.path == null || !mounted) return;
      final mime = mimeForAttachment(pf.name);
      await _uploadAttachment(
        path: pf.path!,
        name: pf.name,
        mime: mime,
        build: (uri, bytes) => fileAttachmentContent(
          uri: uri,
          name: pf.name,
          bytes: bytes,
          mime: mime,
        ),
        failMsg: 'File attach nahi hui — dobara koshish karein',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File attach nahi hui — dobara koshish karein'),
          ),
        );
      }
    }
  }

  // ---------- voice record ----------
  String _recordPath = '';

  Future<void> _recordStart() async {
    log('[MIC] _recordStart enter rec=$_recording starting=$_recordStarting');
    if (_recording || _recordStarting) return;
    _recordStarting = true; // set BEFORE awaits — double long-press guard
    _gestureReleasedDuringStart = false;
    try {
      final perm = await Permission.microphone.request();
      if (!perm.isGranted) {
        _recT?.cancel();
        _ampSub?.cancel();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Mic permission nahi — Settings se allow karein'),
            ),
          );
        }
        return;
      }
      _recordPath =
          '${await _tempDir()}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      try {
        await _recorder.start(
          const RecordConfig(
            encoder: AudioEncoder.aacLc,
            bitRate: 128000,
            sampleRate: 44100,
            numChannels: 1,
          ),
          path: _recordPath,
        );
      } catch (_) {
        _recT?.cancel();
        _ampSub?.cancel();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Recording start nahi ho saka')),
          );
        }
        return;
      }
      _recWave = [];
      _ampSub?.cancel();
      // amplitude ~80ms par sample, 0-1024 normalize (task 3)
      _ampSub = _recorder
          .onAmplitudeChanged(const Duration(milliseconds: 80))
          .listen((a) {
            if (!mounted) return;
            final db = a.current;
            final v = (((db + 45) / 45).clamp(0.0, 1.0) * 1024).round().clamp(
              20,
              1024,
            );
            _recWave.add(v);
            if (_recWave.length > 80) _recWave.removeAt(0);
            _recRev.value++; // waveform foran repaint (80ms par ek bar)
          });
      if (!mounted) return;
      _voiceElapsed = VoiceElapsed(
        startMs: DateTime.now().millisecondsSinceEpoch,
      );
      setState(() {
        _recording = true;
        _recordLocked = false;
        _recordCancel = false;
        _lockJustSet = false;
        _recordPaused = false;
      });
      _recT?.cancel();
      // 200ms ticker sirf recording bar ko repaint karta hai (poori screen nahi).
      _recT = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (mounted) _recRev.value++;
      });
      // Finger release ho chuki thi (gesture khatam) is se pehle ke start complete ho —
      // recording abhi rok do, warna bejhijhak chalati rehti (stuck).
      if (_gestureReleasedDuringStart) {
        _gestureReleasedDuringStart = false;
        _recordStop(send: false);
      }
    } finally {
      _recordStarting = false;
    }
  }

  Future<void> _recordStop({required bool send}) async {
    if (!_recording || _recordStopping) return;
    _recordStopping = true;
    try {
      _recT?.cancel();
      _ampSub?.cancel();
      final durMs =
          _voiceElapsed?.elapsedMs(DateTime.now().millisecondsSinceEpoch) ?? 0;
      String? path;
      try {
        path = await _recorder.stop();
      } catch (_) {
        path = null;
      }
      if (!mounted) {
        if (path != null) await deleteFileQuietly(path);
        return;
      }
      setState(() {
        _recording = false;
        _recordLocked = false;
        _recordCancel = false;
        _lockJustSet = false;
        _recordPaused = false;
      });
      if (!send || path == null) {
        if (path != null) await deleteFileQuietly(path);
        return;
      }
      await _sendVoice(path, durMs);
    } finally {
      _recordStopping = false;
      _voiceElapsed = null;
    }
  }

  // ---------- voice send (0-byte + <1s guard) ----------
  Future<void> _sendVoice(String path, int durMs) async {
    try {
      final f = File(path);
      if (!f.existsSync() || f.lengthSync() == 0) {
        await deleteFileQuietly(path);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Voice record nahi hui (0 bytes) — dobara koshish karein',
              ),
            ),
          );
        }
        return;
      }
      if (durMs < 900) {
        await deleteFileQuietly(path);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Bahut chhoti recording — kam az kam 1 second bolein',
              ),
            ),
          );
        }
        return;
      }
      await svc.sendVoice(path, durMs, _recWave, roomId: widget.friendRoomId);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Voice upload fail')));
      }
    }
  }

  // ---------- mic gesture ----------
  void _micLongPressStart() => _recordStart();
  void _micLongPressMove(Offset d) {
    log('[MIC] screen move dx=${d.dx.toStringAsFixed(1)} '
        'dy=${d.dy.toStringAsFixed(1)} rec=$_recording '
        'locked=$_recordLocked stop=$_recordStopping');
    if (!_recording || _recordLocked || _recordStopping) return; // locked/stopping = ignore
    final decision = voiceDragDecision(dx: d.dx, dy: d.dy);
    // Cancel ho chuka ho to dobara move ignore (source: isTakeSV=0 ke baad return).
    if (_recordCancel) return;
    // Mic ka drag sirf repaint (poori screen nahi).
    _dragRev.value = d;
    if (decision.lock == _recordLocked && decision.cancel == _recordCancel) {
      return; // decision wahi — sirf mic repaint hua, screen rebuild nahi
    }
    if (decision.lock && !_recordLocked) {
      _lockJustSet = true;
      HapticFeedback.mediumImpact();
    } else if (!decision.lock) {
      _lockJustSet = false;
    }
    if (decision.cancel && !_recordCancel) HapticFeedback.selectionClick();
    setState(() {
      _recordLocked = decision.lock;
      _recordCancel = decision.cancel;
    });
    // Cancel ka indicator (red "Cancel" pill) dikhne ke liye recording yahin
    // khatam NAHI karte — release par `_micLongPressEnd` cancel karta hai.
    // Pehle move par hi stop hota tha, is liye pill ek frame se zyada nahi dikhta.
  }

  void _micLongPressEnd() {
    log('[MIC] screen end rec=$_recording locked=$_recordLocked '
        'cancel=$_recordCancel justSet=$_lockJustSet');
    if (!_recording) {
      // Recording abhi shuru nahi hui (start pending) — release ho gayi.
      // _recordStart complete hone par recording foran rokenge (stuck guard).
      _gestureReleasedDuringStart = true;
      return;
    }
    _dragRev.value = Offset.zero;
    if (_recordLocked) {
      // Pehli release lock ke baad recording jaari rakhti hai; agla press-release send.
      if (_lockJustSet) {
        _lockJustSet = false;
      } else {
        _recordStop(send: true);
      }
    } else if (_recordCancel) {
      _recordStop(send: false);
    } else {
      _recordStop(send: true);
    }
  }

  Future<void> _recordTogglePause() async {
    if (!_recording || _voiceElapsed == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_recordPaused) {
      try {
        await _recorder.resume();
        _voiceElapsed!.resume(now);
        if (mounted) setState(() => _recordPaused = false);
      } catch (_) {}
    } else {
      try {
        await _recorder.pause();
        _voiceElapsed!.pause(now);
        if (mounted) setState(() => _recordPaused = true);
      } catch (_) {}
    }
  }

  Future<String> _tempDir() async {
    final d = await getTemporaryDirectory();
    return d.path;
  }

  String _recTimeText() {
    final elapsed =
        _voiceElapsed?.elapsedMs(DateTime.now().millisecondsSinceEpoch) ?? 0;
    return formatVoiceTime(elapsed);
  }

  // ---------- media bubble ----------
  Widget _messageBubble(ChatMsg m) {
    final cs = Theme.of(context).colorScheme;
    final c = m.c;
    final mt = c['msgtype'] ?? 'm.text';
    final quote = _quoteBox(c, cs);
    Widget inner;
    if (mt == 'm.image') {
      inner = _mediaImage(c);
    } else if (mt == 'm.video') {
      inner = _mediaVideo(c);
    } else if (mt == 'm.audio') {
      inner = _mediaAudio(c);
    } else if (mt == 'm.file') {
      inner = _mediaFile(c);
    } else {
      inner = Text(
        c['body'] ?? '',
        style: TextStyle(
          fontSize: 14.5,
          color: m.mine ? cs.onPrimary : cs.onSurface,
          height: 1.4,
        ),
      );
    }

    final seen =
        m.mine &&
        svc.isSeen(m, roomId: _friendMode ? widget.friendRoomId : null);
    final tick = m.mine
        ? (m.fail
              ? '!'
              : m.pending
              ? '⏳'
              : (seen ? '✓✓ seen' : '✓'))
        : '';

    return GestureDetector(
      onLongPress: () => _showMsgActions(m),
      onTap: _selecting ? () => _toggleSelect(m.id) : null,
      child: AbsorbPointer(
        absorbing: _selecting,
        child: Align(
          alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.72,
            ),
            margin: const EdgeInsets.symmetric(vertical: 2, horizontal: 10),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: m.mine ? cs.primary : cs.surfaceContainerHigh,
              border: (_selecting && _selected.contains(m.id))
                  ? Border.all(color: cs.primary, width: 2)
                  : (m.mine
                        ? null
                        : Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.5),
                          )),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(22),
                topRight: const Radius.circular(22),
                bottomLeft: Radius.circular(m.mine ? 22 : 8),
                bottomRight: Radius.circular(m.mine ? 8 : 22),
              ),
            ),
            child: Column(
              crossAxisAlignment: m.mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_selecting)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Icon(
                      _selected.contains(m.id)
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      size: 16,
                      color: m.mine ? cs.onPrimary : cs.primary,
                    ),
                  ),
                if (quote != null) quote,
                inner,
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    text: hm(DateTime.fromMillisecondsSinceEpoch(m.ts)),
                    style: TextStyle(
                      fontSize: 10,
                      color: (m.mine ? cs.onPrimary : cs.onSurfaceVariant)
                          .withValues(alpha: 0.8),
                    ),
                    children: [
                      if (tick.isNotEmpty)
                        TextSpan(
                          text: '  $tick',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: m.fail
                                ? cs.error
                                : (seen
                                      ? context.appColors.seenTick
                                      : cs.onPrimary.withValues(alpha: 0.7)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mediaError(IconData icon, String label, {VoidCallback? onRetry}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: 200,
      height: 110,
      color: cs.surfaceContainerHighest,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 26, color: cs.error),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Dobara koshish')),
        ],
      ),
    );
  }

  Future<void> _openMediaViewer(List<int> bytes, bool video) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, __) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: Center(
                  child: video
                      ? _VideoPlayer(
                          bytes: bytes,
                          width: MediaQuery.of(ctx).size.width * 0.94,
                        )
                      : InteractiveViewer(
                          minScale: 0.5,
                          maxScale: 5,
                          child: Image.memory(
                            Uint8List.fromList(bytes),
                            fit: BoxFit.contain,
                          ),
                        ),
                ),
              ),
              Positioned(
                top: 10,
                right: 10,
                child: CircleAvatar(
                  backgroundColor: Colors.black54,
                  child: IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    tooltip: 'Band karein',
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mediaImage(Map<String, dynamic> c) {
    final cs = Theme.of(context).colorScheme;
    final url = (c['url'] ?? '') as String;
    return FutureBuilder<List<int>>(
      future: _mediaFuture(url),
      builder: (_, snap) {
        if (snap.hasError) {
          return _mediaError(
            Icons.broken_image,
            'Image load fail',
            onRetry: () => _mediaRetry(url),
          );
        }
        if (!snap.hasData) {
          return Container(
            width: 180,
            height: 120,
            color: cs.surfaceContainerHighest,
            child: Center(child: CircularProgressIndicator(color: cs.primary)),
          );
        }
        return GestureDetector(
          onTap: () => _openMediaViewer(snap.data!, false),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.memory(
              Uint8List.fromList(snap.data!),
              width: 220,
              fit: BoxFit.cover,
            ),
          ),
        );
      },
    );
  }

  Widget _mediaVideo(Map<String, dynamic> c) {
    final cs = Theme.of(context).colorScheme;
    final url = (c['url'] ?? '') as String;
    return FutureBuilder<List<int>>(
      future: _mediaFuture(url),
      builder: (_, snap) {
        if (snap.hasError) {
          return _mediaError(
            Icons.videocam_off,
            'Video load fail',
            onRetry: () => _mediaRetry(url),
          );
        }
        if (!snap.hasData) {
          return Container(
            width: 200,
            height: 120,
            color: cs.surfaceContainerHighest,
            child: Center(child: CircularProgressIndicator(color: cs.primary)),
          );
        }
        return _VideoPlayer(
          bytes: snap.data!,
          onFullscreen: () => _openMediaViewer(snap.data!, true),
        );
      },
    );
  }

  // voice bubble — waveform (event se, na ho to flat bars), per-bubble play/pause,
  // progress waveform ke saath rang bharta hai (task 4).
  Widget _mediaAudio(Map<String, dynamic> c) {
    final cs = Theme.of(context).colorScheme;
    final url = (c['url'] ?? '') as String;
    var durMs = 0;
    final info = c['info'];
    if (info is Map && info['duration'] is num)
      durMs = (info['duration'] as num).toInt();
    final msc = c['org.matrix.msc1767.audio'];
    if (msc is Map && msc['duration'] is num)
      durMs = (msc['duration'] as num).toInt();
    final wave = (msc is Map) ? (msc['waveform']) : null;
    final bars = (wave is List)
        ? wave.map((e) => (e is num) ? e.toInt() : 20).toList()
        : List.filled(30, 40);
    final dur = Duration(milliseconds: durMs);
    final isThis = _playingUrl == url;
    final playing = isThis && _audio.playerState.playing;
    final pos = isThis ? _audioPos : Duration.zero;
    final frac = (dur.inMilliseconds > 0 && isThis)
        ? (_audioPos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    Widget waveRow = SizedBox(
      width: 118,
      height: 28,
      child: GestureDetector(
        onHorizontalDragUpdate: (d) =>
            _seekVoice(isThis, dur, d.localPosition.dx, 118),
        onTapDown: (d) => _seekVoice(isThis, dur, d.localPosition.dx, 118),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < bars.length; i++)
              Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  height: (bars[i] / 1024 * 26).clamp(3.0, 26.0),
                  decoration: BoxDecoration(
                    color: (isThis && (i / bars.length) <= frac)
                        ? cs.primary
                        : cs.primary.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: () => _playVoice(url, c),
            icon: Icon(
              playing ? Icons.pause_circle : Icons.play_circle,
              size: 32,
              color: cs.primary,
            ),
          ),
          waveRow,
          const SizedBox(width: 6),
          Text(
            _fmtDur(
              voiceDisplayDuration(
                isThis: isThis,
                position: pos,
                duration: dur,
              ),
            ),
            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  void _seekVoice(bool isThis, Duration dur, double dx, double width) {
    final target = voiceSeekMs(
      isThis: isThis,
      durationMs: dur.inMilliseconds,
      dx: dx,
      width: width,
    );
    if (target != null) _audio.seek(Duration(milliseconds: target));
  }

  String _fmtDur(Duration d) {
    final s = d.inSeconds.clamp(0, 359999);
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Widget _mediaFile(Map<String, dynamic> c) {
    final cs = Theme.of(context).colorScheme;
    final url = (c['url'] ?? '') as String;
    final name = (c['body'] ?? 'file') as String;
    return InkWell(
      onTap: () async {
        try {
          final bytes = await Api.mxDownload(s.hs, s.token, url);
          await FileSaver.instance.saveFile(
            name: name,
            bytes: Uint8List.fromList(bytes),
          );
        } catch (_) {}
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.insert_drive_file, size: 30, color: cs.primary),
            const SizedBox(width: 8),
            Text(name, style: TextStyle(fontSize: 13, color: cs.onSurface)),
          ],
        ),
      ),
    );
  }

  Future<void> _playVoice(String url, Map<String, dynamic> c) async {
    try {
      if (_playingUrl == url) {
        if (_audio.playerState.playing) {
          await _audio.pause();
        } else {
          await _audio.play();
        }
        if (mounted) setState(() {});
        return;
      }
      // doosra audio chal raha -> rok kar naya (ek waqt mein ek)
      await _audio.stop();
      var bytes = _voiceCache[url];
      if (bytes == null) {
        bytes = await Api.mxDownload(s.hs, s.token, url);
        if (!mounted) return;
        // LRU-style cap: cache unbounded na ho (memory leak fix).
        if (_voiceCache.length >= 12) {
          _voiceCache.remove(_voiceCache.keys.first);
        }
        _voiceCache[url] = bytes;
      }
      final ext = _voiceExt(c);
      if (_playbackTempPath != null)
        await deleteFileQuietly(_playbackTempPath!);
      final f = File(
        '${await _tempDir()}/voice_${DateTime.now().millisecondsSinceEpoch}.$ext',
      );
      await f.writeAsBytes(bytes);
      if (!mounted) {
        await deleteFileQuietly(f.path);
        return;
      }
      _playbackTempPath = f.path;
      setState(() {
        _playingUrl = url;
        _audioPos = Duration.zero;
        _audioDur = Duration.zero;
      });
      await _audio.setFilePath(f.path);
      if (!mounted) return;
      final d = _audio.duration;
      if (d != null) setState(() => _audioDur = d);
      await _audio.play();
      if (mounted) setState(() {});
    } catch (_) {
      if (!mounted) return;
      if (_playingUrl == url) setState(() => _playingUrl = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Voice play nahi ho saka — file support nahi'),
        ),
      );
    }
  }

  String _voiceExt(Map<String, dynamic> c) {
    String mt = '';
    final info = c['info'];
    if (info is Map && info['mimetype'] is String)
      mt = (info['mimetype'] as String).toLowerCase();
    if (mt.contains('ogg')) return 'ogg';
    if (mt.contains('opus')) return 'opus';
    if (mt.contains('mp3') || mt.contains('mpeg')) return 'mp3';
    if (mt.contains('wav')) return 'wav';
    if (mt.contains('mp4') || mt.contains('m4a')) return 'm4a';
    return 'm4a';
  }

  // ---------- ui ----------
  void _scrollToBottom({bool markInitial = false}) {
    // jumpTo (instant) — "little scroll" animation nahi; aakhri message par seedha.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _msgNotifier.value.isEmpty) return;
      // reverse list: index 0 neeche = latest. minScrollExtent (0) par jump = latest.
      _scroll.jumpTo(_scroll.position.minScrollExtent);
      if (markInitial) _didInitialJump = true;
      if (_newMsgCount != 0) setState(() => _newMsgCount = 0);
    });
  }

  void _preserveScrollAnchor() {
    final beforePixels = _lastScrollPixels;
    final beforeMax = _lastMaxExtent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final pos = _scroll.position;
      final delta = pos.maxScrollExtent - beforeMax;
      if (delta.abs() < 0.5) return;
      final target = (beforePixels + delta).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      _scroll.jumpTo(target);
    });
  }

  void _onScroll() {
    if (!mounted) return;
    final pos = _scroll.position;
    _lastScrollPixels = pos.pixels;
    _lastMaxExtent = pos.maxScrollExtent;
    final nearBottom = pos.pixels <= 120;
    _userNearBottom = nearBottom;
    if (nearBottom && _newMsgCount != 0) setState(() => _newMsgCount = 0);
    // upar scroll -> purani history (task 0: pagination service se)
    if (_hasMore && nearBottom == false) {
      // reverse list: upar (purani history) jaana = maxScrollExtent ki taraf.
      if (pos.pixels > pos.maxScrollExtent - 160) {
        if (_friendMode) {
          svc.loadOlderFriend(widget.friendRoomId!);
        } else {
          svc.loadOlder();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      body: SafeArea(
        child: Column(
          children: [
            _headerBar(),
            if (_consecFail >= 2) _connBanner(),
            Expanded(
              child: ChatWallpaper(
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    _msgList(),
                    // Ported scroll-to-bottom (useScrollToBottom + badge).
                    Positioned.fill(
                      child: ChatScrollToBottom(
                        visible: !_userNearBottom || _newMsgCount > 0,
                        unread: _newMsgCount,
                        onTap: _scrollToBottom,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _chips(),
            _typingLabel(),
            // Selection mode mein composer ki jagah ported selection bar.
            if (_selecting)
              ChatSelectionBar(
                count: _selected.length,
                onClose: _exitSelect,
                actions: [
                  ChatSelectionAction(
                    icon: Icons.reply_rounded,
                    onPress: () {
                      final list = _msgNotifier.value;
                      final first = _selected.isEmpty || list.isEmpty
                          ? null
                          : list.firstWhere(
                              (m) => m.id == _selected.first,
                              orElse: () => list.last,
                            );
                      _exitSelect();
                      if (first != null) _startReply(first);
                    },
                  ),
                  ChatSelectionAction(
                    icon: Icons.delete_outline_rounded,
                    destructive: true,
                    onPress: _confirmDelete,
                  ),
                ],
              )
            else
              _inputBar(),
          ],
        ),
      ),
    );
  }

  Widget _connBanner() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      color: cs.errorContainer,
      child: Row(
        children: [
          Icon(Icons.wifi_off, size: 13, color: cs.onErrorContainer),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Rabta nahi, dobara koshish ho rahi hai',
              style: TextStyle(fontSize: 10.5, color: cs.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- typing ----------
  /// Input badla → nextTypingAction() poochho → usi mutabiq ephemeral bhejo.
  void _onInputChange() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final idle = now - _lastKeystrokeMs;
    _lastKeystrokeMs = now;
    final a = nextTypingAction(
      text: _input.text,
      nowMs: now,
      lastSentMs: _lastTypingSentMs,
      active: _typingActive,
      idleMs: idle,
    );
    switch (a) {
      case TypingAction.start:
      case TypingAction.keepAlive:
        _typingActive = true;
        _lastTypingSentMs = now;
        svc.setTyping(true, roomId: widget.friendRoomId);
        _resetTypingStop();
      case TypingAction.stop:
        _typingActive = false;
        svc.setTyping(false, roomId: widget.friendRoomId);
      case TypingAction.none:
        break;
    }
  }

  /// 3s khamoshi par typing OFF (timeout 10s hai, isse pehle rok dete hain).
  void _resetTypingStop() {
    _typingStopT?.cancel();
    _typingStopT = Timer(const Duration(seconds: 3), () {
      if (!_typingActive) return;
      _typingActive = false;
      svc.setTyping(false, roomId: widget.friendRoomId);
    });
  }

  Widget _typingLabel() {
    final roomId = _friendMode ? widget.friendRoomId! : s.roomId;
    return ValueListenableBuilder<int>(
      valueListenable: svc.typingRev,
      builder: (ctx, _, __) {
        final users = svc.typingUsers(roomId);
        if (users.isEmpty) return const SizedBox.shrink();
        final c = chatColorsOf(ctx);
        final who = users.length == 1 ? _peerName : '${users.length} log';
        // Ported bubble (src/TypingIndicator): 45x35, 8px dots.
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
          child: Row(
            children: [
              ChatTypingIndicator(
                bubble: c.incomingBubble,
                dot: c.incomingMeta,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '$who likh raha hai…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ---------- reply / message actions ----------
  /// Long press par menu. Pehle seedha multi-select shuru hota tha — reply ke
  /// liye pehle action chunna zaroori hai.
  Future<void> _showMsgActions(ChatMsg m) async {
    if (_selecting) return;
    final cs = Theme.of(context).colorScheme;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: cs.surfaceContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(Icons.add_reaction_outlined, color: cs.primary),
              title: const Text('React'),
              onTap: () => Navigator.pop(ctx, 'react'),
            ),
            ListTile(
              leading: Icon(Icons.reply, color: cs.primary),
              title: const Text('Reply'),
              onTap: () => Navigator.pop(ctx, 'reply'),
            ),
            ListTile(
              leading: Icon(Icons.copy, color: cs.primary),
              title: const Text('Copy'),
              onTap: () => Navigator.pop(ctx, 'copy'),
            ),
            if (m.mine)
              ListTile(
                leading: Icon(Icons.delete_outline, color: cs.error),
                title: const Text('Delete'),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
            ListTile(
              leading: Icon(Icons.checklist, color: cs.primary),
              title: const Text('Select'),
              onTap: () => Navigator.pop(ctx, 'select'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'react':
        final picked = await showChatReactionPicker(context, mine: m.mine);
        if (picked != null && mounted) {
          await svc.toggleReaction(
            m.id,
            picked,
            roomId: widget.friendRoomId,
          );
        }
      case 'reply':
        _startReply(m);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: _plainBody(m)));
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Copy ho gaya')));
        }
      case 'delete':
        if (m.id.startsWith('_local_')) {
          await svc.deleteMessages({m.id}, roomId: widget.friendRoomId);
        } else {
          setState(() {
            _selecting = true;
            _selected.add(m.id);
          });
          await _confirmDelete();
        }
      case 'select':
        _startSelect(m);
    }
  }

  void _startReply(ChatMsg m) {
    final sender = m.mine ? 'You' : _peerName;
    setState(
      () => _replyTo = ReplyRef(
        eventId: m.id,
        sender: sender,
        body: _plainBody(m),
      ),
    );
    _focus.requestFocus();
  }

  /// Reply preview ke liye saaf text — quote prefix aur media labels.
  String _plainBody(ChatMsg m) {
    final c = m.c;
    var b = (c['body'] ?? '').toString();
    if (b.startsWith('> <')) {
      final i = b.indexOf('\n\n');
      if (i > 0) b = b.substring(i + 2);
    }
    if (b.trim().isNotEmpty) return b.trim();
    switch (c['msgtype']) {
      case 'm.image':
        return 'Photo';
      case 'm.video':
        return 'Video';
      case 'm.audio':
        return 'Voice message';
      default:
        return 'File';
    }
  }

  /// Bubble ke andar quoted original message. Server event se `m.relates_to`
  /// padhta hai; original list mein na mile to body ke `> <...>` prefix se.
  Widget? _quoteBox(Map<String, dynamic> c, ColorScheme cs) {
    final rel = c['m.relates_to'];
    if (rel is! Map || rel['rel_type'] != 'm.in_reply_to') return null;
    final eid = (rel['event_id'] ?? '').toString();

    String sender = '';
    String body = '';
    for (final m in _msgNotifier.value) {
      if (m.id == eid) {
        sender = m.mine ? 'You' : _peerName;
        body = _plainBody(m);
        break;
      }
    }
    if (body.isEmpty) {
      final raw = (c['body'] ?? '').toString();
      if (raw.startsWith('> <')) {
        final end = raw.indexOf('\n');
        final head = end > 0 ? raw.substring(0, end) : raw;
        sender = head.replaceFirst('> <', '').split('>').first.trim();
        body = (end > 0 ? raw.substring(end + 1) : '').trim();
      }
    }
    if (body.isEmpty && sender.isEmpty) return null;

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: cs.primary, width: 2.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            sender.isEmpty ? 'Reply' : sender,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: cs.primary,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            body,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// Input bar ke upar "kis ka reply" preview (cancel ke saath).
  Widget _replyPreview() {
    final r = _replyTo;
    if (r == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: cs.primary, width: 3)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  r.sender,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: cs.primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  r.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, size: 18, color: cs.onSurfaceVariant),
            onPressed: () => setState(() => _replyTo = null),
          ),
        ],
      ),
    );
  }

  void _startSelect(ChatMsg m) {
    if (m.id.isEmpty || m.id.startsWith('_local_')) return;
    setState(() {
      _selecting = true;
      _selected.add(m.id);
    });
  }

  void _toggleSelect(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
      if (_selected.isEmpty) _selecting = false;
    });
  }

  void _exitSelect() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  Future<void> _confirmDelete() async {
    final ids = Set<String>.from(_selected);
    if (ids.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${ids.length} message delete karein?'),
        content: const Text(
          'Messages aur unke media Matrix server se bhi hat jayenge. Ye wapas nahi a sakte.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final roomId = _friendMode ? widget.friendRoomId! : s.roomId;
    var done = 0;
    for (final id in ids) {
      if (await Api.mxRedact(s.hs, s.token, roomId, id)) done++;
    }
    await svc.deleteMessages(
      ids,
      roomId: _friendMode ? widget.friendRoomId : null,
    );
    if (!mounted) return;
    _exitSelect();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          done == ids.length
              ? '${ids.length} messages delete ho gaye'
              : '$done / ${ids.length} server se delete ho gaye',
        ),
      ),
    );
  }

  Widget _headerBar() {
    final cs = Theme.of(context).colorScheme;
    if (_selecting) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        color: cs.surfaceContainer,
        child: Row(
          children: [
            IconButton(
              icon: Icon(Icons.close, color: cs.onSurface),
              tooltip: 'Cancel',
              onPressed: _exitSelect,
            ),
            Text(
              '${_selected.length} selected',
              style: TextStyle(
                color: cs.onSurface,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }
    final last = _adminLastAgo;
    final fr = _friendRoom;
    final displayName =
        fr?.displayName ?? shortIdFromUserId(widget.friendRoomId ?? '');
    final title = _friendMode ? displayName : 'Admin se chat';
    final online = _adminOnline;
    final subtitle = online
        ? 'online'
        : (last > 0
              ? 'last seen ${agoLabel(last)} ago'
              : (_friendMode ? displayName : 'last seen'));
    final imageUrl = _friendMode ? null : 'assets/admin_avatar.png';
    return ChatHeader(
      title: title,
      onBack: () => Navigator.of(context).pop(),
      subtitle: subtitle,
      subtitleActive: online,
      imageUrl: imageUrl,
      assetUrl: _friendMode ? null : 'assets/admin_avatar.png',
      actions: [
        if (_friendMode)
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'User ID',
            onPressed: _showFriendInfo,
          ),
        const ThemeButton(),
      ],
    );
  }

  // ---------- Friend chat: sirf User ID (admin chat mein i nahi) ----------
  void _showFriendInfo() {
    final fr = _friendRoom;
    if (fr == null) return;
    final sid = fr.shortId;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('User ID'),
        content: SelectableText(
          sid,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: sid));
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Copy ID'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              showRenameFriendDialog(context: context, room: fr, sync: svc);
            },
            child: const Text('Rename'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Band'),
          ),
        ],
      ),
    );
  }

  Widget _msgList() {
    final cs = Theme.of(context).colorScheme;
    final msgs = _msgNotifier.value;
    if (msgs.isEmpty) {
      if (_histFailed) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off, size: 42, color: cs.onSurfaceVariant),
              const SizedBox(height: 10),
              Text(
                'Messages load nahi hue',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                // Friend chat mein admin room ka history reload karne se kuch
                // nahi hota tha — isliye branch.
                onPressed: () => _friendMode
                    ? svc.loadFriendHistory(widget.friendRoomId!)
                    : svc.reloadHistory(),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: cs.primary),
                  foregroundColor: cs.primary,
                ),
                child: const Text('Dobara koshish'),
              ),
            ],
          ),
        );
      }
      return _syncing
          ? Center(child: CircularProgressIndicator(color: cs.primary))
          : ChatEmpty(
              greeting: '👋',
              onPressGreeting: (g) => _sendText(g),
            );
    }
    // Ported list (src/ChatList + src/Bubble): grouping, din pill, swipe-reply.
    return ChatMessageList(
      msgs: msgs,
      controller: _scroll,
      reverse: true,
      timeOf: (m) => hm(DateTime.fromMillisecondsSinceEpoch(m.ts)),
      textOf: _bubbleText,
      childOf: (_, m) => _mediaChild(m),
      replyNameOf: (m) => _replyParts(m)?.name,
      replyTextOf: (m) => _replyParts(m)?.text,
      statusOf: (m) {
        if (m.fail) return 'fail';
        if (!m.mine) return '';
        if (m.pending) return 'pending';
        final seen = svc.isSeen(
          m,
          roomId: _friendMode ? widget.friendRoomId : null,
        );
        return seen ? 'read' : 'sent';
      },
      onReply: _startReply,
      onLongPress: _showMsgActions,
      reactionsOf: (m) => svc
          .reactionsOf(m.id)
          .map(
            (r) => ChatReaction(
              r['emoji'] as String,
              r['count'] as int,
              chosen: r['mine'] as bool,
            ),
          )
          .toList(),
      onReaction: (m, emoji) =>
          svc.toggleReaction(m.id, emoji, roomId: widget.friendRoomId),
      unreadFromTs: _unreadFrom > 0 ? _unreadFrom : null,
      linkPreview: true,
    );
  }

  /// Bubble ka text — media messages ka body nahi (wo child mein dikhta hai).
  String _bubbleText(ChatMsg m) {
    final mt = m.c['msgtype'] ?? 'm.text';
    if (mt == 'm.image' ||
        mt == 'm.video' ||
        mt == 'm.audio' ||
        mt == 'm.file') {
      return '';
    }
    return (m.c['body'] ?? '').toString();
  }

  /// Media/voice/file ka widget (bubble ke andar), warna null.
  Widget? _mediaChild(ChatMsg m) {
    final c = m.c;
    switch (c['msgtype'] ?? 'm.text') {
      case 'm.image':
        return _mediaImage(c);
      case 'm.video':
        return _mediaVideo(c);
      case 'm.audio':
        return _mediaAudio(c);
      case 'm.file':
        return _mediaFile(c);
    }
    return null;
  }

  /// Reply quote ke parts (naam + text) — `_quoteBox` wali hi logic.
  ({String name, String text})? _replyParts(ChatMsg m) {
    final c = m.c;
    final rel = c['m.relates_to'];
    if (rel is! Map || rel['rel_type'] != 'm.in_reply_to') return null;
    final eid = (rel['event_id'] ?? '').toString();

    String sender = '';
    String body = '';
    for (final x in _msgNotifier.value) {
      if (x.id == eid) {
        sender = x.mine ? 'You' : _peerName;
        body = _plainBody(x);
        break;
      }
    }
    if (body.isEmpty) {
      final raw = (c['body'] ?? '').toString();
      if (raw.startsWith('> <')) {
        final end = raw.indexOf('\n');
        final head = end > 0 ? raw.substring(0, end) : raw;
        sender = head.replaceFirst('> <', '').split('>').first.trim();
        body = (end > 0 ? raw.substring(end + 1) : '').trim();
      }
    }
    if (body.isEmpty && sender.isEmpty) return null;
    return (name: sender.isEmpty ? 'Reply' : sender, text: body);
  }

  Widget _chips() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final c in _quickChips)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: GestureDetector(
                  onTap: () => _sendText(c),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHigh,
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.5),
                      ),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      c,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // Input bar — structure HAMESHA ek jaisa: [leading] [middle] [mic].
  // Mic button key 'mic' ke saath last-child hamesha yahin rehta hai, kabhi
  // unmount nahi hota — isliye long-press gesture recording shuru hone par bhi
  // zinda rehta hai (pehle _normalBar->_recordBar switch mic ko unmount kar deta
  // tha -> onLongPressEnd kabhi fire nahi hota -> recording "stuck" ho jati thi).
  Widget _inputBar() {
    // Ported composer (src/InputToolbar): island + record mode. Recording ke
    // dauraan sirf _recRev tick karta hai — isi se composer rebuild hota hai
    // (poori screen nahi), isliye amplitude/timer wahan fresh milti hai.
    return ValueListenableBuilder<int>(
      valueListenable: _recRev,
      builder: (_, __, ___) => ChatComposer(
        controller: _input,
        focusNode: _focus,
        recording: _recording,
        locked: _recordLocked,
        cancel: _recordCancel,
        recordSeconds:
            (_voiceElapsed?.elapsedMs(DateTime.now().millisecondsSinceEpoch) ??
                0) ~/
            1000,
        amplitude: _recWave.isEmpty
            ? 0
            : (_recWave.last.clamp(20, 1024) / 1024),
        replyName: _replyTo?.sender,
        replyText: _replyTo?.body,
        onCancelReply: () => setState(() => _replyTo = null),
        onSend: _sendText,
        onRecordStart: () => _recordStart(),
        onRecordStop: () => _recordStop(send: true),
        onRecordCancel: () => _recordStop(send: false),
        onRecordMove: _micLongPressMove,
        onRecordEnd: _micLongPressEnd,
        onEmoji: _emojiSheet,
        onAttach: () => _attach(),
      ),
    );
  }

  /// Emoji keyboard (port: src/emoji/*) — 8 tabs, search, recents, backspace.
  Future<void> _emojiSheet() async {
    final picked = await showChatEmojiKeyboard(context);
    if (picked == null) return;
    final t = _input.text;
    final sel = _input.selection;
    final s = sel.isValid ? sel.start : t.length;
    final e2 = sel.isValid ? sel.end : t.length;
    final nt = t.substring(0, s) + picked + t.substring(e2);
    _input.value = _input.value.copyWith(
      text: nt,
      selection: TextSelection.collapsed(offset: s + picked.length),
      composing: TextRange.empty,
    );
    _focus.requestFocus();
  }

  Widget _inputLeading() {
    final cs = Theme.of(context).colorScheme;
    // Recording ke dauraan (locked ho ya na ho) left mein trash — WhatsApp jaisa.
    if (_recording) {
      return IconButton(
        onPressed: () => _recordStop(send: false),
        icon: Icon(Icons.delete, color: cs.error),
        tooltip: 'Discard',
      );
    }
    return IconButton(
      onPressed: _attach,
      icon: Icon(Icons.attach_file, color: cs.onSurfaceVariant),
    );
  }

  Widget _inputMiddle() {
    if (_recording) return _recordingMiddle();
    return _textField();
  }

  Widget _textField() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(maxHeight: 96),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(28),
      ),
      child: TextField(
        controller: _input,
        focusNode: _focus,
        maxLines: null,
        minLines: 1,
        style: TextStyle(fontSize: 14, color: cs.onSurface),
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          hintText: 'Message...',
          hintStyle: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
        ),
        onSubmitted: _sendText,
        onChanged: (_) => _onInputChange(),
      ),
    );
  }

  // Mic/send — Element/WhatsApp style slide-to-lock.
  // Button GestureDetector key 'mic' ke saath stable hai: text ho to tap=send,
  // warna long-press=record (upar slide=lock, left slide=cancel, release=send).
  // Recording "stuck" ho (gesture khoyi ho) to tap se bhi send/stop ho jata hai.
  Widget _micButton() {
    final hasText = _input.text.trim().isNotEmpty;
    if (hasText && !_recording) {
      return GestureDetector(
        key: const ValueKey('mic'),
        onTap: () => _sendText(_input.text),
        child: _micCircle(icon: Icons.send),
      );
    }
    return GestureDetector(
      key: const ValueKey('mic'),
      onTap: () {
        if (_recording) _recordStop(send: true); // stuck recovery / locked tap
      },
      onLongPressStart: (_) => _micLongPressStart(),
      onLongPressMoveUpdate: (d) => _micLongPressMove(d.offsetFromOrigin),
      onLongPressEnd: (_) => _micLongPressEnd(),
      // Locked mode: upar lift-drag karke bhi send (tap ke alawa).
      onVerticalDragUpdate: (d) {
        if (!_recording || !_recordLocked) return;
        final dy = d.primaryDelta ?? 0;
        _dragRev.value = Offset(0, (_dragRev.value.dy + dy).clamp(-80.0, 0.0));
      },
      onVerticalDragEnd: (_) {
        if (!_recording || !_recordLocked) return;
        final lift = _dragRev.value.dy;
        _dragRev.value = Offset.zero;
        if (lift < -40) _recordStop(send: true);
      },
      child: _micVisual(),
    );
  }

  Widget _micVisual() {
    // Drag ke liye alag listen — mic akela repaint hota hai, chat list nahi.
    return ValueListenableBuilder<Offset>(
      valueListenable: _dragRev,
      builder: (ctx, drag, _) => _micVisualFor(drag),
    );
  }

  Widget _micVisualFor(Offset drag) {
    final cs = Theme.of(context).colorScheme;
    final lift = drag.dy < 0 ? drag.dy.clamp(-60.0, 0.0) : 0.0;
    final shift = drag.dx < 0 ? drag.dx.clamp(-60.0, 0.0) : 0.0;
    // Hints aur bubble-growth sirf hold ke dauraan — locked mode me normal UI.
    final holding = _recording && !_recordLocked;
    final showLock = holding && drag.dy < kLockHintThresholdDy;
    final showCancel = holding && !showLock && drag.dx < kCancelHintThresholdDx;
    final hintText = voiceHintText(lock: showLock, cancel: showCancel);
    final scale = voiceMicScale(recording: _recording, locked: _recordLocked);
    return Transform.translate(
      offset: Offset(shift, lift * 0.4),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (_recordCancel && holding)
            Positioned(
              right: -34,
              child: Icon(Icons.delete, size: 22, color: cs.error),
            ),
          AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: kVoiceBubbleAnimMs),
            curve: Curves.easeOut,
            child: _micCircle(
              icon: _recordLocked
                  ? Icons.send
                  : (_recordCancel ? Icons.close : Icons.mic),
              color: _recordLocked
                  ? context.appColors.success
                  : (_recordCancel ? cs.error : cs.primary),
              halo: holding,
            ),
          ),
          if (hintText.isNotEmpty)
            Positioned(
              top: -28,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: kVoiceBubbleAnimMs),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, anim) =>
                    FadeTransition(opacity: anim, child: child),
                child: _hintChip(
                  hintText,
                  showLock ? context.appColors.success : cs.error,
                  key: ValueKey(hintText),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _micCircle({required IconData icon, Color? color, bool halo = false}) {
    final cs = Theme.of(context).colorScheme;
    final c = color ?? cs.primary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: kVoiceBubbleAnimMs),
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        boxShadow: halo
            ? [
                BoxShadow(
                  color: c.withValues(alpha: 0.45),
                  blurRadius: 16,
                  spreadRadius: 4,
                ),
                BoxShadow(color: c.withValues(alpha: 0.30), blurRadius: 8),
              ]
            : [BoxShadow(color: c.withValues(alpha: 0.4), blurRadius: 6)],
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 20, color: cs.onPrimary),
    );
  }

  Widget _hintChip(String text, Color color, {Key? key}) {
    return Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color, width: 1),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  // Recording middle (WhatsApp jaisa pill): [dot] [timer] [live waveform] (+pause).
  // Sirf yeh bar repaint hota hai — poori chat screen nahi (ValueNotifier).
  Widget _recordingMiddle() {
    return ValueListenableBuilder<int>(
      valueListenable: _recRev,
      builder: (ctx, _, __) => _recordingMiddleBar(),
    );
  }

  Widget _recordingMiddleBar() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _blinkDot(),
          const SizedBox(width: 8),
          Text(
            _recTimeText(),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: _recWaveBars()),
          if (_recordLocked)
            GestureDetector(
              onTap: _recordTogglePause,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Icon(
                  _recordPaused ? Icons.play_arrow : Icons.pause,
                  size: 22,
                  color: cs.primary,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                _recordCancel ? 'Cancel' : 'Lock',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: _recordCancel ? cs.error : cs.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _blinkDot() {
    final cs = Theme.of(context).colorScheme;
    final on = (DateTime.now().millisecondsSinceEpoch ~/ 500) % 2 == 0;
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: cs.error.withValues(alpha: on ? 1.0 : 0.3),
        shape: BoxShape.circle,
        boxShadow: on
            ? [BoxShadow(color: cs.error.withValues(alpha: 0.7), blurRadius: 7)]
            : null,
      ),
    );
  }

  // Live waveform — fixed 36 slots (naye bars right se aate hain, row jump nahi
  // karta). WhatsApp jaisa: patli bars, brand colour.
  Widget _recWaveBars() {
    final cs = Theme.of(context).colorScheme;
    const slots = 36;
    final w = _recWave;
    final bars = List<int>.filled(slots, 0);
    final n = w.length;
    for (var i = 0; i < n && i < slots; i++) {
      bars[slots - 1 - i] = w[n - 1 - i]; // newest = rightmost
    }
    return SizedBox(
      height: 26,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (final b in bars)
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 1.2),
                height: (b / 1024 * 22).clamp(3.0, 22.0),
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: b == 0 ? 0.25 : 0.85),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------- video player ----------
/// Chat ka video player — play/pause + seek + time + mute + fullscreen.
/// Controls 3s baad khud chhup jate hain (video chalne par).
class _VideoPlayer extends StatefulWidget {
  final List<int> bytes;

  /// Diya ho to controls mein fullscreen button (inline bubble).
  final VoidCallback? onFullscreen;

  /// Inline bubble mein 220, fullscreen viewer mein bara.
  final double width;
  const _VideoPlayer({
    required this.bytes,
    this.onFullscreen,
    this.width = 220,
  });

  @override
  State<_VideoPlayer> createState() => _VideoPlayerState();
}

class _VideoPlayerState extends State<_VideoPlayer> {
  VideoPlayerController? _c;
  Future<void>? _init;
  Timer? _hideT;
  Timer? _ticker;
  String? _tmpPath;
  bool _controls = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _init = _start();
  }

  Future<void> _start() async {
    try {
      final d = await getTemporaryDirectory();
      final f = File(
        '${d.path}/vid_${DateTime.now().microsecondsSinceEpoch}.mp4',
      );
      await f.writeAsBytes(widget.bytes);
      _tmpPath = f.path;
      final c = VideoPlayerController.file(f);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        await deleteFileQuietly(f.path);
        return;
      }
      setState(() => _c = c);
      _syncTicker();
      _scheduleHide();
    } catch (_) {
      if (mounted) setState(() => _error = true);
    }
  }

  /// 500ms ticker sirf chalte waqt — position/time update ke liye.
  void _syncTicker() {
    if (_c?.value.isPlaying ?? false) {
      _ticker ??= Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (!mounted) return;
        // Video khatam/stop ho gaya to ticker band (warna bekaar rebuild).
        if (!(_c?.value.isPlaying ?? false)) {
          _ticker?.cancel();
          _ticker = null;
        }
        setState(() {});
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  void _scheduleHide() {
    _hideT?.cancel();
    _hideT = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      if (_c?.value.isPlaying ?? false) setState(() => _controls = false);
    });
  }

  void _toggle() {
    final c = _c;
    if (c == null) return;
    if (c.value.isPlaying) {
      c.pause();
    } else {
      c.play();
    }
    _syncTicker();
    setState(() => _controls = true);
    _scheduleHide();
  }

  void _seekTo(double frac) {
    final c = _c;
    if (c == null) return;
    final ms = (c.value.duration.inMilliseconds * frac).round();
    c.seekTo(Duration(milliseconds: ms));
    setState(() => _controls = true);
    _scheduleHide();
  }

  String _fmt(Duration d) {
    final s = d.inSeconds < 0 ? 0 : d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _hideT?.cancel();
    _ticker?.cancel();
    final c = _c;
    _c = null;
    c?.dispose();
    final p = _tmpPath;
    _tmpPath = null;
    if (p != null) deleteFileQuietly(p);
    super.dispose();
  }

  Widget _placeholder(ColorScheme cs, String label) => Container(
    width: 200,
    height: 120,
    decoration: BoxDecoration(
      color: cs.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    ),
  );

  Widget _icon(IconData i, VoidCallback onTap) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Icon(i, size: 19, color: Colors.white),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return FutureBuilder<void>(
      future: _init,
      builder: (ctx, snap) {
        if (_error) {
          return Container(
            width: 200,
            height: 120,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.videocam_off, size: 26, color: cs.error),
                const SizedBox(height: 4),
                Text(
                  'Video load fail',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          );
        }
        final c = _c;
        if (c == null || !c.value.isInitialized) {
          return _placeholder(cs, 'Loading…');
        }

        final v = c.value;
        final dur = v.duration;
        final pos = v.position;
        final frac = dur.inMilliseconds > 0
            ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
            : 0.0;
        final playing = v.isPlaying;

        return ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: GestureDetector(
            onTap: _toggle,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: widget.width,
                  child: AspectRatio(
                    aspectRatio: v.aspectRatio,
                    child: VideoPlayer(c),
                  ),
                ),
                // controls chhupe hon to beech mein bada play button
                if (!playing && !_controls)
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.black45,
                      shape: BoxShape.circle,
                    ),
                    padding: const EdgeInsets.all(10),
                    child: const Icon(
                      Icons.play_arrow,
                      size: 34,
                      color: Colors.white,
                    ),
                  ),
                if (_controls) _bar(ctx, c, pos, dur, frac, playing),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _bar(
    BuildContext ctx,
    VideoPlayerController c,
    Duration pos,
    Duration dur,
    double frac,
    bool playing,
  ) {
    final vol = c.value.volume; // mute icon isi value se banta hai
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 20, 6, 4),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black87],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: SliderTheme.of(ctx).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
              ),
              child: Slider(value: frac, onChanged: (v) => _seekTo(v)),
            ),
            Row(
              children: [
                _icon(playing ? Icons.pause : Icons.play_arrow, _toggle),
                Text(
                  '${_fmt(pos)}  /  ${_fmt(dur)}',
                  style: const TextStyle(fontSize: 10.5, color: Colors.white),
                ),
                const Spacer(),
                _icon(vol > 0 ? Icons.volume_up : Icons.volume_off, () {
                  c.setVolume(vol > 0 ? 0 : 1);
                  setState(() {});
                }),
                if (widget.onFullscreen != null)
                  _icon(Icons.fullscreen, widget.onFullscreen!),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
