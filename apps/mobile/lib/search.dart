part of 'main.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.filter = '全部'});
  final String filter;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final input = TextEditingController();
  late String filter = widget.filter;
  String q = '';
  Timer? timer;
  List<String> recent = [];
  late final String keyName;
  @override
  void initState() {
    super.initState();
    keyName = 'search.${context.api.id}';
    readRecent();
  }

  Future<void> readRecent() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) setState(() => recent = prefs.getStringList(keyName) ?? []);
  }

  Future<void> remember([bool clear = false]) async {
    if (!clear && q.isEmpty) return;
    final list = clear ? <String>[] : {q, ...recent}.take(10).toList();
    if (mounted) setState(() => recent = list);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(keyName, list);
  }

  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    super.dispose();
  }

  void change(String text) {
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => q = text.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final friends = api.friends.where((v) => matches(q, v)).toList();
    final groups = api.conversations
        .where((v) => v.s('kind') == 'group' && matches(q, v))
        .toList();
    final contact = filter == '全部' || filter == '联系人',
        chat = filter == '全部' || filter == '群聊';
    final files = filter == '文件';
    const options = ['全部', '联系人', '群聊', '聊天记录', '文件'];
    return Scaffold(
      backgroundColor: context.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 0),
              child: Row(
                children: [
                  Expanded(
                    child: CupertinoSearchTextField(
                      controller: input,
                      autofocus: true,
                      placeholder: '搜索',
                      onChanged: change,
                      onSubmitted: (_) => remember(),
                      backgroundColor: context.paper,
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  LinkText('取消', () => context.back(), color: context.ink),
                ],
              ),
            ),
            SizedBox(
              height: 48,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                scrollDirection: Axis.horizontal,
                children: [
                  for (final option in options)
                    LinkText(
                      option,
                      () => setState(() => filter = option),
                      color: filter == option ? blue : context.sub,
                      bold: filter == option,
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                key: ValueKey('$filter-$q'),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.only(bottom: 30),
                children: [
                  if (q.isEmpty && filter == '全部') ...[
                    if (recent.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 15, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    '历史搜索',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Tool(
                                  CI.trash,
                                  '清空搜索历史',
                                  () => remember(true),
                                  color: context.sub,
                                  size: 18,
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final word in recent)
                                  Tap(
                                    onTap: () {
                                      input.text = word;
                                      setState(() => q = word);
                                    },
                                    color: context.paper,
                                    radius: 16,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 7,
                                    ),
                                    child: Text(
                                      word,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    Block([
                      Cell(
                        '找人 / 找群',
                        icon: CI.person_badge_plus,
                        onTap: () => context.go(const AddPage()),
                      ),
                      Cell(
                        '我的收藏',
                        icon: CI.star,
                        onTap: () => context.go(const FavoritesPage()),
                      ),
                      Cell(
                        '我的文件',
                        icon: CI.folder,
                        onTap: () => context.go(const FilesPage()),
                      ),
                    ]),
                    Block([
                      for (final t
                          in api.conversations
                              .where((t) => !t.yes('hidden') && t.n('seq') > 0)
                              .take(6))
                        PersonRow(
                          t,
                          status: false,
                          onTap: () => openChat(context, t),
                        ),
                    ], label: '最近聊天'),
                  ] else ...[
                    if (contact && friends.isNotEmpty)
                      Block([
                        for (final p in friends)
                          PersonRow(
                            p,
                            onTap: () {
                              remember();
                              showProfile(context, p);
                            },
                          ),
                      ], label: '联系人'),
                    if (chat && groups.isNotEmpty)
                      Block([
                        for (final t in groups)
                          GroupRow(
                            t,
                            onTap: () {
                              remember();
                              openChat(context, t);
                            },
                          ),
                      ], label: '群聊'),
                    if (files || filter == '聊天记录' || filter == '全部')
                      Block([
                        Fetch(
                          'history?q=${urlPart(q)}${files ? '&kind=file' : ''}',
                          (ctx, data, _) => Column(
                            children: [
                              if (data.list('data').isEmpty)
                                Empty(
                                  files ? '没有相关文件' : '没有相关聊天记录',
                                  icon: CI.search,
                                ),
                              for (final msg in data.list('data'))
                                HistoryRow(msg, onSelect: remember),
                            ],
                          ),
                        ),
                      ], label: files ? '文件' : '聊天记录'),
                    if (q.isNotEmpty && (chat || contact))
                      Block([
                        Cell(
                          '查找「$q」',
                          icon: CI.search,
                          iconColor: blue,
                          onTap: () {
                            remember();
                            context.go(
                              AddPage(groups: filter == '群聊', initial: q),
                            );
                          },
                        ),
                      ]),
                    if (q.isEmpty &&
                        ((filter == '联系人' && friends.isEmpty) ||
                            (filter == '群聊' && groups.isEmpty)))
                      Empty(
                        '没有$filter',
                        action: '加好友/群',
                        onTap: () =>
                            context.go(AddPage(groups: filter == '群聊')),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AddPage extends StatefulWidget {
  const AddPage({super.key, this.groups = false, this.initial = ''});
  final bool groups;
  final String initial;
  @override
  State<AddPage> createState() => _AddPageState();
}

class _AddPageState extends State<AddPage> {
  late bool groups = widget.groups;
  late String q = widget.initial;
  late final input = TextEditingController(text: q);
  Timer? timer;
  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final api = context.app;
    return Scaffold(
      backgroundColor: context.canvas,
      appBar: Header(
        '加好友/群',
        trailing: [
          Tool(CI.viewfinder, '扫一扫', () => context.go(const ScanPage())),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: CupertinoSlidingSegmentedControl<bool>(
              groupValue: groups,
              children: const {
                false: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 25),
                  child: Text('找人'),
                ),
                true: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 25),
                  child: Text('找群'),
                ),
              },
              onValueChanged: (v) => setState(() => groups = v ?? false),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: CupertinoSearchTextField(
              controller: input,
              placeholder: groups ? '群号 / 群名称' : 'YOYO 号 / 昵称',
              backgroundColor: context.paper,
              onChanged: (value) {
                timer?.cancel();
                timer = Timer(const Duration(milliseconds: 220), () {
                  if (mounted) setState(() => q = value.trim());
                });
              },
            ),
          ),
          Expanded(
            child: Fetch('users/search?q=${urlPart(q)}', (ctx, data, fetch) {
              final list = data
                  .list(groups ? 'groups' : 'data')
                  .where(
                    (v) =>
                        q.isNotEmpty || !(v.yes('joined') || v.yes('friend')),
                  )
                  .toList();
              return RefreshIndicator.adaptive(
                onRefresh: fetch,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 28),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    if (q.isEmpty)
                      Block([
                        if (groups)
                          Cell(
                            '创建群聊',
                            icon: CI.person_2,
                            iconColor: blue,
                            onTap: () => context.go(const CreateGroupPage()),
                          )
                        else
                          Cell(
                            '我的二维码',
                            icon: CI.qrcode,
                            detail: api.me.s('number'),
                            onTap: () => context.go(CodePage(api.me)),
                          ),
                        Cell(
                          '扫一扫',
                          icon: CI.viewfinder,
                          iconColor: blue,
                          onTap: () => context.go(const ScanPage()),
                        ),
                      ]),
                    if (list.isEmpty)
                      Empty(
                        q.isEmpty ? '暂无推荐' : '未找到相关${groups ? '群聊' : '用户'}',
                        icon: CI.search,
                      )
                    else
                      Block(
                        [
                          for (final row in list)
                            if (groups)
                              GroupRow(row)
                            else
                              PersonRow(
                                row,
                                sub: row.s('bio', 'YOYO 号 ${row.s('number')}'),
                                tail: api.user(row.s('id')).yes('friend')
                                    ? LinkText(
                                        '发消息',
                                        () => openDialog(context, row),
                                      )
                                    : api.data
                                          .list('requests')
                                          .any(
                                            (r) =>
                                                r.s('state') == 'pending' &&
                                                r.item('person').s('id') ==
                                                    row.s('id'),
                                          )
                                    ? LinkText(
                                        '查看申请',
                                        () => context.go(const RequestsPage()),
                                      )
                                    : LinkText(
                                        '添加',
                                        () => addFriend(context, row),
                                      ),
                              ),
                        ],
                        label: q.isEmpty
                            ? (groups ? '推荐群聊' : '可能认识的人')
                            : '搜索结果',
                      ),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class CodePage extends StatelessWidget {
  const CodePage(this.data, {super.key, this.group = false});
  final Data data;
  final bool group;
  @override
  Widget build(BuildContext context) {
    final uri = 'yoyo://${group ? 'group' : 'user'}/${urlPart(data.s('id'))}';
    return Scaffold(
      backgroundColor: context.sky,
      appBar: Header(group ? '群二维码' : '我的二维码', color: context.sky),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: white,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Face(data, size: 52),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  nameOf(data),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.black,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '${group ? '群号' : 'YOYO 号'}：${data.s('number')}',
                                  style: const TextStyle(
                                    color: muted,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      QrImageView(
                        data: uri,
                        size: 255,
                        backgroundColor: white,
                        semanticsLabel: 'YOYO 二维码',
                      ),
                      Text(
                        group ? '扫一扫，加入群聊' : '扫一扫，加我为好友',
                        style: const TextStyle(color: muted, fontSize: 14),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                LinkText('复制${group ? '群号' : 'YOYO 号'}', () async {
                  await Clipboard.setData(
                    ClipboardData(text: data.s('number')),
                  );
                  if (context.mounted) context.notice('已复制');
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final camera = MobileScannerController(
    formats: [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool busy = false;
  @override
  void dispose() {
    unawaited(camera.dispose());
    super.dispose();
  }

  Future<void> scan(BarcodeCapture? capture) async {
    if (!mounted || busy) return;
    final raw = capture?.barcodes.firstOrNull?.rawValue;
    if (raw == null) {
      context.notice('未找到二维码');
      return;
    }
    busy = true;
    try {
      final uri = Uri.tryParse(raw);
      if (uri == null ||
          uri.scheme != 'yoyo' ||
          !['user', 'group'].contains(uri.host) ||
          uri.pathSegments.length != 1 ||
          !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(uri.pathSegments.single)) {
        await context.confirm(
          '非 YOYO 二维码',
          detail: raw.characters.take(120).toString(),
          action: '知道了',
        );
        return;
      }
      await camera.stop();
      if (!mounted) return;
      final id = uri.pathSegments.single;
      if (uri.host == 'user') {
        final p = (await context.api.call('users/$id')).item('person');
        if (mounted) await showProfile(context, p);
      } else {
        final rows = (await context.api.call(
          'users/search?q=${urlPart(id)}',
        )).list('groups');
        final t = rows.where((r) => r.s('id') == id).firstOrNull;
        if (!mounted) return;
        if (t == null) {
          context.notice('群聊不存在或仅限邀请');
        } else if (t.yes('joined')) {
          await openChat(context, context.api.thread(id));
        } else {
          await joinGroup(context, t);
        }
      }
    } catch (e) {
      if (mounted) context.notice(displayError(e));
    } finally {
      if (mounted && !camera.value.isRunning) {
        await camera.start();
      }
      busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: Header(
      '扫一扫',
      color: Colors.black,
      foreground: white,
      trailing: [
        Tool(CI.photo, '从相册选择', () async {
          final file = await ImagePicker().pickImage(
            source: ImageSource.gallery,
          );
          if (mounted && file != null) {
            await scan(await camera.analyzeImage(file.path));
          }
        }, color: white),
      ],
    ),
    body: Stack(
      alignment: Alignment.center,
      children: [
        MobileScanner(
          controller: camera,
          onDetect: scan,
          errorBuilder: (context, _) => Empty(
            '无法打开相机',
            sub: '可以从相册选择二维码，或到系统设置中允许相机权限',
            action: '打开设置',
            onTap: openAppSettings,
            icon: CI.camera,
          ),
        ),
        IgnorePointer(
          child: FractionallySizedBox(
            widthFactor: .68,
            child: AspectRatio(
              aspectRatio: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(width: 1.5, color: Colors.white70),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ),
        const Positioned(
          bottom: 85,
          child: Text('将 YOYO 二维码放入框内', style: TextStyle(color: white)),
        ),
      ],
    ),
  );
}
