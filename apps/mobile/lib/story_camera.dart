part of 'main.dart';

Widget _cameraButton(
  IconData icon,
  String name,
  VoidCallback? tap, {
  bool disc = false,
  Color color = white,
  double size = 24,
}) => Semantics(
  label: name,
  button: true,
  enabled: tap != null,
  child: GestureDetector(
    onTap: tap,
    behavior: HitTestBehavior.opaque,
    child: SizedBox.square(
      dimension: 46,
      child: Center(
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: disc
              ? const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black54,
                )
              : null,
          child: Icon(
            icon,
            color: tap == null ? Colors.white38 : color,
            size: size,
            shadows: const [Shadow(color: Colors.black45, blurRadius: 5)],
          ),
        ),
      ),
    ),
  ),
);

enum _CaptureTool { normal, layout, boomerang, handsFree }

class StoryCameraPage extends StatefulWidget {
  const StoryCameraPage({super.key, this.pickerKind});
  final String? pickerKind;
  @override
  State<StoryCameraPage> createState() => _StoryCameraPageState();
}

class _StoryCameraPageState extends State<StoryCameraPage>
    with WidgetsBindingObserver {
  CameraController? controller;
  final layoutKey = GlobalKey();
  final shots = <File>[];
  // Track camera outputs only. Never delete a file selected from the user's library.
  final _captures = <String, File>{};
  File _own(File file) {
    if (mounted) {
      _captures[file.path] = file;
    } else {
      unawaited(_discardCapture(file));
    }
    return file;
  }

  List<CameraDescription> cameras = [];
  CameraLensDirection facing = CameraLensDirection.front;
  String mode = 'STORY';
  _Lens lens = _Lens.original;
  _CaptureTool tool = _CaptureTool.normal;
  bool grid = false,
      expanded = false,
      flash = false,
      opening = false,
      external = false;
  bool busy = false,
      recording = false,
      starting = false,
      released = false,
      active = true;
  bool get picker => widget.pickerKind != null;
  bool get stillOnly => widget.pickerKind == 'image';
  bool get movieOnly => mode == 'REEL' || widget.pickerKind == 'video';
  bool get layout => tool == _CaptureTool.layout;
  bool get bounce => tool == _CaptureTool.boomerang;
  bool get canShoot =>
      controller?.value.isInitialized == true &&
      !opening &&
      active &&
      !external;
  bool get locked => busy || recording || starting || remaining > 0;
  bool get effects => !movieOnly && !layout && !bounce;
  bool get story => !picker && mode == 'STORY';
  String error = '';
  int layoutCount = 4, delay = 0, remaining = 0, serial = 0;
  double minZoom = 1, maxZoom = 1, zoom = 1, baseZoom = 1, seconds = 0;
  Offset? focus;
  Timer? ticker, focusTimer;
  Future<void> releasing = Future.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (picker) facing = CameraLensDirection.back;
    _open();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (external) return;
    if (!active &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden)) {
      _release();
      if (mounted) setState(() {});
    } else if (active && controller == null && !opening) {
      _open();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    focusTimer?.cancel();
    _release();
    for (final file in _captures.values) {
      unawaited(_discardCapture(file));
    }
    super.dispose();
  }

  Future<void> _release() {
    serial++;
    ticker?.cancel();
    seconds = 0;
    starting = recording = opening = busy = flash = false;
    remaining = 0;
    final old = controller;
    controller = null;
    if (old != null) {
      releasing = releasing
          .then((_) async {
            try {
              if (old.value.isStreamingImages) await old.stopImageStream();
              if (old.value.isRecordingVideo) await old.stopVideoRecording();
            } catch (_) {
              /* Interrupted by the operating system. */
            }
            await old.dispose();
          })
          .catchError((Object _) {});
    }
    return releasing;
  }

  bool audioEnabled = false;
  Future<void> _open() async {
    if (opening || !mounted || external || !active) return;
    final previous = _release();
    final token = serial;
    setState(() {
      opening = true;
      error = '';
      zoom = 1;
    });
    CameraController? camera;
    try {
      await previous;
      if (cameras.isEmpty) {
        cameras = await availableCameras().timeout(const Duration(seconds: 8));
      }
      if (!mounted || serial != token) return;
      final description =
          cameras.where((c) => c.lensDirection == facing).firstOrNull ??
          cameras.firstOrNull;
      if (description == null) throw const ClientError('没有可用的摄像头');
      facing = description.lensDirection;
      audioEnabled = !stillOnly && await Permission.microphone.isGranted;
      if (!mounted || token != serial) return;
      camera = CameraController(
        description,
        ResolutionPreset.high,
        enableAudio: audioEnabled,
        videoBitrate: 3400000,
        audioBitrate: 96000,
        imageFormatGroup: Platform.isIOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.yuv420,
      );
      await camera.initialize().timeout(const Duration(seconds: 25));
      if (!mounted || serial != token) {
        await camera.dispose();
        return;
      }
      await camera.lockCaptureOrientation(DeviceOrientation.portraitUp);
      try {
        await camera.setFlashMode(FlashMode.off);
        minZoom = await camera.getMinZoomLevel();
        maxZoom = await camera.getMaxZoomLevel();
      } on CameraException {
        minZoom = maxZoom = 1;
      }
      if (!mounted || serial != token) {
        await camera.dispose();
        return;
      }
      setState(() {
        controller = camera;
        opening = false;
      });
    } catch (e) {
      if (camera != null) unawaited(camera.dispose().catchError((Object _) {}));
      if (!mounted || serial != token) return;
      setState(() {
        opening = false;
        error = e is CameraException && e.code.contains('Access')
            ? '需要相机或麦克风权限'
            : '无法打开相机';
      });
    }
  }

  void _flip() {
    if (locked || opening) return;
    final other = facing == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    if (!cameras.any((c) => c.lensDirection == other)) {
      context.notice('未找到另一枚摄像头');
      return;
    }
    facing = other;
    _open();
  }

  Future<void> _flash() async {
    if (locked || !canShoot) return;
    final value = !flash;
    try {
      await controller!.setFlashMode(value ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => flash = value);
    } catch (_) {
      if (mounted) context.notice('当前摄像头不支持闪光灯');
    }
  }

  Future<void> _focus(Offset point, Size size) async {
    final camera = controller;
    if (camera == null || locked || layout) return;
    final target = Offset(point.dx / size.width, point.dy / size.height);
    focusTimer?.cancel();
    setState(() => focus = point);
    focusTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) setState(() => focus = null);
    });
    try {
      if (camera.value.focusPointSupported) await camera.setFocusPoint(target);
      if (camera.value.exposurePointSupported) {
        await camera.setExposurePoint(target);
      }
    } on CameraException {
      /* Fixed focus device. */
    }
  }

  Future<void> _zoom(ScaleUpdateDetails d) async {
    if (d.pointerCount < 2 || !canShoot) return;
    final value = (baseZoom * d.scale).clamp(minZoom, maxZoom);
    try {
      await controller!.setZoomLevel(value);
      if (mounted) setState(() => zoom = value);
    } on CameraException {
      /* Camera changing. */
    }
  }

  Future<void> _edit(
    File? file, {
    bool video = false,
    bool mirror = false,
    bool animated = false,
  }) async {
    if (!mounted) return;
    external = true;
    final selected = (video && !story) || animated || file == null || layout
        ? _Lens.original
        : lens;
    final closed = _release();
    setState(() {});
    await closed;
    if (!mounted) return;
    final result = await context.go<Object>(
      _StoryEditor(
        file: file,
        kind: video ? 'video' : 'image',
        mode: mode,
        lens: selected,
        picker: picker,
        mirror: mirror,
        animated: animated,
      ),
    );
    if (!mounted) return;
    if (result != null) {
      if (picker) {
        final output = result as File;
        _captures.remove(output.path);
        context.back(output);
      } else {
        context.back(story);
      }
      return;
    }
    external = false;
    if (shots.length == layoutCount) shots.removeLast();
    await _open();
  }

  Future<void> _gallery() async {
    if (locked || external) return;
    external = true;
    _release();
    setState(() {});
    final source = ImagePicker();
    final picked = await context.attempt(() {
      if (movieOnly) return source.pickVideo(source: ImageSource.gallery);
      if (layout || stillOnly) {
        return source.pickImage(
          source: ImageSource.gallery,
          maxWidth: 2560,
          imageQuality: 92,
        );
      }
      return source.pickMedia(maxWidth: 2560, imageQuality: 92);
    });
    if (!mounted) return;
    external = false;
    if (picked == null) {
      await _open();
      return;
    }
    final file = File(picked.path);
    final ext = file.path.toLowerCase().split('.').last;
    final video =
        movieOnly ||
        picked.mimeType?.startsWith('video/') == true ||
        const ['mp4', 'mov', 'm4v', 'webm', '3gp'].contains(ext);
    if (layout) {
      await _fill(file);
      if (mounted && !external && controller == null) await _open();
    } else {
      await _edit(file, video: video, animated: ext == 'gif');
    }
  }

  Future<void> _fill(File file) async {
    var error = false;
    await precacheImage(
      FileImage(file),
      context,
      onError: (_, _) => error = true,
    );
    if (!mounted) return;
    if (error) {
      context.notice('无法打开这张图片');
      return;
    }
    setState(() => shots.add(file));
    if (shots.length == layoutCount) {
      final collage = await context.attempt(() => _exportStory(layoutKey));
      if (!mounted) return;
      if (collage != null) {
        await _edit(_own(collage));
      } else {
        setState(() => shots.removeLast());
      }
    }
  }

  Future<void> _capture({bool hold = false, bool afterGrant = false}) async {
    if (recording || starting) {
      await _stop();
      return;
    }
    if (locked) return;
    if (!canShoot) {
      if (!opening) _open();
      return;
    }
    final camera = controller!;
    final stamp = serial;
    released = false;
    if (delay > 0 && !hold && !afterGrant) {
      setState(() => remaining = delay);
      while (remaining > 0) {
        await Future<void>.delayed(const Duration(seconds: 1));
        if (!mounted || stamp != serial || remaining == 0) return;
        setState(() => remaining--);
      }
    }
    final video =
        !stillOnly &&
        !bounce &&
        !layout &&
        (hold || movieOnly || tool == _CaptureTool.handsFree);
    if (video) {
      if (!audioEnabled) {
        final originalMode = mode, originalTool = tool;
        final status = await Permission.microphone.request();
        if (!mounted || stamp != serial) return;
        if (status.isGranted) {
          await _open();
          if (!mounted ||
              !active ||
              !canShoot ||
              mode != originalMode ||
              tool != originalTool ||
              !audioEnabled ||
              ModalRoute.of(context)?.isCurrent != true) {
            return;
          }
          if (hold) {
            context.notice('麦克风已开启，长按开始录像');
          } else {
            await _capture(afterGrant: true);
          }
        } else {
          final open = await context.confirm(
            '需要麦克风权限',
            detail: '允许使用麦克风后即可录制有声视频。',
            action: '打开设置',
          );
          if (open && mounted) await openAppSettings();
        }
        return;
      }
      setState(() => starting = true);
      try {
        await camera.startVideoRecording();
        if (!mounted || serial != stamp) return;
        setState(() {
          starting = false;
          recording = true;
        });
        if (released) {
          await _stop();
          return;
        }
        final clock = Stopwatch()..start();
        ticker = Timer.periodic(const Duration(milliseconds: 80), (_) {
          if (!mounted || stamp != serial) return;
          setState(() => seconds = clock.elapsedMilliseconds / 1000);
          if (seconds >= 30) _stop();
        });
      } catch (_) {
        if (mounted && serial == stamp) {
          setState(() => starting = false);
          context.notice('视频录制失败，请检查相机和麦克风权限');
        }
      }
      return;
    }
    setState(() => busy = true);
    try {
      if (bounce) {
        final gif = _own(await _bounce(camera));
        if (mounted && stamp == serial) await _edit(gif, animated: true);
      } else {
        final pic = await camera.takePicture();
        if (!mounted || stamp != serial) return;
        final file = _own(File(pic.path));
        if (layout) {
          await _fill(file);
        } else {
          await _edit(file, mirror: facing == CameraLensDirection.front);
        }
      }
    } catch (e) {
      if (mounted && stamp == serial) {
        context.notice(e is ClientError ? e.message : '拍摄失败，请重试');
      }
    } finally {
      if (mounted && stamp == serial) setState(() => busy = false);
    }
  }

  Future<void> _stop() async {
    if (starting) {
      released = true;
      return;
    }
    if (!recording || busy || controller == null) return;
    final stamp = serial;
    ticker?.cancel();
    setState(() {
      recording = false;
      busy = true;
    });
    try {
      final clip = await controller!.stopVideoRecording();
      final file = _own(File(clip.path));
      if (mounted && stamp == serial) await _edit(file, video: true);
    } catch (_) {
      if (mounted && stamp == serial) context.notice('录制时间太短，请重试');
    } finally {
      if (mounted && stamp == serial) setState(() => busy = false);
    }
  }

  void _changeMode(String value) {
    if (locked || picker || value == mode || shots.isNotEmpty) return;
    setState(() {
      mode = value;
      _resetTool();
    });
  }

  void _resetTool() {
    expanded = false;
    tool = _CaptureTool.normal;
    shots.clear();
    lens = _Lens.original;
  }

  void _selectTool(_CaptureTool choice) {
    if (locked) return;
    setState(() {
      final chosen = choice == tool ? _CaptureTool.normal : choice;
      _resetTool();
      tool = chosen;
    });
  }

  Future<void> _settings() async {
    await context.sheet<void>(
      StatefulBuilder(
        builder: (ctx, update) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '相机设置',
                style: TextStyle(
                  color: ctx.ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(CI.timer, color: ctx.ink),
                  const SizedBox(width: 9),
                  const Expanded(child: Text('倒计时')),
                  CupertinoSlidingSegmentedControl<int>(
                    groupValue: delay,
                    children: const {
                      0: Text('关闭'),
                      3: Text('3 秒'),
                      10: Text('10 秒'),
                    },
                    onValueChanged: (v) {
                      if (v != null && mounted) {
                        setState(() => delay = v);
                        update(() {});
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.grid_on_outlined, color: ctx.ink),
                  const SizedBox(width: 9),
                  const Expanded(child: Text('显示网格')),
                  CupertinoSwitch(
                    value: grid,
                    onChanged: (v) {
                      setState(() => grid = v);
                      update(() {});
                    },
                  ),
                ],
              ),
              const SizedBox(height: 9),
              TextButton(onPressed: () => ctx.back(), child: const Text('完成')),
            ],
          ),
        ),
      ),
    );
  }

  void _close() {
    if (recording || starting) {
      _stop();
      return;
    }
    if (remaining > 0) {
      setState(() => remaining = 0);
      return;
    }
    if (tool != _CaptureTool.normal && !busy) {
      if (shots.isNotEmpty) {
        setState(() => shots.removeLast());
      } else {
        setState(_resetTool);
      }
    } else {
      context.back();
    }
  }

  Widget _live([_Lens? sample]) {
    if (!canShoot) {
      if (opening || external) {
        return const Center(child: CupertinoActivityIndicator(color: white));
      }
      return Align(
        alignment: const Alignment(0, -.58),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              error,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(onPressed: _open, child: const Text('重试')),
                if (error.contains('权限'))
                  TextButton(
                    onPressed: openAppSettings,
                    child: const Text('打开设置'),
                  ),
              ],
            ),
          ],
        ),
      );
    }
    final camera = controller!;
    final size = camera.value.previewSize!;
    return (sample ?? lens).wrap(
      ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: size.height,
            height: size.width,
            child: CameraPreview(camera),
          ),
        ),
      ),
    );
  }

  Widget _layout() {
    final columns = layoutCount == 4 ? 2 : 1;
    final rows = layoutCount ~/ columns;
    Widget cell(int n) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: n < shots.length
            ? Image.file(shots[n], fit: BoxFit.cover, gaplessPlayback: true)
            : n == shots.length
            ? _live()
            : const ColoredBox(color: Color(0xff222224)),
      ),
    );
    return RepaintBoundary(
      key: layoutKey,
      child: ColoredBox(
        color: white,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < rows; i++)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (int j = 0; j < columns; j++) cell(i * columns + j),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _option(
    IconData icon,
    String label,
    VoidCallback onTap, {
    String? glyph,
  }) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: SizedBox(
      height: 44,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 43,
            child: Center(
              child: glyph != null
                  ? Text(
                      glyph,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w600,
                        color: white,
                        shadows: _cameraShadows,
                      ),
                    )
                  : Icon(icon, size: 24, color: white, shadows: _cameraShadows),
            ),
          ),
          if (label.isNotEmpty)
            Text(
              label,
              style: const TextStyle(
                color: white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                shadows: _cameraShadows,
              ),
            ),
        ],
      ),
    ),
  );
  Widget _tools() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (layout) ...[
        _option(CI.square_grid_2x2, '${shots.length + 1}/$layoutCount', () {
          if (shots.isEmpty) {
            setState(
              () => layoutCount = switch (layoutCount) {
                4 => 2,
                2 => 3,
                _ => 4,
              },
            );
          }
        }),
        if (shots.isNotEmpty)
          _option(
            CI.arrow_uturn_left,
            '重拍上一格',
            () => setState(() => shots.removeLast()),
          )
        else
          _option(
            Icons.dashboard_customize_outlined,
            '切换布局',
            () => setState(
              () => layoutCount = switch (layoutCount) {
                4 => 2,
                2 => 3,
                _ => 4,
              },
            ),
          ),
        _option(CI.xmark, '退出拼图', () => setState(_resetTool)),
      ] else if (tool != _CaptureTool.normal) ...[
        _option(
          bounce ? Icons.all_inclusive_rounded : CI.hand_raised,
          bounce ? 'Boomerang' : '免提录制',
          () => setState(_resetTool),
        ),
        _option(CI.xmark, '退出', () => setState(_resetTool)),
      ] else ...[
        if (!movieOnly)
          _option(CI.textformat, 'Create', () => _edit(null), glyph: 'Aa'),
        if (!movieOnly)
          _option(
            Icons.all_inclusive_rounded,
            'Boomerang',
            () => _selectTool(_CaptureTool.boomerang),
          ),
        if (!movieOnly)
          _option(
            CI.square_grid_2x2,
            'Layout',
            () => _selectTool(_CaptureTool.layout),
          ),
        if (expanded || movieOnly) ...[
          if (!stillOnly)
            _option(
              CI.hand_raised,
              '免提录制',
              () => _selectTool(_CaptureTool.handsFree),
            ),
          _option(
            CI.timer,
            delay == 0 ? '倒计时' : '$delay 秒',
            () => setState(
              () => delay = switch (delay) {
                0 => 3,
                3 => 10,
                _ => 0,
              },
            ),
          ),
          _option(
            Icons.grid_on_outlined,
            grid ? '隐藏网格' : '网格',
            () => setState(() => grid = !grid),
          ),
        ],
        if (!movieOnly)
          _option(
            expanded ? CI.chevron_up : CI.chevron_down,
            '',
            () => setState(() => expanded = !expanded),
          ),
      ],
    ],
  );

  void _slideLens(int distance) {
    setState(
      () => lens = _Lens.values[(lens.index + distance) % _Lens.values.length],
    );
  }

  Widget _shutter() {
    final filming = recording || starting;
    return Semantics(
      label: filming
          ? '停止录制'
          : movieOnly
          ? '开始录制'
          : bounce
          ? '拍摄回旋短片'
          : '快门',
      button: true,
      child: GestureDetector(
        key: const ValueKey('story-shutter'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _capture(),
        onLongPressStart: !stillOnly && !layout && !bounce
            ? (_) => _capture(hold: true)
            : null,
        onLongPressEnd: !stillOnly && !layout && !bounce
            ? (_) => _stop()
            : null,
        child: SizedBox.square(
          dimension: 76,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: white, width: 3.4),
                  ),
                ),
              ),
              if (filming)
                Positioned.fill(
                  child: CircularProgressIndicator(
                    value: seconds / 30,
                    color: const Color(0xFFFF425B),
                    strokeWidth: 4,
                  ),
                ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                height: filming ? 31 : 63,
                width: filming ? 31 : 63,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(filming ? 7 : 40),
                  color: filming ? const Color(0xFFFF425B) : lens.color,
                ),
                child: busy
                    ? const CupertinoActivityIndicator(color: Colors.black)
                    : bounce
                    ? const Icon(
                        Icons.all_inclusive_rounded,
                        size: 34,
                        color: Colors.black,
                      )
                    : layout
                    ? const Icon(
                        CI.square_grid_2x2,
                        size: 26,
                        color: Colors.black,
                      )
                    : movieOnly && !filming
                    ? const Icon(
                        Icons.videocam_rounded,
                        color: Colors.black,
                        size: 29,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _effect(int offset) {
    final item = _Lens.values[(lens.index + offset) % _Lens.values.length];
    final near = offset.abs() == 1;
    return Expanded(
      child: Center(
        child: Semantics(
          button: true,
          label: item.label,
          child: GestureDetector(
            onTap: () => _slideLens(offset),
            behavior: HitTestBehavior.opaque,
            child: SizedBox.square(
              dimension: 54,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: near ? 45 : 34,
                  height: near ? 45 : 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xBC25252A),
                    border: Border.all(color: Colors.white70, width: 1.3),
                  ),
                  child: ClipOval(
                    child: canShoot
                        ? _live(item)
                        : ColoredBox(color: item.color.withValues(alpha: .4)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _effects() => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onHorizontalDragEnd: effects && !locked
        ? (d) => _slideLens((d.primaryVelocity ?? 0) < 0 ? 1 : -1)
        : null,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (effects && !locked) ...[
          _effect(-2),
          _effect(-1),
        ] else
          const Spacer(flex: 2),
        KeyedSubtree(key: const ValueKey('capture-gesture'), child: _shutter()),
        if (effects && !locked) ...[
          _effect(1),
          _effect(2),
        ] else
          const Spacer(flex: 2),
      ],
    ),
  );

  Widget _footer() {
    final choices = ['POST', 'STORY', 'REEL'];
    final multiple = !picker && context.api.can('social.dynamic.publish');
    return SizedBox(
      height: 65,
      child: Row(
        children: [
          const SizedBox(width: 6),
          Semantics(
            label: '从相册选择',
            button: true,
            child: GestureDetector(
              onTap: locked ? null : _gallery,
              behavior: HitTestBehavior.opaque,
              child: SizedBox.square(
                dimension: 48,
                child: Center(
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: white, width: 1.6),
                      color: Colors.white12,
                    ),
                    child: const Icon(CI.photo, size: 19, color: white),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragEnd: multiple
                  ? (d) {
                      final step = (d.primaryVelocity ?? 0) > 0 ? -1 : 1;
                      _changeMode(
                        choices[(choices.indexOf(mode) + step).clamp(0, 2)],
                      );
                    }
                  : null,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final value
                      in multiple
                          ? choices
                          : [
                              picker
                                  ? movieOnly
                                        ? '视频'
                                        : '拍照'
                                  : 'STORY',
                            ])
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: multiple ? () => _changeMode(value) : null,
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 160),
                            style: TextStyle(
                              color: !multiple || mode == value
                                  ? white
                                  : Colors.white60,
                              fontSize: 13,
                              letterSpacing: 0,
                              fontWeight: mode == value
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(value, maxLines: 1),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          _cameraButton(
            CI.arrow_2_circlepath,
            '切换摄像头',
            locked ? null : _flip,
            disc: true,
            size: 24,
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _viewfinder(BuildContext context, BoxConstraints box) {
    final compact = box.maxHeight < 480;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: const Color(0xFF0D0D0D),
            child: layout ? _layout() : _live(),
          ),
          if (grid && !layout) const _StoryGrid(),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: _flip,
            onTapUp: (d) => _focus(d.localPosition, box.biggest),
            onScaleStart: (_) => baseZoom = zoom,
            onScaleUpdate: _zoom,
          ),
          if (focus != null)
            Positioned(
              left: focus!.dx - 30,
              top: focus!.dy - 30,
              child: IgnorePointer(
                child: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: Colors.amberAccent),
                  ),
                ),
              ),
            ),
          if (!locked) ...[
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
                      Colors.black45,
                    ],
                    stops: [0, .18, .76, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 4,
              left: 4,
              right: 4,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _cameraButton(CI.xmark, '关闭相机', _close, size: 23, disc: true),
                  _cameraButton(
                    flash ? CI.bolt_fill : CI.bolt_slash_fill,
                    flash ? '关闭闪光灯' : '开启闪光灯',
                    canShoot ? _flash : null,
                    disc: true,
                    color: flash ? Colors.amberAccent : white,
                    size: 22,
                  ),
                  _cameraButton(
                    Icons.settings_outlined,
                    '相机设置',
                    _settings,
                    disc: true,
                    size: 25,
                  ),
                ],
              ),
            ),
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(-1, .04),
                    radius: .66,
                    colors: [
                      Color(0x99000000),
                      Color(0x66000000),
                      Colors.transparent,
                    ],
                    stops: [0, .36, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 53,
              bottom: compact ? 88 : 112,
              left: 6,
              child: Align(
                alignment: const Alignment(-1, .15),
                child: SingleChildScrollView(child: _tools()),
              ),
            ),
          ],
          if (remaining > 0)
            Center(
              child: Text(
                '$remaining',
                style: const TextStyle(
                  fontSize: 80,
                  fontWeight: FontWeight.w700,
                  color: white,
                  shadows: _cameraShadows,
                ),
              ),
            ),
          if (recording)
            Positioned(
              top: 23,
              left: 0,
              right: 0,
              child: Align(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    '00:${seconds.toInt().toString().padLeft(2, '0')}',
                    style: const TextStyle(
                      color: white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      shadows: _cameraShadows,
                    ),
                  ),
                ),
              ),
            ),
          if ((lens != _Lens.original || zoom != 1 || delay != 0) && !locked)
            Positioned(
              left: 0,
              right: 0,
              bottom: compact ? 85 : 108,
              child: Center(
                child: Text(
                  [
                    if (lens != _Lens.original) lens.label,
                    if (zoom != 1) '${zoom.toStringAsFixed(1)}×',
                    if (delay > 0) '$delay 秒',
                  ].join(' · '),
                  style: const TextStyle(
                    color: white,
                    fontSize: 13,
                    shadows: _cameraShadows,
                  ),
                ),
              ),
            ),
          Positioned(
            key: const ValueKey('capture-row'),
            left: 0,
            right: 0,
            bottom: compact ? 6 : 22,
            child: _effects(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: tool == _CaptureTool.normal && !locked,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Column(
              children: [
                Expanded(child: LayoutBuilder(builder: _viewfinder)),
                _footer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _cameraShadows = [
  Shadow(color: Colors.black54, blurRadius: 5, offset: Offset(0, 1)),
];

class _StoryGrid extends StatelessWidget {
  const _StoryGrid();
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      fit: StackFit.expand,
      children: [
        for (final x in [-1 / 3, 1 / 3]) ...[
          Align(
            alignment: Alignment(x, 0),
            child: const VerticalDivider(
              width: 1,
              thickness: .6,
              color: Colors.white60,
            ),
          ),
          Align(
            alignment: Alignment(0, x),
            child: const Divider(
              height: 1,
              thickness: .6,
              color: Colors.white60,
            ),
          ),
        ],
      ],
    ),
  );
}
