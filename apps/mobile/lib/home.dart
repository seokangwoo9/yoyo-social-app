part of 'main.dart';

enum _Tab { messages, contacts, space }

const _labels = {_Tab.messages: '消息', _Tab.contacts: '联系人', _Tab.space: '空间'};

Future<void> changeStatus(BuildContext context) async {
  final api = context.api;
  final status = await context.sheet<String>(
    Padding(
      padding: const EdgeInsets.fromLTRB(18, 9, 18, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 35,
            height: 4,
            decoration: BoxDecoration(
              color: context.line,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            '切换在线状态',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 18),
          Flexible(
            child: GridView.count(
              shrinkWrap: true,
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.2,
              children: [
                for (final s in api.options('status').map((e) => e.s('title')))
                  Tap(
                    color: api.me.s('status') == s
                        ? blue.withValues(alpha: .1)
                        : context.field,
                    radius: 12,
                    onTap: () => context.back(s),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: statusColor(s),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            s,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              color: api.me.s('status') == s
                                  ? blue
                                  : context.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          LinkText('取消', () => context.back(), color: context.sub),
        ],
      ),
    ),
  );
  if (status != null && context.mounted) {
    await context.submit('profile', {'status': status});
  }
}

class YoyoHome extends StatefulWidget {
  const YoyoHome({super.key});
  @override
  State<YoyoHome> createState() => _YoyoHomeState();
}

class _YoyoHomeState extends State<YoyoHome>
    with SingleTickerProviderStateMixin {
  _Tab tab = _Tab.messages;
  final scaffold = GlobalKey<ScaffoldState>(),
      messagesKey = GlobalKey<_InboxState>(),
      spaceKey = GlobalKey<_DynamicTabState>();
  late final AnimationController _tray;
  bool? _startedOpen;
  void _showTray(bool open) {
    _startedOpen = null;
    _tray.animateTo(open ? 1 : 0, curve: Curves.easeOutCubic);
  }

  double _pullTray(double delta) {
    // A second pull on the fully open tray belongs to pull-to-refresh.
    if (_startedOpen == null &&
        ((_tray.value == 1 && delta > 0) || (_tray.value == 0 && delta < 0))) {
      return delta;
    }
    _startedOpen ??= _tray.value >= .5;
    final height = StoryRail.heightOf(context);
    final next = _tray.value * height + delta;
    _tray.value = next / height;
    return next < 0 ? next : 0;
  }

  void _settleTray(double speed) {
    if (_startedOpen == null) return;
    final keepOpen = _startedOpen! ? _tray.isCompleted : _tray.value >= .3;
    _showTray(speed.abs() > 170 ? speed > 0 : keepOpen);
  }

  Future<void> _newStory() async {
    final sent = await context.go<bool>(const StoryCameraPage(), modal: true);
    if (sent == true && mounted) _showTray(true);
  }

  String network = '';
  DateTime? lastTap;
  StreamSubscription<List<ConnectivityResult>>? subscription;
  @override
  void initState() {
    super.initState();
    _tray = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 230),
    );
    subscription = Connectivity().onConnectivityChanged.listen((event) {
      if (!mounted) return;
      final state = event.contains(ConnectivityResult.wifi)
          ? ' · WiFi'
          : event.contains(ConnectivityResult.mobile)
          ? ' · 移动网络'
          : '';
      if (state != network) setState(() => network = state);
      if (!event.contains(ConnectivityResult.none) && context.api.offline) {
        context.api.refresh();
      }
    }, onError: (_) {});
  }

  @override
  void dispose() {
    subscription?.cancel();
    _tray.dispose();
    super.dispose();
  }

  Future<void> plus(BuildContext context) async {
    final items = [
      (CI.person_2, '创建群聊'),
      (CI.person_badge_plus, '加好友/群'),
      (CI.viewfinder, '扫一扫'),
      (CI.qrcode, '我的二维码'),
      (CI.folder, '我的文件'),
      if (_mayCreateStory(context.api)) (CI.camera, '发限时动态'),
    ];
    final chosen = await showGeneralDialog<int>(
      context: context,
      barrierLabel: '关闭菜单',
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: .16),
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (ctx, _, _) => SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.only(top: 50, right: 10),
            child: Material(
              color: context.paper,
              borderRadius: BorderRadius.circular(13),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: 168,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int i = 0; i < items.length; i++)
                      Cell(
                        items[i].$2,
                        icon: items[i].$1,
                        onTap: () => ctx.back(i),
                        height: 47,
                        arrow: false,
                        titleStyle: TextStyle(
                          color: context.ink,
                          fontSize: 15.5,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (ctx, anim, _, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          alignment: Alignment.topRight,
          scale: Tween(
            begin: .88,
            end: 1.0,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOut)),
          child: child,
        ),
      ),
    );
    if (chosen == null || !context.mounted) return;
    switch (chosen) {
      case 0:
        await context.go(const CreateGroupPage());
        break;
      case 1:
        await context.go(const AddPage());
        break;
      case 2:
        await context.go(const ScanPage());
        break;
      case 3:
        await context.go(CodePage(context.api.me));
        break;
      case 4:
        await context.go(const FilesPage());
        break;
      case 5:
        await _newStory();
    }
  }

  void switchTab(_Tab next) {
    final now = DateTime.now();
    if (tab == next && tab == _Tab.messages) {
      if (lastTap != null && now.difference(lastTap!).inMilliseconds < 400) {
        messagesKey.currentState?.nextUnread();
      } else {
        messagesKey.currentState?.toTop();
      }
    }
    lastTap = now;
    if (next != _Tab.messages) {
      _tray.reset();
      _startedOpen = null;
    }
    setState(() => tab = next);
  }

  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final order = (api.config['tabs'] as List? ?? []).whereType<String>();
    final configured = order
        .map((name) {
          if (name == 'rooms' || name == 'feed' || name == 'space') {
            return _Tab.space;
          }
          return _Tab.values.where((t) => t.name == name).firstOrNull;
        })
        .whereType<_Tab>()
        .toSet();
    final tabs = configured.length == _Tab.values.length
        ? configured.toList()
        : _Tab.values;
    final dark = context.dark;
    final allowStories =
        tab == _Tab.messages &&
        api.can('social.stories.view') &&
        (_mayCreateStory(api) || api.stories.isNotEmpty);
    final skin = api.dress(api.settings.n('appearance'));
    final top = skin?.surface(context) ?? context.sky;
    final content = IndexedStack(
      index: tab.index,
      children: [
        _Inbox(
          key: messagesKey,
          pullTray: allowStories ? _pullTray : null,
          settleTray: _settleTray,
        ),
        const ContactsTab(),
        DynamicTab(key: spaceKey),
      ],
    );
    return Scaffold(
      key: scaffold,
      drawer: const ProfileDrawer(),
      drawerEdgeDragWidth: 48,
      drawerScrimColor: Colors.black38,
      backgroundColor: top,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (skin != null)
            AnimatedBuilder(
              animation: _tray,
              builder: (context, banner) => Positioned(
                top: 0,
                left: 0,
                right: 0,
                height:
                    MediaQuery.paddingOf(context).top +
                    78 +
                    (allowStories
                        ? StoryRail.heightOf(context) * _tray.value
                        : 0),
                child: banner!,
              ),
              child: _ThemeBanner(skin),
            ),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                GestureDetector(
                  key: const ValueKey('messages-theme'),
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onVerticalDragUpdate: allowStories
                      ? (d) => _pullTray(d.delta.dy)
                      : null,
                  onVerticalDragEnd: allowStories
                      ? (d) => _settleTray(d.primaryVelocity ?? 0)
                      : null,
                  onVerticalDragCancel: allowStories
                      ? () => _settleTray(0)
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 3, 7, 6),
                    child: SizedBox(
                      height: 50,
                      child: Row(
                        children: [
                          Tap(
                            key: const ValueKey('profile-avatar'),
                            label: tab == _Tab.space ? '打开我的空间' : '打开个人侧栏',
                            onTap: () => tab == _Tab.space
                                ? context.go(FeedPage(person: api.me))
                                : scaffold.currentState!.openDrawer(),
                            onLongPress: () => changeStatus(context),
                            // The inbox header is a utility account switcher.
                            // Keep it as the plain avatar so the frame remains
                            // reserved for profile and conversation contexts.
                            child: Face(api.me, size: 38, frame: false),
                          ),
                          const SizedBox(width: 9),
                          if (tab == _Tab.messages) ...[
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Tap(
                                  onTap: () => changeStatus(context),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          api.me.s('displayName'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: context.ink,
                                            fontSize: 17,
                                            height: 1.25,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 9,
                                            height: 9,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: api.offline
                                                  ? faint
                                                  : statusColor(
                                                      api.me.s('status'),
                                                    ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              api.offline
                                                  ? '未连接'
                                                  : '${api.me.s('status', '在线')}$network',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: context.ink.withValues(
                                                  alpha: .72,
                                                ),
                                                height: 1.1,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 1),
                                          Icon(
                                            CI.chevron_right,
                                            size: 10,
                                            color: context.sub,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ] else if (tab == _Tab.space)
                            Expanded(
                              child: Center(
                                child: Text(
                                  '空间',
                                  style: TextStyle(
                                    fontSize: 19.5,
                                    fontWeight: FontWeight.w600,
                                    color: context.ink,
                                  ),
                                ),
                              ),
                            )
                          else
                            Expanded(
                              child: Text(
                                _labels[tab]!,
                                style: TextStyle(
                                  fontSize: 19.5,
                                  fontWeight: FontWeight.w600,
                                  color: context.ink,
                                ),
                              ),
                            ),
                          if (allowStories)
                            AnimatedBuilder(
                              animation: _tray,
                              builder: (context, _) => Tap(
                                key: const ValueKey('toggle-stories'),
                                label: _tray.value >= .5 ? '收起限时动态' : '展开限时动态',
                                onTap: () => _showTray(_tray.value < .5),
                                child: SizedBox(
                                  height: 44,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_unreadStory(api.stories))
                                        const Padding(
                                          padding: EdgeInsets.only(right: 5),
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              gradient: _storyRing,
                                              shape: BoxShape.circle,
                                            ),
                                            child: SizedBox.square(
                                              dimension: 8,
                                            ),
                                          ),
                                        ),
                                      Text(
                                        '限时动态',
                                        style: TextStyle(
                                          color: context.ink,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      RotationTransition(
                                        turns: Tween<double>(
                                          begin: 0,
                                          end: .5,
                                        ).animate(_tray),
                                        child: Icon(
                                          CI.chevron_down,
                                          color: context.ink,
                                          size: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (tab == _Tab.messages)
                            Tool(CI.add, '添加', () => plus(context), size: 29),
                          if (tab == _Tab.contacts)
                            Tool(
                              CI.person_badge_plus,
                              '添加好友或群',
                              () => context.go(const AddPage()),
                              size: 24,
                            ),
                          if (tab == _Tab.space) ...[
                            Tool(CI.pencil_outline, '发说说', () async {
                              if (await publish(context)) {
                                await spaceKey.currentState?.reload();
                              }
                            }, size: 23),
                            Tool(
                              CI.person_crop_circle,
                              '我的空间',
                              () => context.go(FeedPage(person: api.me)),
                              size: 24,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (allowStories)
                  SizeTransition(
                    sizeFactor: _tray,
                    axisAlignment: -1,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      dragStartBehavior: DragStartBehavior.down,
                      onVerticalDragUpdate: (d) => _pullTray(d.delta.dy),
                      onVerticalDragEnd: (d) =>
                          _settleTray(d.primaryVelocity ?? 0),
                      onVerticalDragCancel: () => _settleTray(0),
                      child: StoryRail(
                        stories: api.stories,
                        onCreate: _newStory,
                      ),
                    ),
                  ),
                Expanded(
                  child: ClipRRect(
                    key: const ValueKey('inbox-panel'),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(16),
                    ),
                    child: ColoredBox(
                      color: context.paper,
                      child: Column(
                        children: [
                          if (api.offline)
                            Tap(
                              onTap: api.refresh,
                              color: dark
                                  ? const Color(0xFF472B2E)
                                  : const Color(0xFFFFF1F1),
                              padding: const EdgeInsets.all(10),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    CI.exclamationmark_circle,
                                    color: red,
                                    size: 16,
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    '网络连接不可用，轻点重试',
                                    style: TextStyle(color: red, fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          Expanded(child: content),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: context.paper,
          border: Border(top: BorderSide(width: .5, color: context.line)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                for (final t in tabs)
                  Expanded(
                    child: _NavButton(
                      t,
                      selected: t == tab,
                      onTap: () => switchTab(t),
                      count: switch (t) {
                        _Tab.messages => api.unread,
                        _Tab.contacts =>
                          api.requests.length + api.groupRequests.length,
                        _Tab.space =>
                          api.data
                              .list('events')
                              .where((e) => !e.yes('seen'))
                              .length,
                      },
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

class _NavButton extends StatelessWidget {
  const _NavButton(
    this.tab, {
    required this.selected,
    required this.onTap,
    required this.count,
  });
  final _Tab tab;
  final bool selected;
  final VoidCallback onTap;
  final int count;
  @override
  Widget build(BuildContext context) {
    final skin = context.api.dress(context.api.settings.n('appearance'));
    final color = selected ? skin?.active(context) ?? blue : context.ink;
    return Semantics(
      selected: selected,
      button: true,
      label: count > 0 ? '${_labels[tab]}，$count 条未读' : _labels[tab],
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    child: CustomPaint(
                      size: const Size(27, 27),
                      painter: _TabPainter(tab, color, selected, context.paper),
                    ),
                  ),
                  if (count > 0)
                    Positioned(
                      left: 33,
                      top: -1,
                      child: tab == _Tab.messages
                          ? _DragBadge(
                              count,
                              () => context.submit('inbox/read'),
                            )
                          : Dot(count, onlyDot: tab == _Tab.space),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                _labels[tab]!,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  height: 1.1,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabPainter extends CustomPainter {
  const _TabPainter(this.tab, this.color, this.fill, this.paper);
  final _Tab tab;
  final Color color, paper;
  final bool fill;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 28, size.height / 28);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.95;
    final solid = Paint()..color = color;
    void shape(Path path) {
      if (fill) canvas.drawPath(path, solid);
      canvas.drawPath(path, p);
    }

    switch (tab) {
      case _Tab.messages:
        shape(
          Path()
            ..moveTo(3.2, 12.4)
            ..cubicTo(3.2, 6.9, 7.8, 3, 14, 3)
            ..cubicTo(20.3, 3, 24.8, 7.1, 24.8, 12.5)
            ..cubicTo(24.8, 18, 20.2, 22, 14.7, 22)
            ..lineTo(11.9, 22)
            ..quadraticBezierTo(10.3, 23.7, 7.3, 24.2)
            ..quadraticBezierTo(6.6, 24.3, 6.9, 23.6)
            ..lineTo(7.7, 20.1)
            ..quadraticBezierTo(3.2, 17.4, 3.2, 12.4)
            ..close(),
        );
        final inside = Paint()..color = fill ? paper : color;
        for (final x in [9.5, 14.0, 18.5]) {
          canvas.drawCircle(Offset(x, 12.5), 1.2, inside);
        }
        break;
      case _Tab.contacts:
        shape(
          Path()..addOval(
            Rect.fromCircle(center: const Offset(14, 8.4), radius: 5.25),
          ),
        );
        shape(
          Path()
            ..moveTo(4, 22.9)
            ..cubicTo(4, 13.2, 24, 13.2, 24, 22.9)
            ..quadraticBezierTo(24, 24.5, 21.8, 24.5)
            ..lineTo(6.2, 24.5)
            ..quadraticBezierTo(4, 24.5, 4, 22.9)
            ..close(),
        );
        break;
      case _Tab.space:
        final rect = Rect.fromCircle(
          center: const Offset(14, 14.5),
          radius: 10.3,
        );
        if (fill) {
          canvas.drawCircle(const Offset(14, 14.5), 10.8, solid);
          canvas.drawCircle(
            const Offset(21.3, 7.2),
            5.5,
            Paint()..color = paper,
          );
        } else {
          canvas.drawArc(rect, -.27, 5.24, false, p);
        }
        canvas.drawCircle(const Offset(21.4, 7.0), 3.35, solid);
        break;
    }
  }

  @override
  bool shouldRepaint(_TabPainter old) =>
      old.tab != tab ||
      old.color != color ||
      old.fill != fill ||
      old.paper != paper;
}

// Route the drag through the list's own scroll position so horizontal actions
// and the usual fling/refresh physics keep the same gesture recognizers.
class _InboxScroll extends ScrollController {
  _InboxScroll(this.pull, this.settle);
  final double Function(double) pull;
  final ValueChanged<double> settle;
  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _InboxPosition(
    this,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

class _InboxPosition extends ScrollPositionWithSingleContext {
  _InboxPosition(
    this.inbox, {
    required super.physics,
    required super.context,
    super.oldPosition,
  });
  final _InboxScroll inbox;
  bool movedTray = false;
  bool usedList = false;
  @override
  void applyUserOffset(double delta) {
    if (pixels >= minScrollExtent) {
      // Consume the part above the first row only after the list reaches its top.
      if (delta > 0 && pixels > minScrollExtent) {
        if (delta <= pixels - minScrollExtent) {
          super.applyUserOffset(delta);
          return;
        }
        final toTop = pixels - minScrollExtent;
        super.applyUserOffset(toTop);
        delta -= toTop;
      }
      final rest = inbox.pull(delta);
      if (rest != delta) movedTray = true;
      if (rest == 0) return;
      delta = rest;
    }
    if (movedTray) usedList = true;
    super.applyUserOffset(delta);
  }

  @override
  void goBallistic(double velocity) {
    if (movedTray) {
      inbox.settle(-velocity);
      if (!usedList) velocity = 0;
      movedTray = usedList = false;
    }
    super.goBallistic(velocity);
  }
}

class _Inbox extends StatefulWidget {
  const _Inbox({super.key, required this.pullTray, required this.settleTray});
  final double Function(double)? pullTray;
  final ValueChanged<double> settleTray;
  @override
  State<_Inbox> createState() => _InboxState();
}

class _InboxState extends State<_Inbox> {
  late final scroll = _InboxScroll(
    (delta) => widget.pullTray?.call(delta) ?? delta,
    (speed) => widget.settleTray(speed),
  );
  final expanded = ValueNotifier<String?>(null);
  int current = -1;
  @override
  void dispose() {
    scroll.dispose();
    expanded.dispose();
    super.dispose();
  }

  List<Data> get items {
    final api = context.api;
    return api.conversations
        .where(
          (t) =>
              !t.yes('hidden') &&
              (t.n('seq') > 0 ||
                  api.drafts.containsKey(t.s('id')) ||
                  t.yes('pinned') ||
                  t.yes('marked')),
        )
        .toList();
  }

  void toTop() {
    if (scroll.hasClients) {
      scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 230),
        curve: Curves.easeOut,
      );
    }
  }

  void nextUnread() {
    final list = items;
    if (list.isEmpty || !scroll.hasClients) return;
    for (int i = 1; i <= list.length; i++) {
      final n = (current + i) % list.length;
      if (list[n].n('unread') > 0 && !list[n].yes('muted')) {
        current = n;
        scroll.animateTo(
          (52.0 + n * 72).clamp(0, scroll.position.maxScrollExtent),
          duration: const Duration(milliseconds: 270),
          curve: Curves.easeOut,
        );
        return;
      }
    }
    toTop();
  }

  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final rows = items;
    final groups = widget.pullTray == null
        ? <List<Data>>[]
        : _storyGroups(api.stories);
    final unreadByPeer = {
      for (var i = 0; i < groups.length; i++)
        if (_unreadStory(groups[i])) groups[i].first.item('person').s('id'): i,
    };
    return NotificationListener<ScrollStartNotification>(
      onNotification: (n) {
        expanded.value = null;
        return false;
      },
      child: RefreshIndicator.adaptive(
        onRefresh: api.refresh,
        child: ListView.builder(
          controller: scroll,
          dragStartBehavior: DragStartBehavior.down,
          padding: const EdgeInsets.only(bottom: 10),
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          itemCount: rows.isEmpty ? 2 : rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              final search = SearchBarButton(
                () => context.go(const SearchPage()),
              );
              if (widget.pullTray == null) return search;
              return Stack(
                alignment: Alignment.topCenter,
                children: [
                  search,
                  Positioned(
                    top: 3.5,
                    child: IgnorePointer(
                      child: Container(
                        height: 3,
                        width: 28,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          color: context.sub.withValues(alpha: .42),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }
            if (rows.isEmpty) {
              return Empty(
                '暂无消息',
                sub: '添加好友，或从联系人开始聊天',
                action: '加好友/群',
                onTap: () => context.go(const AddPage()),
              );
            }
            final row = rows[index - 1];
            final group = row.s('kind') == 'direct'
                ? unreadByPeer[row.s('peerId')]
                : null;
            return _SlideChat(
              row,
              expanded,
              key: ValueKey(row.s('id')),
              onStory: group == null
                  ? null
                  : () => context.go(
                      StoryViewerPage(groups: groups, initialGroup: group),
                      modal: true,
                    ),
            );
          },
        ),
      ),
    );
  }
}

class _SlideChat extends StatefulWidget {
  const _SlideChat(this.item, this.open, {super.key, this.onStory});
  final Data item;
  final ValueNotifier<String?> open;
  final VoidCallback? onStory;
  @override
  State<_SlideChat> createState() => _SlideChatState();
}

class _ConversationAvatar extends StatelessWidget {
  const _ConversationAvatar(
    this.avatar, {
    required this.isGroup,
    required this.background,
    this.onStory,
  });
  final Data avatar;
  final VoidCallback? onStory;
  final bool isGroup;
  final Color background;

  @override
  Widget build(BuildContext context) {
    if (!isGroup && onStory != null) {
      final outset = avatar.item('profile').n('frame') == 0 ? -4.0 : -6.0;
      return Semantics(
        label: '查看${nameOf(avatar)}的未读限时动态',
        button: true,
        child: GestureDetector(
          onTap: onStory,
          behavior: HitTestBehavior.opaque,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Face(avatar, size: 51),
              Positioned(
                top: outset,
                left: outset,
                right: outset,
                bottom: outset,
                child: const _StoryOutline(
                  unread: true,
                  key: ValueKey('unread-story-outline'),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final face = Face(avatar, size: 51);
    if (!isGroup) return face;
    return Semantics(
      label: '群聊头像',
      image: true,
      container: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          face,
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: blue,
                shape: BoxShape.circle,
                border: Border.all(color: background, width: 2),
              ),
              child: const Icon(CI.person_2_fill, color: white, size: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _SlideChatState extends State<_SlideChat>
    with SingleTickerProviderStateMixin {
  late final AnimationController slide;
  String get id => widget.item.s('id');
  late double width;
  @override
  void initState() {
    super.initState();
    slide = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
    );
    widget.open.addListener(follow);
  }

  void follow() {
    if (widget.open.value != id && slide.value > 0) slide.reverse();
  }

  @override
  void dispose() {
    widget.open.removeListener(follow);
    slide.dispose();
    super.dispose();
  }

  void close() {
    widget.open.value = null;
    slide.reverse();
  }

  Future<void> act(String action) async {
    close();
    final data = widget.item;
    final api = context.api;
    final path = 'chats/${urlPart(id)}/preferences';
    switch (action) {
      case '删除':
        if (!await context.confirm(
              '删除该会话？',
              detail: '保留聊天记录，收到新消息后会话会再次出现。',
              action: '删除',
              danger: true,
            ) ||
            !mounted) {
          return;
        }
        await api.saveDraft(id, '');
        if (mounted) {
          await context.submit(path, {'hide': true, 'pinned': false});
        }
        break;
      case '置顶':
      case '取消置顶':
        await context.submit(path, {'pinned': !data.yes('pinned')});
        break;
      case '标为已读':
      case '标为未读':
        await context.submit(path, {'marked': data.n('unread') == 0});
        break;
      case '免打扰':
      case '取消免打扰':
        await context.submit(path, {'muted': !data.yes('muted')});
        break;
      case '全部已读':
        await context.submit('inbox/read');
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.item, client = context.app;
    final read = data.n('unread') > 0 ? '标为已读' : '标为未读',
        pin = data.yes('pinned') ? '取消置顶' : '置顶',
        mute = data.yes('muted') ? '取消免打扰' : '免打扰';
    final draft = client.drafts[id] ?? '';
    final prefix = draft.isNotEmpty
        ? '[草稿] '
        : data.yes('mentioned')
        ? '[有人@我] '
        : '';
    final mutedChat = data.yes('muted') && !data.yes('mentioned');
    final background = data.yes('pinned') ? context.field : context.paper;
    final avatar =
        data.s('kind') == 'direct' && client.user(data.s('peerId')).isNotEmpty
        ? client.user(data.s('peerId'))
        : data;
    final size = MediaQuery.textScalerOf(context).scale(16);
    final height = 72.0 + (size - 18).clamp(0, 35) * 2.1;
    width = (MediaQuery.sizeOf(context).width * .64).clamp(180.0, 238.0);
    return ClipRect(
      child: GestureDetector(
        onHorizontalDragStart: (_) {
          widget.open.value = id;
        },
        onHorizontalDragUpdate: (d) => slide.value -= d.delta.dx / width,
        onHorizontalDragEnd: (d) {
          if (d.velocity.pixelsPerSecond.dx < -320 ||
              (slide.value > .36 && d.velocity.pixelsPerSecond.dx < 300)) {
            widget.open.value = id;
            slide.forward();
          } else {
            close();
          }
        },
        onHorizontalDragCancel: close,
        child: AnimatedBuilder(
          animation: slide,
          builder: (ctx, child) => SizedBox(
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (slide.value > 0)
                  Positioned(
                    right: -width * (1 - slide.value),
                    width: width,
                    top: 0,
                    bottom: 0,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final pair in [
                          (pin, const Color(0xFFA8AFBA)),
                          (read, blue),
                          ('删除', red),
                        ])
                          Expanded(
                            flex: pair.$1.length == 4 ? 4 : 3,
                            child: Tap(
                              onTap: () => act(pair.$1),
                              color: pair.$2,
                              child: Center(
                                child: Text(
                                  pair.$1,
                                  style: const TextStyle(
                                    color: white,
                                    fontSize: 14,
                                  ),
                                  maxLines: 1,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                Positioned.fill(
                  child: Transform.translate(
                    offset: Offset(-width * slide.value, 0),
                    child: child,
                  ),
                ),
              ],
            ),
          ),
          child: Tap(
            color: background,
            onTap: () {
              if (widget.open.value != null) {
                close();
              } else {
                openChat(context, data);
              }
            },
            onLongPress: () async {
              HapticFeedback.selectionClick();
              final choice = await context.choose(
                [read, pin, mute, '全部已读', '删除'],
                title: data.s('title'),
                destructive: {'删除'},
              );
              if (mounted && choice != null) await act(choice);
            },
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: Row(
              children: [
                _ConversationAvatar(
                  avatar,
                  isGroup: data.s('kind') == 'group',
                  background: background,
                  onStory: widget.onStory,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: officialName(
                              avatar,
                              label: data.s('title'),
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w500,
                                color: context.ink,
                                height: 1.26,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            shortTime(data.s('time')),
                            style: TextStyle(
                              color: context.sub,
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  if (prefix.isNotEmpty)
                                    TextSpan(
                                      text: prefix,
                                      style: const TextStyle(color: red),
                                    ),
                                  TextSpan(
                                    text: draft.isNotEmpty
                                        ? draft
                                        : data
                                              .s('preview')
                                              .replaceAll('\n', ' '),
                                  ),
                                ],
                              ),
                              style: TextStyle(
                                fontSize: 14,
                                color: context.sub,
                                height: 1.25,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 9),
                          if (data.n('unread') > 0)
                            _DragBadge(
                              data.n('unread'),
                              () => act('标为已读'),
                              gray: mutedChat,
                            )
                          else if (mutedChat)
                            const Icon(
                              CI.bell_slash_fill,
                              color: faint,
                              size: 14,
                            ),
                        ],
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
}

class _DragBadge extends StatefulWidget {
  const _DragBadge(this.count, this.onClear, {this.gray = false});
  final int count;
  final VoidCallback onClear;
  final bool gray;
  @override
  State<_DragBadge> createState() => _DragBadgeState();
}

class _DragBadgeState extends State<_DragBadge> {
  Offset origin = Offset.zero, offset = Offset.zero;
  OverlayEntry? ghost;
  void reset() {
    ghost?.remove();
    ghost?.dispose();
    ghost = null;
  }

  @override
  void dispose() {
    reset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final badge = Dot(widget.count, gray: widget.gray);
    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(gestureSettings: const DeviceGestureSettings(touchSlop: 3)),
      child: GestureDetector(
        dragStartBehavior: DragStartBehavior.down,
        behavior: HitTestBehavior.opaque,
        onPanStart: (details) {
          final box = context.findRenderObject() as RenderBox;
          final overlay = Overlay.of(context);
          final root = overlay.context.findRenderObject() as RenderBox;
          origin = box.localToGlobal(
            box.size.center(Offset.zero),
            ancestor: root,
          );
          offset = Offset.zero;
          ghost = OverlayEntry(
            builder: (_) => Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _BadgePainter(
                    origin,
                    offset,
                    widget.gray ? faint : red,
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        top: origin.dy + offset.dy - 9,
                        left: origin.dx + offset.dx - box.size.width / 2,
                        child: Material(
                          color: Colors.transparent,
                          child: badge,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          overlay.insert(ghost!);
          setState(() {});
        },
        onPanUpdate: (d) {
          final wasNear = offset.distance < 65;
          offset += d.delta;
          if (wasNear && offset.distance >= 65) HapticFeedback.lightImpact();
          ghost?.markNeedsBuild();
        },
        onPanEnd: (_) {
          setState(reset);
          if (offset.distance >= 65) widget.onClear();
        },
        onPanCancel: () => setState(reset),
        child: Opacity(opacity: ghost == null ? 1 : 0, child: badge),
      ),
    );
  }
}

class _BadgePainter extends CustomPainter {
  const _BadgePainter(this.center, this.delta, this.color);
  final Offset center, delta;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final distance = delta.distance;
    if (distance >= 65 || distance < 1) return;
    final normal = Offset(-delta.dy, delta.dx) / distance;
    final end = center + delta, mid = center + delta * .5;
    final r = 7 - distance * .09;
    final a = center + normal * r,
        b = end + normal * 7,
        c = end - normal * 7,
        d = center - normal * r;
    final p = Paint()..color = color;
    canvas.drawCircle(center, r, p);
    canvas.drawPath(
      Path()
        ..moveTo(a.dx, a.dy)
        ..quadraticBezierTo(mid.dx, mid.dy, b.dx, b.dy)
        ..lineTo(c.dx, c.dy)
        ..quadraticBezierTo(mid.dx, mid.dy, d.dx, d.dy)
        ..close(),
      p,
    );
  }

  @override
  bool shouldRepaint(_BadgePainter old) => old.delta != delta;
}
