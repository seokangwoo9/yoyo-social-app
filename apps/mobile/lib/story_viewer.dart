part of 'main.dart';

class StoryViewerPage extends StatefulWidget {
  const StoryViewerPage({
    super.key,
    required this.groups,
    this.initialGroup = 0,
  });
  final List<List<Data>> groups;
  final int initialGroup;
  @override
  State<StoryViewerPage> createState() => _StoryViewerPageState();
}

class _StoryViewerPageState extends State<StoryViewerPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Client api;
  late final AnimationController progress;
  late int group, index;
  late List<List<Data>> groups;
  Data get story => groups[group][index];
  Data get person => story.item('person');
  VideoPlayerController? player;
  Timer? expiry;
  ImageStream? stream;
  ImageStreamListener? listener;
  NetworkImage? image;
  int generation = 0;
  bool holding = false,
      interacting = false,
      background = false,
      ready = false,
      failed = false,
      closing = false;
  bool get paused => holding || interacting || background || closing;
  bool sound = true;
  final liking = <String>{};
  double vertical = 0, horizontal = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    api = context.api..addListener(_checkAccess);
    progress =
        AnimationController(vsync: this, duration: const Duration(seconds: 6))
          ..addStatusListener((s) {
            if (s == AnimationStatus.completed &&
                player == null &&
                ready &&
                !paused) {
              _move(1);
            }
          });
    groups = [
      for (final g in widget.groups)
        [
          for (final s in g) {...s},
        ],
    ];
    group = widget.initialGroup;
    index = _first(group);
    _load();
  }

  int _first(int i) {
    final unread = groups[i].indexWhere((s) => !s.yes('viewed'));
    return unread < 0 ? 0 : unread;
  }

  bool get allowed =>
      api.can('social.stories.view') &&
      api.stories.any((s) => s.s('id') == story.s('id'));
  void _checkAccess() {
    if (!mounted || closing || allowed) return;
    ready = false;
    _playback();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !closing && !allowed) {
        if (interacting) {
          setState(() {});
          return;
        }
        _close();
      }
    });
    if (mounted) setState(() {});
  }

  void _release() {
    generation++;
    expiry?.cancel();
    if (listener != null) stream?.removeListener(listener!);
    listener = null;
    stream = null;
    image = null;
    player?.removeListener(_videoProgress);
    player?.dispose();
    player = null;
    progress.reset();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    api.removeListener(_checkAccess);
    _release();
    progress.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    background = state != AppLifecycleState.resumed;
    if (!background) _checkAccess();
    _playback();
  }

  Future<void> _load() async {
    _release();
    final stamp = generation;
    ready = failed = false;
    if (!allowed) {
      _checkAccess();
      return;
    }
    final until = DateTime.parse(story.s('expires')).difference(api.serverNow);
    expiry = Timer(until, _checkAccess);
    final url = api.fileUrl(story.s('media'));
    if (story.s('mediaKind') == 'video') {
      final next = VideoPlayerController.networkUrl(
        Uri.parse(url),
        httpHeaders: api.headers,
      );
      player = next;
      try {
        await next.initialize();
        if (!mounted || stamp != generation) return;
        next.addListener(_videoProgress);
        await next.setVolume(sound && !story.yes('muted') ? 1 : 0);
        _loaded(stamp);
      } catch (_) {
        _fail(stamp);
      }
    } else {
      image = NetworkImage(url, headers: api.headers);
      stream = image!.resolve(ImageConfiguration.empty);
      listener = ImageStreamListener((info, sync) {
        info.dispose();
        if (ready || stamp != generation) return;
        WidgetsBinding.instance.addPostFrameCallback((_) => _loaded(stamp));
      }, onError: (e, stack) => _fail(stamp));
      stream!.addListener(listener!);
    }
  }

  void _fail(int stamp) {
    if (!mounted || stamp != generation) return;
    setState(() {
      failed = true;
      ready = false;
    });
    _playback();
  }

  void _loaded(int stamp) {
    if (!mounted || stamp != generation || ready || !allowed) return;
    setState(() => ready = true);
    _playback();
  }

  Future<void> _mark(Data item) async {
    try {
      await api.call('stories/${item.s('id')}/view', {});
      item['viewed'] = true;
      final current = api.find('stories', item.s('id'));
      if (current.isNotEmpty) {
        current['viewed'] = true;
        api.emit();
      }
    } on ClientError catch (e) {
      if (e.code == 404 || e.code == 403) unawaited(api.refresh());
    }
  }

  void _playback() {
    if (!ready || paused) {
      progress.stop();
      player?.pause();
      return;
    }
    if (!story.yes('mine') && !story.yes('viewed')) unawaited(_mark(story));
    if (player != null) {
      player!.play();
    } else {
      progress.forward();
    }
  }

  void _videoProgress() {
    final p = player?.value;
    if (p == null || !mounted || !ready || paused) return;
    if (p.hasError) {
      _fail(generation);
      return;
    }
    if (p.isCompleted) {
      _move(1);
      return;
    }
    if (p.duration.inMilliseconds > 0) {
      progress.value = (p.position.inMilliseconds / p.duration.inMilliseconds)
          .clamp(0, 1);
    }
  }

  void _close() {
    if (closing || !mounted) return;
    closing = true;
    _playback();
    context.back();
  }

  void _move(int delta, {bool author = false}) {
    if (closing || interacting) return;
    final i = index + delta;
    if (!author && i >= 0 && i < groups[group].length) {
      index = i;
    } else if (group + delta >= groups.length) {
      _close();
      return;
    } else if (group + delta >= 0) {
      group += delta;
      index = author || delta > 0 ? _first(group) : groups[group].length - 1;
    } else {
      index = 0;
    }
    holding = false;
    setState(_loadSync);
  }

  void _loadSync() {
    unawaited(_load());
  }

  Future<void> _during(Future<void> Function() action) async {
    if (interacting || closing) return;
    interacting = true;
    _playback();
    try {
      await action();
    } finally {
      if (mounted && !closing) {
        interacting = false;
        if (!allowed) {
          _close();
        } else {
          _playback();
        }
      }
    }
  }

  Future<void> _reply() => _during(() async {
    final text = await context.ask(
      '回复${nameOf(person)}',
      hint: '发消息…',
      lines: 3,
      limit: 500,
      action: '发送',
    );
    if (text == null || text.trim().isEmpty || !mounted || !allowed) return;
    final id = story.s('id');
    await context.attempt(() async {
      final chat = await api.dialog(person.s('id'));
      return api.run('chats/${urlPart(chat)}/messages', {
        'text': text.trim(),
        'target': id,
        'kind': 'story',
        'clientId': requestId(),
      });
    }, success: '已发送回复');
  });

  Future<void> _like() async {
    final item = story, id = item.s('id');
    if (!liking.add(id)) return;
    final value = !item.yes('liked');
    setState(() => item['liked'] = value);
    final result = await context.attempt(
      () => api.run('stories/$id/like', {'value': value}),
    );
    liking.remove(id);
    if (mounted && result == null) setState(() => item['liked'] = !value);
  }

  Future<void> _viewers() => _during(() async {
    final result = await context.attempt(
      () => api.call('stories/${story.s('id')}/viewers'),
    );
    if (mounted && result != null) {
      final entries = result.list('data');
      setState(() => story['viewCount'] = entries.length);
      await context.sheet<void>(_StoryAudience(entries));
    }
  });
  Future<void> _remove() => _during(() async {
    if (!await context.confirm('删除这条限时动态？', action: '删除', danger: true) ||
        !mounted) {
      return;
    }
    final result = await context.submit(
      'stories/${story.s('id')}/delete',
      {},
      '已删除',
    );
    if (mounted && result != null) _close();
  });
  String get age {
    final time = DateTime.tryParse(story.s('time')) ?? api.serverNow;
    final diff = api.serverNow.difference(time);
    if (diff.inHours > 0) return '${diff.inHours} 小时前';
    if (diff.inMinutes > 0) return '${diff.inMinutes} 分钟前';
    return '刚刚';
  }

  Widget _content() {
    if (!allowed) return const SizedBox();
    if (failed) {
      return Center(
        child: TextButton.icon(
          onPressed: () => setState(_loadSync),
          icon: const Icon(CI.refresh, color: white),
          label: const Text('重新加载', style: TextStyle(color: white)),
        ),
      );
    }
    if (!ready) {
      return const Center(child: CupertinoActivityIndicator(color: white));
    }
    final video = player;
    final content = video == null
        ? Image(
            image: image!,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const SizedBox(),
          )
        : Center(
            child: AspectRatio(
              aspectRatio: video.value.aspectRatio,
              child: VideoPlayer(video),
            ),
          );
    return _filterStory(story.s('effect'), content);
  }

  @override
  Widget build(BuildContext context) {
    final mine = story.yes('mine');
    final count = groups[group].length;
    final caption = story.s('caption');
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: const Color(0xFF111112),
                        child: _content(),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => _move(
                          d.localPosition.dx <
                                  MediaQuery.sizeOf(context).width * .32
                              ? -1
                              : 1,
                        ),
                        onLongPressStart: (_) {
                          setState(() => holding = true);
                          _playback();
                        },
                        onLongPressEnd: (_) {
                          setState(() => holding = false);
                          _playback();
                        },
                        onLongPressCancel: () {
                          if (holding) {
                            setState(() => holding = false);
                            _playback();
                          }
                        },
                        onVerticalDragStart: (_) => vertical = 0,
                        onVerticalDragUpdate: (d) => vertical += d.delta.dy,
                        onVerticalDragEnd: (d) {
                          if (vertical > 66 || (d.primaryVelocity ?? 0) > 360) {
                            _close();
                          } else if (vertical < -65) {
                            if (mine) {
                              _viewers();
                            } else {
                              _reply();
                            }
                          }
                        },
                        onHorizontalDragStart: (_) => horizontal = 0,
                        onHorizontalDragUpdate: (d) => horizontal += d.delta.dx,
                        onHorizontalDragEnd: (d) {
                          final speed = d.primaryVelocity ?? 0;
                          if (horizontal.abs() > 50 || speed.abs() > 300) {
                            _move(
                              (speed.abs() > 300 ? speed : horizontal) < 0
                                  ? 1
                                  : -1,
                              author: true,
                            );
                          }
                        },
                      ),
                      if (!holding && allowed) ...[
                        const IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black54,
                                  Colors.transparent,
                                  Colors.transparent,
                                  Colors.black54,
                                ],
                                stops: [0, .16, .76, 1],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 9,
                          left: 10,
                          right: 10,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedBuilder(
                                animation: progress,
                                builder: (context, _) => Row(
                                  children: [
                                    for (var j = 0; j < count; j++)
                                      Expanded(
                                        child: Padding(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: count > 28 ? 0.4 : 1.5,
                                          ),
                                          child: LinearProgressIndicator(
                                            value: j < index
                                                ? 1
                                                : j == index
                                                ? progress.value
                                                : 0,
                                            minHeight: 2.5,
                                            backgroundColor: Colors.white38,
                                            color: white,
                                            borderRadius: BorderRadius.circular(
                                              3,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 5),
                              Row(
                                children: [
                                  const SizedBox(width: 4),
                                  Face(person, size: 34, frame: false),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          mine ? '你的动态' : nameOf(person),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: white,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14,
                                          ),
                                        ),
                                        Text(
                                          age,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (player != null && !story.yes('muted'))
                                    Tool(
                                      sound
                                          ? Icons.volume_up_outlined
                                          : Icons.volume_off_outlined,
                                      sound ? '静音' : '开启声音',
                                      () {
                                        setState(() => sound = !sound);
                                        player?.setVolume(sound ? 1 : 0);
                                      },
                                      color: white,
                                      size: 21,
                                    ),
                                  Tool(
                                    CI.ellipsis,
                                    '更多操作',
                                    () => mine
                                        ? _remove()
                                        : _during(
                                            () => report(
                                              context,
                                              'story',
                                              story.s('id'),
                                            ),
                                          ),
                                    color: white,
                                    size: 20,
                                  ),
                                  Tool(
                                    CI.xmark,
                                    '关闭动态',
                                    _close,
                                    color: white,
                                    size: 23,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (caption.isNotEmpty)
                          Positioned(
                            left: 17,
                            right: 17,
                            bottom: 22,
                            child: GestureDetector(
                              onTap: () => _during(
                                () => context.sheet<void>(
                                  Padding(
                                    padding: const EdgeInsets.all(22),
                                    child: SingleChildScrollView(
                                      child: Text(caption),
                                    ),
                                  ),
                                ),
                              ),
                              child: Text(
                                caption,
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: white,
                                  fontSize: 16,
                                  height: 1.4,
                                  shadows: [
                                    Shadow(blurRadius: 7, color: Colors.black),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(13, 10, 10, 10),
                child: Row(
                  children: mine
                      ? [
                          TextButton.icon(
                            onPressed: _viewers,
                            icon: const Icon(CI.eye, color: white, size: 22),
                            label: Text(
                              '${story.n('viewCount')} 人看过',
                              style: const TextStyle(color: white),
                            ),
                          ),
                          const Spacer(),
                          if (_mayCreateStory(api))
                            Tool(
                              CI.plus_circle,
                              '添加限时动态',
                              () => _during(() async {
                                final posted = await context.go<bool>(
                                  const StoryCameraPage(),
                                  modal: true,
                                );
                                if (mounted && posted == true) _close();
                              }),
                              color: white,
                              size: 27,
                            ),
                        ]
                      : [
                          Expanded(
                            child: GestureDetector(
                              onTap: _reply,
                              child: Container(
                                height: 44,
                                alignment: Alignment.centerLeft,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 17,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(color: Colors.white60),
                                ),
                                child: const Text(
                                  '发消息…',
                                  style: TextStyle(color: white, fontSize: 15),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 9),
                          Tool(
                            story.yes('liked') ? CI.heart_fill : CI.heart,
                            story.yes('liked') ? '取消赞' : '点赞',
                            _like,
                            color: story.yes('liked')
                                ? const Color(0xFFFF3856)
                                : white,
                            size: 28,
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
}

class _StoryAudience extends StatelessWidget {
  const _StoryAudience(this.items);
  final List<Data> items;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) > 100 ||
                details.localPosition.dy > 62) {
              context.back();
            }
          },
          child: SizedBox(
            width: double.infinity,
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 10),
                  height: 4,
                  width: 36,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    color: context.line,
                  ),
                ),
                Text(
                  '浏览记录（${items.length}）',
                  style: TextStyle(
                    fontSize: 17,
                    color: context.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (items.isEmpty) Text('还没有人看过', style: TextStyle(color: context.sub)),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: items.length,
            itemBuilder: (context, i) {
              final person = items[i].item('person');
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Face(person, size: 38, frame: false),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        nameOf(person),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (items[i].yes('liked'))
                      const Icon(
                        CI.heart_fill,
                        color: Color(0xFFFF3856),
                        size: 21,
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
