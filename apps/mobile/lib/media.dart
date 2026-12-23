part of 'main.dart';

Future<File?> pickFile(
  BuildContext context,
  String kind, {
  bool camera = false,
  bool avatar = false,
}) async {
  if (camera && (kind == 'image' || kind == 'video')) {
    return context.go<File>(StoryCameraPage(pickerKind: kind), modal: true);
  }
  return context.attempt<File?>(() async {
    if (kind == 'file') {
      final result = await FilePicker.pickFiles();
      final path = result.firstOrNull?.path;
      return path == null ? null : File(path);
    }
    const source = ImageSource.gallery;
    final picker = ImagePicker();
    final asset = kind == 'video'
        ? await picker.pickVideo(
            source: source,
            maxDuration: const Duration(minutes: 2),
          )
        : await picker.pickImage(
            source: source,
            imageQuality: avatar ? 87 : 91,
            maxWidth: avatar ? 960 : 2560,
            maxHeight: avatar ? 960 : 2560,
          );
    return asset == null ? null : File(asset.path);
  });
}

Future<void> showFile(BuildContext context, Data file) async {
  final type = file.s('kind');
  if (type == 'image') {
    await context.go(PhotoPage(asset: "media/${file.s('id')}"));
    return;
  }
  if (type == 'video') {
    await context.go(VideoPage(file));
    return;
  }
  if (!await context.confirm(
        '打开文件？',
        detail:
            "${file.s('name')}  ${fileSize(file.n('bytes'))}\n请确认文件来自可信的发送者。",
        action: '下载并打开',
      ) ||
      !context.mounted) {
    return;
  }
  final path = await context.attempt(() => context.api.download(file));
  if (path != null && context.mounted) {
    const blocked = {
      'apk',
      'bat',
      'cmd',
      'com',
      'exe',
      'msi',
      'ps1',
      'app',
      'dmg',
      'sh',
      'js',
      'vbs',
      'scr',
      'mobileconfig',
      'ipa',
      'jar',
      'lnk',
      'html',
      'htm',
      'svg',
    };
    if (blocked.contains(path.path.split('.').last.toLowerCase())) {
      context.notice('当前文件类型不支持直接打开');
      return;
    }
    final result = await context.attempt(() => OpenFilex.open(path.path));
    if (context.mounted && result != null && result.type != ResultType.done) {
      context.notice('未找到可以打开此文件的应用');
    }
  }
}

class PhotoPage extends StatelessWidget {
  const PhotoPage({super.key, required this.asset, this.list});
  final String asset;
  final List<String>? list;
  @override
  Widget build(BuildContext context) {
    final pages = list ?? [asset];
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: PageController(
              initialPage: pages.indexOf(asset).clamp(0, pages.length - 1),
            ),
            itemCount: pages.length,
            itemBuilder: (ctx, i) => GestureDetector(
              onTap: () => context.back(),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 5,
                child: SizedBox.expand(
                  child: Art(pages[i], fit: BoxFit.contain),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Tool(CI.xmark, '关闭图片', () => context.back(), color: white),
            ),
          ),
        ],
      ),
    );
  }
}

class VideoPage extends StatefulWidget {
  const VideoPage(this.file, {super.key});
  final Data file;
  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> {
  late final VideoPlayerController video;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    final a = context.api;
    video = VideoPlayerController.networkUrl(
      Uri.parse(a.fileUrl(widget.file.s('id'))),
      httpHeaders: a.headers,
    );
    load();
  }

  Future<void> load() async {
    try {
      await video.initialize();
      if (mounted) {
        setState(() {});
        await video.play();
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    video.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: Header('视频', color: Colors.black, foreground: white),
    body: SafeArea(
      child: failed
          ? const Empty('视频无法播放', icon: CI.videocam)
          : !video.value.isInitialized
          ? const Center(child: CupertinoActivityIndicator(color: white))
          : Column(
              children: [
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: video.value.aspectRatio,
                      child: VideoPlayer(video),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(15),
                  child: ValueListenableBuilder(
                    valueListenable: video,
                    builder: (_, v, _) => Row(
                      children: [
                        Tool(
                          v.isPlaying ? CI.pause_fill : CI.play_fill,
                          v.isPlaying ? '暂停' : '播放',
                          v.isPlaying ? video.pause : video.play,
                          color: white,
                        ),
                        Expanded(
                          child: VideoProgressIndicator(
                            video,
                            allowScrubbing: true,
                            colors: const VideoProgressColors(
                              playedColor: blue,
                            ),
                          ),
                        ),
                        Text(
                          '  ${durationText(v.position.inSeconds)} / ${durationText(v.duration.inSeconds)}',
                          style: const TextStyle(fontSize: 12, color: white),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    ),
  );
}

class VoiceClip extends StatefulWidget {
  const VoiceClip(this.file, {super.key, this.length = 0, this.color = blue});
  final Data file;
  final int length;
  final Color color;
  @override
  State<VoiceClip> createState() => _VoiceClipState();
}

class _VoiceClipState extends State<VoiceClip> {
  AudioPlayer? player;
  StreamSubscription<PlayerState>? subscription;
  bool loading = false, playing = false;
  Future<void> play() async {
    if (loading) return;
    if (playing) {
      await player?.stop();
      return;
    }
    setState(() => loading = true);
    try {
      final file = await context.api.download(widget.file);
      if (!mounted) return;
      player ??= AudioPlayer();
      subscription ??= player!.onPlayerStateChanged.listen((event) {
        if (mounted) setState(() => playing = event == PlayerState.playing);
      });
      await player!.play(DeviceFileSource(file.path));
    } catch (e) {
      if (mounted) context.notice('语音播放失败，请重试');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    subscription?.cancel();
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Tap(
    label: playing ? '停止播放' : '播放语音',
    onTap: play,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (loading)
          CupertinoActivityIndicator(color: widget.color)
        else
          Icon(
            playing ? CI.stop_fill : CI.speaker_2_fill,
            color: widget.color,
            size: 20,
          ),
        const SizedBox(width: 8),
        for (final h in [
          7,
          11,
          15,
          12,
          8,
          17,
          14,
          9,
          13,
          6,
          ...List.filled((widget.length ~/ 3).clamp(0, 8), 10),
        ])
          Container(
            width: 2,
            height: h.toDouble(),
            margin: const EdgeInsets.only(right: 2),
            decoration: BoxDecoration(
              color: widget.color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        const SizedBox(width: 6),
        Text(
          widget.length > 0 ? '${widget.length}″' : '语音',
          style: TextStyle(fontSize: 14, color: widget.color),
        ),
      ],
    ),
  );
}

class RecordPad extends StatefulWidget {
  const RecordPad(this.onResult, {super.key});
  final Future<void> Function(File, int) onResult;
  @override
  State<RecordPad> createState() => _RecordPadState();
}

class _RecordPadState extends State<RecordPad> with WidgetsBindingObserver {
  AudioRecorder? recorder;
  Timer? tick;
  bool starting = false, recording = false, down = false, cancelled = false;
  int seconds = 0;
  double startY = 0;
  final timer = Stopwatch();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      cancelled = true;
      finish();
    }
  }

  Future<void> start(double y) async {
    if (recording || starting) return;
    starting = true;
    down = true;
    cancelled = false;
    startY = y;
    try {
      final rec = recorder ??= AudioRecorder();
      if (!await rec.hasPermission()) {
        if (mounted) context.notice('需要麦克风权限才能录音');
        return;
      }
      if (!mounted || !down) return;
      final dir = await getTemporaryDirectory();
      if (!mounted || !down) return;
      await rec.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: '${dir.path}/voice-${requestId()}.m4a',
      );
      if (!mounted || !down) {
        await rec.cancel();
        return;
      }
      timer
        ..reset()
        ..start();
      setState(() {
        recording = true;
        seconds = 0;
      });
      tick = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!mounted) return;
        setState(() => seconds = timer.elapsed.inSeconds);
        if (seconds >= 60) finish();
      });
    } catch (e) {
      if (mounted) context.notice('录音失败，请检查麦克风权限');
    } finally {
      starting = false;
    }
  }

  Future<void> finish() async {
    down = false;
    if (!recording) return;
    final discard = cancelled;
    tick?.cancel();
    timer.stop();
    final elapsed = timer.elapsedMilliseconds;
    setState(() => recording = false);
    try {
      if (discard || elapsed < 600) {
        await recorder?.cancel();
        if (mounted && !discard) context.notice('说话时间太短');
        return;
      }
      final path = await recorder?.stop();
      if (mounted && path != null) {
        await widget.onResult(File(path), (elapsed / 1000).ceil().clamp(1, 60));
      }
    } catch (e) {
      if (mounted) context.notice('无法保存语音，请重试');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    tick?.cancel();
    down = false;
    final r = recorder;
    if (r != null) unawaited(release(r));
    super.dispose();
  }

  Future<void> release(AudioRecorder r) async {
    try {
      if (await r.isRecording()) await r.cancel();
    } finally {
      await r.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Text(
        recording
            ? cancelled
                  ? '松开取消'
                  : durationText(seconds)
            : '按住说话',
        style: TextStyle(
          color: cancelled && recording ? red : context.ink,
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
      ),
      const SizedBox(height: 14),
      Semantics(
        label: '按住录制语音，松开发送，上滑取消',
        button: true,
        child: Listener(
          onPointerDown: (e) => start(e.position.dy),
          onPointerMove: (e) {
            if (recording) {
              setState(() => cancelled = startY - e.position.dy > 48);
            }
          },
          onPointerUp: (_) => finish(),
          onPointerCancel: (_) {
            cancelled = true;
            finish();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: recording && cancelled ? red : blue,
              boxShadow: [
                if (recording)
                  BoxShadow(color: blue.withValues(alpha: .2), spreadRadius: 9),
              ],
            ),
            child: const Icon(CI.mic_fill, color: white, size: 40),
          ),
        ),
      ),
      const SizedBox(height: 16),
      Text(
        recording ? '松开发送，上滑取消' : '最长 60 秒',
        style: TextStyle(color: context.sub, fontSize: 13),
      ),
    ],
  );
}

class HistoryRow extends StatelessWidget {
  const HistoryRow(this.msg, {super.key, this.onSelect, this.remove});
  final Data msg;
  final VoidCallback? onSelect, remove;
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final t = api.thread(msg.s('chat'));
    final file = msg.item('media');
    final hasFile = file.isNotEmpty;
    final person = msg.item('sender');
    return Cell(
      hasFile ? file.s('name') : nameOf(t),
      subtitle: hasFile
          ? '${fileSize(file.n('bytes'))}  ·  ${nameOf(person)}'
          : '${nameOf(person)}：${msg.s('body')}',
      leading: hasFile
          ? (file.s('kind') == 'image'
                ? Art('media/${file.s('id')}', size: 42, radius: 8)
                : IconTile(
                    switch (file.s('kind')) {
                      'video' => CI.play_rectangle_fill,
                      'audio' => CI.mic_fill,
                      _ => CI.doc_fill,
                    },
                    blue,
                    size: 42,
                  ))
          : Face(t, size: 43),
      arrow: false,
      tail: Text(
        shortTime(msg.s('createdAt')),
        style: TextStyle(color: context.sub, fontSize: 12),
      ),
      onTap: () async {
        onSelect?.call();
        if (hasFile && file.s('kind') != 'audio') {
          await showFile(context, file);
        } else if (file.s('kind') == 'audio') {
          await context.sheet(
            Padding(
              padding: const EdgeInsets.all(27),
              child: VoiceClip(file, length: msg.item('extra').n('duration')),
            ),
          );
        } else {
          await openChat(context, t, jump: msg.n('seq'));
        }
      },
      onLongPress: () async {
        final choice = await context.choose(
          ['查看原消息', '转发', if (remove != null) '取消收藏'],
          destructive: {'取消收藏'},
        );
        if (!context.mounted) return;
        if (choice == '查看原消息') await openChat(context, t, jump: msg.n('seq'));
        if (choice == '转发' && context.mounted) {
          await shareTo(context, {'forward': msg.s('id')});
        }
        if (choice == '取消收藏') remove?.call();
      },
    );
  }
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({
    super.key,
    this.thread,
    this.kind = '',
    this.saved = false,
  });
  final Data? thread;
  final String kind;
  final bool saved;
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String q = '';
  late String kind = widget.saved ? 'saved' : widget.kind;
  Timer? timer;
  List<Data> list = [];
  int version = 0;
  bool more = false, busy = false;
  DateTime? date;
  Data? member;
  Future<void> chooseDay() async {
    final now = DateTime.now();
    final picked = await pickDay(
      context,
      initialDate: date ?? now,
      firstDate: DateTime(1999),
      lastDate: now,
    );
    if (picked != null && mounted) {
      date = picked;
      await load();
    }
  }

  Future<void> chooseMember() async {
    final p = await context.go<Data>(
      MembersPage(widget.thread!, pick: true, filter: true),
    );
    if (p != null && mounted) {
      member = p;
      await load();
    }
  }

  String dateFilter() {
    final day = date;
    if (day == null) return '';
    final tomorrow = DateTime(day.year, day.month, day.day + 1);
    return '&from=${day.toUtc().toIso8601String()}&until=${tomorrow.toUtc().toIso8601String()}';
  }

  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load({bool append = false}) async {
    if (append && busy) return;
    final code = ++version;
    final path = widget.thread == null
        ? 'history'
        : 'chats/${urlPart(widget.thread!.s('id'))}/messages';
    final before = append && list.isNotEmpty ? list.last.n('seq') : 0;
    setState(() {
      busy = true;
      error = null;
      if (!append) list = [];
    });
    try {
      final data = await context.api.call(
        '$path?q=${urlPart(q)}&kind=$kind&before=$before${dateFilter()}${member == null ? '' : '&sender=${urlPart(member!.s('id'))}'}',
      );
      if (!mounted || code != version) return;
      final messages = data.list('data');
      setState(() {
        list.addAll(widget.thread == null ? messages : messages.reversed);
        more = data.yes('more');
      });
    } catch (e) {
      if (mounted && code == version) setState(() => error = displayError(e));
    } finally {
      if (mounted && code == version) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(14),
        child: CupertinoSearchTextField(
          placeholder: widget.saved ? '搜索收藏' : '搜索聊天记录',
          backgroundColor: context.paper,
          onChanged: (value) {
            timer?.cancel();
            timer = Timer(const Duration(milliseconds: 220), () {
              q = value.trim();
              load();
            });
          },
        ),
      ),
      if (!widget.saved && widget.kind.isEmpty)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if (widget.thread != null) ...[
                LinkText(
                  date == null ? '日期' : '${date!.month}月${date!.day}日 ×',
                  date == null
                      ? chooseDay
                      : () {
                          date = null;
                          load();
                        },
                  color: date != null ? blue : context.sub,
                ),
                if (widget.thread!.s('kind') == 'group')
                  LinkText(
                    member == null ? '群成员' : '${nameOf(member!)} ×',
                    member == null
                        ? chooseMember
                        : () {
                            member = null;
                            load();
                          },
                    color: member != null ? blue : context.sub,
                  ),
              ],
              for (final pair in [
                ('全部', ''),
                ('图片/视频', 'image,video'),
                ('文件', 'file'),
                ('语音', 'audio'),
                ('通话', 'call'),
                ('投票', 'poll'),
              ])
                LinkText(pair.$1, () {
                  kind = pair.$2;
                  load();
                }, color: kind == pair.$2 ? blue : context.sub),
            ],
          ),
        ),
      Expanded(
        child: RefreshIndicator.adaptive(
          onRefresh: load,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              for (final msg in list)
                HistoryRow(
                  msg,
                  remove: widget.saved
                      ? () async {
                          if (await context.submit(
                                    'messages/${msg.s('id')}/action',
                                    {'action': 'save', 'value': false},
                                  ) !=
                                  null &&
                              mounted) {
                            await load();
                          }
                        }
                      : null,
                ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(25),
                  child: CupertinoActivityIndicator(),
                )
              else if (error != null)
                Empty(error!, action: '重试', onTap: load)
              else if (list.isEmpty)
                Empty(widget.saved ? '还没有收藏的消息' : '没有找到记录', icon: CI.doc_text)
              else if (more)
                LinkText('查看更多', () => load(append: true)),
            ],
          ),
        ),
      ),
    ],
  );
}

class FilesPage extends StatelessWidget {
  const FilesPage({super.key, this.thread});
  final Data? thread;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.canvas,
    appBar: Header(
      thread == null ? '我的文件' : '聊天文件',
      trailing: [
        if (thread == null)
          Tool(
            CI.desktopcomputer,
            '我的电脑',
            () => openDialog(context, context.api.me),
          ),
      ],
    ),
    body: HistoryPage(
      thread: thread,
      // Voice messages belong to the conversation. Keep them out of the
      // account-level "My Files" view while preserving chat-file behavior.
      kind: thread == null ? 'file,image,video' : 'file,image,video,audio',
    ),
  );
}

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});
  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  bool posts = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.canvas,
    appBar: const Header('我的收藏'),
    body: Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            LinkText(
              '消息',
              () => setState(() => posts = false),
              color: posts ? context.sub : blue,
            ),
            LinkText(
              '动态',
              () => setState(() => posts = true),
              color: posts ? blue : context.sub,
            ),
          ],
        ),
        Expanded(
          child: posts
              ? const FeedList(scope: 'saved')
              : const HistoryPage(saved: true),
        ),
      ],
    ),
  );
}
