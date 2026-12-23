part of 'main.dart';

class _AudioLink extends ChangeNotifier {
  lk.Room? _room;
  lk.Room get room => _room ??= (lk.Room()..addListener(update));
  bool speaking(String id) {
    final link = _room;
    if (closed || !online || link == null) return false;
    final participant = link.getParticipantByIdentity(id);
    return participant != null &&
        participant.isSpeaking &&
        participant.isMicrophoneEnabled();
  }

  bool mic = false, speaker = true, connecting = false, closed = false;
  String error = '';
  bool get online => _room?.connectionState == lk.ConnectionState.connected;
  String get status => online
      ? '语音已连接'
      : connecting
      ? '正在连接语音…'
      : error.isNotEmpty
      ? error
      : '语音已断开，点击重连';

  void update() {
    if (!closed) notifyListeners();
  }

  Future<void> connect(Client api, String path) async {
    if (online || connecting || closed) return;
    connecting = true;
    error = '';
    update();
    try {
      final credentials = await api.call('$path/token', {});
      var uri = Uri.parse(credentials.s('url'));
      if (['localhost', '127.0.0.1', '::1'].contains(uri.host)) {
        uri = uri.replace(host: Uri.parse(api.base).host);
      }
      if (closed) return;
      await room.connect('$uri', credentials.s('token'));
      if (closed) return;
      try {
        await lk.AudioManager.instance.setSpeakerOutputPreferred(speaker);
      } catch (_) {
        // A device without speaker routing can still publish camera and mic.
        speaker = false;
      }
    } catch (e) {
      error = e is ClientError ? e.message : '语音未连接，点击重试';
      if (!closed && _room != null) await _room!.disconnect();
    } finally {
      connecting = false;
      update();
    }
  }

  Future<void> microphone(bool value) async {
    if (closed) return;
    if (value &&
        Platform.isAndroid &&
        !await Permission.microphone.request().isGranted) {
      throw const ClientError('请在系统设置中允许使用麦克风');
    }
    if (closed) return;
    try {
      final track = await room.localParticipant?.setMicrophoneEnabled(value);
      if (value && track == null) throw const ClientError('没有可用的麦克风');
      mic = value;
    } catch (_) {
      throw const ClientError('麦克风未开启，请检查麦克风权限');
    } finally {
      update();
    }
  }

  Future<void> output() async {
    await lk.AudioManager.instance.setSpeakerOutputPreferred(!speaker);
    speaker = !speaker;
    update();
  }

  Future<void> close() async {
    if (closed) return;
    closed = true;
    if (_room == null) {
      dispose();
      return;
    }
    room.removeListener(update);
    try {
      await room.disconnect();
    } finally {
      await room.dispose();
      dispose();
    }
  }
}

final _callScreen = ValueNotifier<String?>(null);
Future<void> callPerson(BuildContext context, Data person) async {
  final api = context.api;
  final chat = await context.attempt(() => api.dialog(person.s('id')));
  if (chat != null && context.mounted) {
    await startCall(context, api.thread(chat));
  }
}

Future<void> startCall(
  BuildContext context,
  Data thread, {
  String? mode,
}) async {
  final api = context.api;
  if (_callScreen.value != null) {
    context.notice('请先结束当前通话');
    return;
  }
  if (mode == null) {
    final pick = await context.choose(['语音通话', '视频通话']);
    if (pick == null || !context.mounted) return;
    mode = pick == '视频通话' ? 'video' : 'audio';
  }
  List<String>? members;
  if (thread.s('kind') == 'group') {
    members = await context.go<List<String>>(_CallPicker(thread), modal: true);
    if (!context.mounted || members == null || members.isEmpty) return;
  }
  final res = await context.submit('chats/${urlPart(thread.s('id'))}/call', {
    'mode': mode,
    'members': ?members,
  });
  if (res == null || !context.mounted) return;
  await _showCall(
    Navigator.of(context),
    api,
    res.s('id'),
    thread,
    video: mode == 'video',
  );
}

Future<void> _showCall(
  NavigatorState nav,
  Client api,
  String id,
  Data thread, {
  required bool video,
}) async {
  if (_callScreen.value != null || !nav.mounted) return;
  _callScreen.value = id;
  try {
    await nav.push(
      CupertinoPageRoute(
        builder: (_) => _CallScreen(id, thread, video: video),
        fullscreenDialog: true,
      ),
    );
  } finally {
    _callScreen.value = null;
    if (api.signedIn) {
      try {
        await api.run('calls/${urlPart(id)}/action', {'action': 'end'});
      } catch (_) {
        await api.refresh();
      }
    }
  }
}

class IncomingCallOverlay extends StatefulWidget {
  const IncomingCallOverlay(this.navigator, {super.key});
  final GlobalKey<NavigatorState> navigator;
  @override
  State<IncomingCallOverlay> createState() => _IncomingCallOverlayState();
}

class _IncomingCallOverlayState extends State<IncomingCallOverlay> {
  Map<String, int>? unread;
  Data? alert;
  Timer? timer;
  bool busy = false;
  String? callKey;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final api = context.app;
    final allowed =
        api.settings['notifications'] != false && api.me.s('status') != '请勿打扰';
    final calls = api.data.list('calls');
    final latest = calls
        .where((c) => c.s('myState') == 'invited')
        .firstOrNull
        ?.s('id');
    bool ring = latest != null && latest != callKey;
    callKey = latest;
    if (unread != null &&
        allowed &&
        latest == null &&
        _callScreen.value == null) {
      final event = api.conversations
          .where(
            (t) =>
                !t.yes('hidden') &&
                t.s('id') != _activeChat.value &&
                (!t.yes('muted') || t.yes('mentioned')) &&
                t.n('unread') > (unread![t.s('id')] ?? 0) &&
                !t.yes('marked'),
          )
          .firstOrNull;
      if (event != null) {
        alert = event;
        ring = true;
        timer?.cancel();
        timer = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() => alert = null);
        });
      }
    }
    if (alert != null && api.thread(alert!.s('id')).n('unread') == 0) {
      alert = null;
    }
    unread = {for (final t in api.conversations) t.s('id'): t.n('unread')};
    if (ring && allowed) {
      if (api.settings['sound'] != false) {
        SystemSound.play(SystemSoundType.alert);
      }
      if (api.settings['vibrate'] != false) HapticFeedback.mediumImpact();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> answer(Data call, bool accept) async {
    final api = context.api;
    final nav = widget.navigator.currentState;
    if (nav == null || busy) return;
    setState(() => busy = true);
    try {
      final id = call.s('id');
      if (!accept || call.s('myState') == 'invited') {
        await api.run('calls/${urlPart(id)}/action', {
          'action': accept
              ? 'accept'
              : call.s('myState') == 'joined'
              ? 'end'
              : 'decline',
        });
      }
      if (accept && mounted) {
        await _showCall(
          nav,
          api,
          id,
          api.thread(call.s('chat')),
          video: call.s('mode') == 'video',
        );
      }
    } catch (e) {
      if (mounted) context.notice(displayError(e), target: nav.overlay);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // This banner is a sibling of Navigator. Its buttons can't use Tooltip.
  Widget bannerAction(
    IconData icon,
    String title,
    VoidCallback onTap, {
    Color? color,
  }) => Tap(
    label: title,
    radius: 22,
    color: color,
    onTap: busy ? null : onTap,
    child: SizedBox.square(
      dimension: 44,
      child: Icon(
        icon,
        size: color == null ? 17 : 23,
        color: color == null ? context.sub : white,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final api = context.app;
    return ValueListenableBuilder(
      valueListenable: _callScreen,
      builder: (_, active, _) {
        final call = api.data
            .list('calls')
            .where((c) => c.s('id') != active)
            .firstOrNull;
        if (active != null || call == null && alert == null) {
          return const SizedBox.shrink();
        }
        final t = call == null ? alert! : api.thread(call.s('chat'));
        final video = call?.s('mode') == 'video',
            joined = call?.s('myState') == 'joined';
        return SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Container(
              margin: const EdgeInsets.fromLTRB(10, 4, 10, 0),
              child: Material(
                elevation: 7,
                shadowColor: Colors.black38,
                color: context.paper,
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.circular(16),
                child: Tap(
                  onTap: call != null
                      ? null
                      : () {
                          final nav = widget.navigator.currentState;
                          setState(() => alert = null);
                          if (nav != null) {
                            nav.push(
                              CupertinoPageRoute(builder: (_) => ChatPage(t)),
                            );
                          }
                        },
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Face(t, size: 42),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.s('title'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              call == null
                                  ? (api.settings['details'] == false
                                        ? '收到一条新消息'
                                        : t.s('preview'))
                                  : joined
                                  ? '返回通话'
                                  : video
                                  ? '邀请你视频通话'
                                  : '邀请你语音通话',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.sub,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (call != null) ...[
                        bannerAction(
                          CI.phone_down_fill,
                          joined ? '挂断' : '拒绝',
                          () => answer(call, false),
                          color: red,
                        ),
                        const SizedBox(width: 10),
                        bannerAction(
                          video ? CI.video_camera_solid : CI.phone_fill,
                          joined ? '返回通话' : '接听',
                          () => answer(call, true),
                          color: green,
                        ),
                      ] else
                        bannerAction(
                          CI.xmark,
                          '关闭提醒',
                          () => setState(() => alert = null),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CallScreen extends StatefulWidget {
  const _CallScreen(this.id, this.thread, {required this.video});
  final bool video;
  final String id;
  final Data thread;
  @override
  State<_CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<_CallScreen> {
  late final api = context.api;
  late final path = 'calls/${urlPart(widget.id)}';
  final link = _AudioLink();
  Data get call => api.find('calls', widget.id);
  bool get video => widget.video;
  late final camera = CallCamera(video: video);
  late final media = Listenable.merge([link, camera]);
  bool connecting = true;
  bool videoFailed = false;
  bool micWanted = true;
  late final Timer clock;
  bool closing = false;
  @override
  void initState() {
    super.initState();
    link.speaker = video;
    clock = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || closing) return;
      if (t.tick % 18 == 0) unawaited(ping());
      if (call.isEmpty && !api.offline) {
        end();
      } else {
        setState(() {});
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !closing) unawaited(connect());
    });
  }

  Future<void> ping() async {
    try {
      await api.call('$path/action', {'action': 'heartbeat'});
    } catch (e) {
      if (mounted && e is ClientError && e.code == 404) end();
    }
  }

  void end() {
    if (!closing && mounted) {
      closing = true;
      context.back();
    }
  }

  Future<void> connect() async {
    if (link.connecting || closing) return;
    setState(() {
      connecting = true;
      videoFailed = false;
    });
    // Open the local preview independently of the network and microphone.
    // Finish asking for camera access before requesting microphone access.
    await Future.wait([
      if (video) context.attempt(camera.start),
      link.connect(api, path),
    ]);
    if (!mounted || closing) return;
    setState(() => connecting = false);
    if (!link.online || link.error.isNotEmpty) return;
    await Future.wait([
      if (video) publishCamera(),
      if (micWanted) context.attempt(() => link.microphone(true)),
    ]);
  }

  Future<void> publishCamera() async {
    final participant = link.room.localParticipant;
    if (!video ||
        connecting ||
        !link.online ||
        participant == null ||
        closing) {
      return;
    }
    if (videoFailed) setState(() => videoFailed = false);
    try {
      await camera.publish(participant);
    } on ClientError {
      if (mounted && !closing) setState(() => videoFailed = true);
    }
  }

  Future<void> toggleCamera() async {
    if (videoFailed) setState(() => videoFailed = false);
    await camera.toggle();
    if (mounted && !closing && camera.enabled) await publishCamera();
  }

  Future<void> toggleMic() async {
    if (connecting || !link.online || closing) return;
    final value = !link.mic;
    await link.microphone(value);
    micWanted = value;
  }

  @override
  void dispose() {
    clock.cancel();
    camera.dispose();
    unawaited(link.close());
    super.dispose();
  }

  Widget button(
    IconData icon,
    String title,
    Future<void> Function() action, {
    Color color = Colors.white24,
  }) {
    return Expanded(
      child: Tap(
        onTap: () => context.attempt(action),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: color,
              child: Icon(icon, color: white, size: 25),
            ),
            const SizedBox(height: 7),
            Text(
              title,
              style: const TextStyle(
                color: white,
                fontSize: 12,
                shadows: [Shadow(blurRadius: 4)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.thread;
    final since = DateTime.tryParse(call.s('answeredAt'));
    final seconds = since == null
        ? 0
        : DateTime.now().difference(since).inSeconds.clamp(0, 999999);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xff182033),
        body: AnimatedBuilder(
          animation: media,
          builder: (_, _) {
            final tracks = [
              ...link.room.remoteParticipants.values
                  .expand((p) => p.videoTrackPublications)
                  .where((p) => !p.muted)
                  .map((p) => p.track)
                  .whereType<lk.VideoTrack>(),
              ?camera.preview,
            ];
            final disconnected = !link.online || link.error.isNotEmpty;
            final status = connecting
                ? video
                      ? '正在连接视频通话…'
                      : '正在连接语音…'
                : disconnected
                ? video
                      ? '视频通话未连接，点击重试'
                      : link.status
                : videoFailed
                ? '视频未发送，点击重试'
                : since == null
                ? '正在等待对方接受邀请…'
                : durationText(seconds);
            return Stack(
              fit: StackFit.expand,
              children: [
                if (tracks.isEmpty) ...[
                  const Art('brand/1'),
                  const ColoredBox(color: Colors.black54),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Face(t, size: 99),
                        const SizedBox(height: 20),
                        Text(
                          t.s('title'),
                          style: const TextStyle(fontSize: 25, color: white),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          video ? '视频通话' : '语音通话',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 15,
                          ),
                        ),
                        if (t.s('kind') != 'direct')
                          Text(
                            "${call.list('members').where((m) => m.s('state') == 'joined').length} 人已加入",
                            style: const TextStyle(color: white),
                          ),
                      ],
                    ),
                  ),
                ] else if (tracks.length == 1)
                  lk.VideoTrackRenderer(
                    tracks.first,
                    fit: lk.VideoViewFit.cover,
                  )
                else if (tracks.length == 2) ...[
                  lk.VideoTrackRenderer(
                    tracks.first,
                    fit: lk.VideoViewFit.cover,
                  ),
                  Positioned(
                    right: 14,
                    top: 106,
                    width: 108,
                    height: 164,
                    child: lk.VideoTrackRenderer(
                      tracks.last,
                      fit: lk.VideoViewFit.cover,
                    ),
                  ),
                ] else
                  GridView.count(
                    crossAxisCount: 2,
                    children: [
                      for (final track in tracks)
                        lk.VideoTrackRenderer(
                          track,
                          fit: lk.VideoViewFit.cover,
                        ),
                    ],
                  ),
                if (tracks.isNotEmpty)
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black87,
                            Colors.transparent,
                            Colors.transparent,
                            Colors.black87,
                          ],
                          stops: [0, .26, .69, 1],
                        ),
                      ),
                    ),
                  ),
                SafeArea(
                  child: Column(
                    children: [
                      if (tracks.isNotEmpty && since == null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                          child: Text(
                            t.s('title'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: white,
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              shadows: [Shadow(blurRadius: 4)],
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Tap(
                          onTap: connecting
                              ? null
                              : disconnected
                              ? connect
                              : videoFailed
                              ? publishCamera
                              : null,
                          child: Text(
                            status,
                            style: const TextStyle(
                              color: white,
                              fontSize: 16,
                              shadows: [Shadow(blurRadius: 4)],
                            ),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          button(
                            link.mic ? CI.mic_fill : CI.mic_slash_fill,
                            link.mic ? '静音' : '开麦',
                            toggleMic,
                          ),
                          button(
                            link.speaker ? CI.speaker_3_fill : CI.speaker_fill,
                            link.speaker ? '免提中' : '免提',
                            link.output,
                          ),
                          if (video)
                            button(
                              camera.enabled
                                  ? CI.video_camera_solid
                                  : CI.video_camera,
                              camera.opening
                                  ? '开启中'
                                  : camera.enabled
                                  ? '关相机'
                                  : '开相机',
                              toggleCamera,
                            ),
                          if (video && camera.canFlip)
                            button(CI.switch_camera, '翻转', camera.flip),
                          button(
                            CI.phone_down_fill,
                            '挂断',
                            () async => end(),
                            color: red,
                          ),
                        ],
                      ),
                      const SizedBox(height: 37),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CallPicker extends StatefulWidget {
  const _CallPicker(this.thread);
  final Data thread;
  @override
  State<_CallPicker> createState() => _CallPickerState();
}

class _CallPickerState extends State<_CallPicker> {
  final selected = <String>{};
  String q = '';
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    return Scaffold(
      appBar: Header(
        '选择参与通话的成员',
        trailing: [
          LinkText(
            '确定(${selected.length})',
            selected.isEmpty ? null : () => context.back(selected.toList()),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: CupertinoSearchTextField(
              placeholder: '搜索群成员',
              onChanged: (v) => setState(() => q = v),
            ),
          ),
          Expanded(
            child: Fetch('groups/${urlPart(widget.thread.s('id'))}', (
              c,
              r,
              refresh,
            ) {
              final members = r
                  .list('members')
                  .where(
                    (m) => m.s('id') != api.id && matches(q, m.item('person')),
                  )
                  .toList();
              if (members.isEmpty) {
                return const Empty('没有可选成员', icon: CI.person_2);
              }
              return ListView.builder(
                itemCount: members.length,
                itemBuilder: (ctx, i) {
                  final m = members[i],
                      id = m.s('id'),
                      checked = selected.contains(id);
                  return PersonRow(
                    m.item('person'),
                    tail: Icon(
                      checked ? CI.checkmark_circle_fill : CI.circle,
                      color: checked ? blue : faint,
                    ),
                    onTap: () {
                      if (!checked && selected.length >= 15) {
                        context.notice('最多邀请 15 人');
                        return;
                      }
                      setState(() {
                        if (!selected.add(id)) selected.remove(id);
                      });
                    },
                  );
                },
              );
            }),
          ),
        ],
      ),
    );
  }
}
