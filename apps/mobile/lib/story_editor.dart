part of 'main.dart';

const _cardColors = [
  [Color(0xFF612BCA), Color(0xFFEB396E), Color(0xFFFF9A53)],
  [Color(0xFF2054AB), Color(0xFF089CE3), Color(0xFF36CCA6)],
  [Color(0xFFFB7066), Color(0xFFFF9072), Color(0xFFFFBC6F)],
  [Color(0xFF192023), Color(0xFF34363A), Color(0xFF45494D)],
];

/// A file result is returned to existing attachment pickers. Publishers return true.
class _StoryEditor extends StatefulWidget {
  const _StoryEditor({
    required this.file,
    required this.kind,
    required this.mode,
    required this.lens,
    required this.picker,
    this.mirror = false,
    this.animated = false,
  });
  final File? file;
  final String kind, mode;
  final _Lens lens;
  final bool picker, mirror, animated;
  @override
  State<_StoryEditor> createState() => _StoryEditorState();
}

class _StoryEditorState extends State<_StoryEditor>
    with WidgetsBindingObserver {
  final canvas = GlobalKey();
  final clientId = requestId();
  late _Lens lens = widget.lens;
  VideoPlayerController? video;
  bool muted = false, ready = false, failed = false, busy = false;
  bool get movie => widget.kind == 'video';
  bool get editable => !movie && !widget.animated;
  bool get story => widget.mode == 'STORY' && !widget.picker;
  int tint = 0, ink = 0;
  String overlay = '', caption = '', privacy = 'friends';
  Offset position = const Offset(.5, .5);
  double fontSize = 32;
  final inks = const [
    white,
    Colors.black,
    Color(0xFFFFE172),
    Color(0xFFFD597B),
    Color(0xFF83E9FF),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (movie) {
      _loadVideo();
    } else if (widget.file == null) {
      ready = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _editText();
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadImage();
      });
    }
  }

  Future<void> _loadImage() async {
    var error = false;
    await precacheImage(
      FileImage(widget.file!),
      context,
      onError: (_, _) => error = true,
    );
    if (mounted) {
      setState(() {
        failed = error;
        ready = !error;
      });
    }
  }

  Future<void> _loadVideo() async {
    final controller = VideoPlayerController.file(widget.file!);
    video = controller;
    try {
      await controller.initialize();
      if (!mounted) return;
      await controller.setLooping(true);
      await controller.play();
      if (mounted) setState(() => ready = true);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!ready || busy) return;
    if (state == AppLifecycleState.resumed) {
      video?.play();
    } else {
      video?.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    video?.dispose();
    super.dispose();
  }

  Future<void> _editText() async {
    final text = await context.ask(
      '文字',
      hint: '输入文字…',
      initial: overlay,
      limit: 120,
      lines: 4,
      empty: true,
      action: '完成',
    );
    if (text != null && mounted) setState(() => overlay = text);
  }

  Future<void> _caption() async {
    video?.pause();
    final text = await context.ask(
      '添加说明',
      initial: caption,
      hint: '写点什么…',
      limit: 300,
      lines: 4,
      empty: true,
      action: '完成',
    );
    if (!mounted) return;
    if (text != null) setState(() => caption = text);
    video?.play();
  }

  Future<void> _audience() async {
    final choice = await context.choose([
      '好友可见',
      '仅自己可见',
    ], title: story ? '谁可以看这条限时动态' : '谁可以看这条动态');
    if (!mounted || choice == null) return;
    setState(() => privacy = choice == '好友可见' ? 'friends' : 'private');
  }

  Future<void> _send() async {
    if (!ready || busy) return;
    if (widget.file == null && overlay.trim().isEmpty) {
      await _editText();
      return;
    }
    final api = context.api;
    setState(() => busy = true);
    video?.pause();
    File? temporary;
    try {
      final flatten =
          editable &&
          (story ||
              widget.file == null ||
              overlay.isNotEmpty ||
              widget.mirror ||
              (lens != _Lens.original && !story));
      final output = flatten ? await _exportStory(canvas) : widget.file!;
      if (flatten) temporary = output;
      if (!mounted) return;
      if (widget.picker) {
        temporary = null;
        context.back(output);
        return;
      }
      final media = await api.upload(output, widget.kind);
      if (!mounted) return;
      if (story) {
        await api.run('stories', {
          'media': media,
          'caption': caption,
          'clientId': clientId,
          'visibility': privacy,
          'effect': flatten ? 'original' : lens.name,
          'muted': muted,
        });
      } else {
        await api.run('posts', {
          'media': [media],
          'text': caption,
          'visibility': privacy,
          'clientId': clientId,
        });
      }
      if (mounted) {
        context.notice(story ? '限时动态已发布' : '已发布到动态');
        context.back(true);
      }
    } catch (e) {
      if (mounted) {
        context.notice(displayError(e));
        setState(() => busy = false);
        video?.play();
      }
    } finally {
      if (temporary != null) await _discardCapture(temporary);
    }
  }

  Widget _art() {
    if (widget.file == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: _cardColors[tint],
          ),
        ),
      );
    }
    if (!ready) {
      return Center(
        child: failed
            ? const Text('无法打开这个文件', style: TextStyle(color: white))
            : const CupertinoActivityIndicator(color: white),
      );
    }
    if (movie) {
      return lens.wrap(
        Center(
          child: AspectRatio(
            aspectRatio: video!.value.aspectRatio,
            child: VideoPlayer(video!),
          ),
        ),
      );
    }
    Widget photo = Image.file(
      widget.file!,
      fit: story && !widget.animated ? BoxFit.cover : BoxFit.contain,
      errorBuilder: (_, _, _) => const SizedBox(),
    );
    if (widget.mirror) photo = Transform.flip(flipX: true, child: photo);
    return lens.wrap(photo);
  }

  Widget _canvas() => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      return RepaintBoundary(
        key: canvas,
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _art(),
              if (overlay.isNotEmpty)
                Align(
                  alignment: Alignment(
                    position.dx * 2 - 1,
                    position.dy * 2 - 1,
                  ),
                  child: GestureDetector(
                    onTap: _editText,
                    onPanUpdate: (d) => setState(() {
                      position = Offset(
                        (position.dx + d.delta.dx / size.width).clamp(0, 1),
                        (position.dy + d.delta.dy / size.height).clamp(
                          .12,
                          .88,
                        ),
                      );
                    }),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: size.height * .63,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: size.width - 36,
                            ),
                            child: Text(
                              overlay,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: fontSize,
                                fontWeight: FontWeight.w700,
                                color: inks[ink],
                                height: 1.18,
                                shadows: const [
                                  Shadow(color: Colors.black38, blurRadius: 5),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final action = widget.picker
        ? '使用'
        : story
        ? '发布限时动态'
        : widget.mode == 'REEL'
        ? '发布短视频'
        : '发布说说';
    return PopScope(
      canPop: !busy,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Column(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(15),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _canvas(),
                            Positioned(
                              left: 8,
                              right: 8,
                              top: 8,
                              child: Row(
                                children: [
                                  _cameraButton(
                                    CI.xmark,
                                    '返回相机',
                                    () => context.back(),
                                    disc: true,
                                  ),
                                  const Spacer(),
                                  if (widget.file == null)
                                    _cameraButton(
                                      CI.color_filter,
                                      '更换背景',
                                      () => setState(
                                        () => tint =
                                            (tint + 1) % _cardColors.length,
                                      ),
                                      disc: true,
                                    ),
                                  if (editable) ...[
                                    if (overlay.isNotEmpty) ...[
                                      _cameraButton(
                                        Icons.format_size_rounded,
                                        '文字大小',
                                        () => setState(
                                          () => fontSize = fontSize == 32
                                              ? 44
                                              : fontSize == 44
                                              ? 24
                                              : 32,
                                        ),
                                        disc: true,
                                      ),
                                      _cameraButton(
                                        Icons.circle,
                                        '文字颜色',
                                        () => setState(
                                          () => ink = (ink + 1) % inks.length,
                                        ),
                                        disc: true,
                                        color: inks[ink],
                                      ),
                                    ],
                                    _cameraButton(
                                      CI.textformat,
                                      '添加文字',
                                      _editText,
                                      disc: true,
                                    ),
                                  ],
                                  if (widget.file != null &&
                                      (story || editable))
                                    _cameraButton(
                                      Icons.filter_vintage_outlined,
                                      '切换滤镜',
                                      () => setState(() {
                                        lens =
                                            _Lens.values[(lens.index + 1) %
                                                _Lens.values.length];
                                      }),
                                      disc: true,
                                    ),
                                  if (movie && story)
                                    _cameraButton(
                                      muted
                                          ? Icons.volume_off_outlined
                                          : Icons.volume_up_outlined,
                                      muted ? '开启声音' : '静音',
                                      () {
                                        setState(() => muted = !muted);
                                        video?.setVolume(muted ? 0 : 1);
                                      },
                                      disc: true,
                                    ),
                                ],
                              ),
                            ),
                            if (!widget.picker)
                              Positioned(
                                bottom: 14,
                                left: 14,
                                right: 14,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: GestureDetector(
                                    onTap: _caption,
                                    behavior: HitTestBehavior.opaque,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 13,
                                        vertical: 11,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.black38,
                                        borderRadius: BorderRadius.circular(22),
                                      ),
                                      child: Text(
                                        caption.isEmpty ? '添加说明…' : caption,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: white,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 11,
                        horizontal: 15,
                      ),
                      child: Row(
                        children: [
                          if (!widget.picker)
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _audience,
                                child: Row(
                                  children: [
                                    Icon(
                                      privacy == 'friends'
                                          ? CI.person_2
                                          : CI.lock,
                                      color: white,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 7),
                                    Flexible(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            privacy == 'friends'
                                                ? '好友可见'
                                                : '仅自己可见',
                                            style: const TextStyle(
                                              color: white,
                                              fontSize: 14,
                                            ),
                                          ),
                                          if (story)
                                            const Text(
                                              '24 小时后消失',
                                              style: TextStyle(
                                                color: Colors.white70,
                                                fontSize: 11,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    const Icon(
                                      CI.chevron_down,
                                      color: white,
                                      size: 13,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (widget.picker) const Spacer(),
                          FilledButton.icon(
                            onPressed: ready ? _send : null,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0074CC),
                              foregroundColor: white,
                              minimumSize: const Size(98, 46),
                            ),
                            iconAlignment: IconAlignment.end,
                            icon: const Icon(CI.arrow_right, size: 18),
                            label: Text(
                              action,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (busy)
                  const ColoredBox(
                    color: Colors.black45,
                    child: Center(
                      child: CupertinoActivityIndicator(color: white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
