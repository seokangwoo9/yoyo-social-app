part of 'main.dart';

const _privacyOptions = {
  'friends': '好友可见',
  'public': '所有人可见',
  'private': '仅自己可见',
};

const _postReactions = <({String key, String emoji, String label})>[
  (key: 'like', emoji: '❤️', label: '赞'),
  (key: 'love', emoji: '🥰', label: '喜欢'),
  (key: 'laugh', emoji: '😂', label: '大笑'),
  (key: 'wow', emoji: '😮', label: '惊讶'),
  (key: 'sad', emoji: '😢', label: '难过'),
  (key: 'angry', emoji: '😡', label: '生气'),
];
Future<String?> _privacy(BuildContext context) async {
  final pick = await context.choose(
    _privacyOptions.values.toList(),
    title: '谁能看',
  );
  return _privacyOptions.keys
      .where((k) => _privacyOptions[k] == pick)
      .firstOrNull;
}

class DynamicTab extends StatefulWidget {
  const DynamicTab({super.key});
  @override
  State<DynamicTab> createState() => _DynamicTabState();
}

class _DynamicTabState extends State<DynamicTab> {
  int selected = 0;
  final friendsKey = GlobalKey<_FeedListState>();
  final plazaKey = GlobalKey<_FeedListState>();

  Future<void> reload() async {
    await Future.wait([
      friendsKey.currentState?.load() ?? Future<void>.value(),
      plazaKey.currentState?.load() ?? Future<void>.value(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final events = context.app.data.list('events');
    final count = events.where((e) => !e.yes('seen')).length;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _SpaceTab(
                      label: '朋友',
                      selected: selected == 0,
                      onTap: () => setState(() => selected = 0),
                    ),
                    const SizedBox(width: 28),
                    _SpaceTab(
                      label: '广场',
                      selected: selected == 1,
                      onTap: () => setState(() => selected = 1),
                    ),
                  ],
                ),
              ),
              Tool(
                CI.bell,
                '与我相关${count > 0 ? '，$count 条未读' : ''}',
                () => context.go(const ActivityPage()),
                color: count > 0 ? blue : context.sub,
                size: 21,
              ),
            ],
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: selected,
            children: [
              FeedList(key: friendsKey, scope: 'feed', showBanner: false),
              FeedList(key: plazaKey, scope: 'discover', showBanner: false),
            ],
          ),
        ),
      ],
    );
  }
}

class _SpaceTab extends StatelessWidget {
  const _SpaceTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    padding: const EdgeInsets.only(top: 4, bottom: 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 17,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? context.ink : context.sub,
          ),
        ),
        const SizedBox(height: 6),
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: selected ? 30 : 0,
          height: 3,
          decoration: BoxDecoration(
            color: blue,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ],
    ),
  );
}

class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key});
  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.submit('events/read');
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = context.app.data.list('events');
    return PageList('与我相关', [
      if (items.isEmpty) const Empty('暂无互动消息', icon: CI.bell),
      for (final e in items)
        Cell(
          nameOf(e.item('person')),
          leading: Face(
            e.item('person'),
            onTap: () => showProfile(context, e.item('person')),
          ),
          subtitle: e.s('body'),
          detail: shortTime(e.s('time')),
          onTap: () {
            if (e.s('kind') == 'post') {
              context.go(FeedPage(post: e.s('target')));
            } else {
              showProfile(context, e.item('person'));
            }
          },
        ),
    ]);
  }
}

Future<bool> publish(
  BuildContext context, {
  Data? shared,
  String? album,
}) async =>
    (await context.go<bool>(_Composer(shared, album), modal: true)) ?? false;

class _Composer extends StatefulWidget {
  const _Composer(this.shared, this.album);
  final Data? shared;
  final String? album;
  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final body = TextEditingController(), key = requestId();
  late String album = widget.album ?? '';
  String visibility = 'friends';
  final media = <({File file, String kind})>[];
  final uploaded = <String, String>{};
  bool sending = false, record = false;
  @override
  void initState() {
    super.initState();
    if (widget.album != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) add('image');
      });
    }
  }

  @override
  void dispose() {
    body.dispose();
    super.dispose();
  }

  Future<void> add(String kind, {bool camera = false}) async {
    if (media.length >= 9) return;
    if (kind == 'image' && !camera && media.length < 8) {
      final files = await context.attempt(
        () => ImagePicker().pickMultiImage(
          limit: 9 - media.length,
          imageQuality: 91,
          maxWidth: 2560,
          maxHeight: 2560,
        ),
      );
      if (mounted && files != null) {
        setState(
          () => media.addAll(
            files
                .take(9 - media.length)
                .map((x) => (file: File(x.path), kind: kind)),
          ),
        );
      }
    } else {
      final file = await pickFile(context, kind, camera: camera);
      if (mounted && file != null) {
        setState(() => media.add((file: file, kind: kind)));
      }
    }
  }

  Future<void> send() async {
    if (sending) return;
    if (body.text.trim().isEmpty && media.isEmpty && widget.shared == null) {
      context.notice('写点什么，或者添加照片');
      return;
    }
    setState(() => sending = true);
    final api = context.api;
    final done = await context.attempt(() async {
      final ids = <String>[];
      for (final m in media) {
        ids.add(uploaded[m.file.path] ??= await api.upload(m.file, m.kind));
      }
      return api.run('posts', {
        'text': body.text,
        'album': album,
        'visibility': visibility,
        'media': ids,
        'clientId': key,
        if (widget.shared != null) 'shared': widget.shared!.s('id'),
      });
    }, success: '已发表');
    if (!mounted) return;
    if (done != null) {
      context.back(true);
    } else {
      setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final share = widget.shared;
    return PopScope(
      canPop: !sending,
      child: Scaffold(
        backgroundColor: context.paper,
        appBar: Header(
          share == null ? '发说说' : '转发动态',
          trailing: [
            LinkText(
              sending ? '发表中…' : '发表',
              sending ? null : send,
              bold: true,
            ),
          ],
        ),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: sending,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: body,
                  autofocus: widget.album == null,
                  minLines: 4,
                  maxLines: 12,
                  maxLength: 3000,
                  decoration: const InputDecoration.collapsed(
                    hintText: '分享新鲜事…',
                  ),
                ),
                if (share != null)
                  Cell(
                    nameOf(share.item('person')),
                    subtitle: share.s('body'),
                    leading: Face(share.item('person')),
                    background: context.field,
                    arrow: false,
                  ),
                if (media.isNotEmpty)
                  GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 3,
                    crossAxisSpacing: 6,
                    mainAxisSpacing: 6,
                    children: [
                      for (final m in media)
                        Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: m.kind == 'image'
                                  ? Image.file(
                                      m.file,
                                      fit: BoxFit.cover,
                                      cacheWidth: 380,
                                    )
                                  : ColoredBox(
                                      color: context.field,
                                      child: Icon(
                                        m.kind == 'audio'
                                            ? CI.waveform
                                            : CI.video_camera_solid,
                                        size: 36,
                                        color: blue,
                                      ),
                                    ),
                            ),
                            Positioned(
                              top: 2,
                              right: 2,
                              child: Tap(
                                label: '移除',
                                onTap: () => setState(() => media.remove(m)),
                                child: const CircleAvatar(
                                  backgroundColor: Colors.black45,
                                  radius: 13,
                                  child: Icon(CI.xmark, color: white, size: 14),
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                if (media.length < 9) ...[
                  Row(
                    children: [
                      Tool(CI.photo, '照片', () => add('image')),
                      Tool(CI.camera, '拍照', () => add('image', camera: true)),
                      Tool(CI.video_camera, '视频', () => add('video')),
                      Tool(
                        CI.mic,
                        '语音',
                        () => setState(() => record = !record),
                        color: record ? blue : null,
                      ),
                    ],
                  ),
                  if (record)
                    RecordPad((file, seconds) async {
                      setState(() {
                        media.add((file: file, kind: 'audio'));
                        record = false;
                      });
                    }),
                ],
                const Divider(height: 24, thickness: .5),
                Cell(
                  '谁能看',
                  icon: CI.person_2,
                  detail: _privacyOptions[visibility],
                  onTap: () async {
                    final p = await _privacy(context);
                    if (p != null && mounted) setState(() => visibility = p);
                  },
                ),
                if (media.isNotEmpty)
                  Cell(
                    '相册',
                    icon: CI.photo_on_rectangle,
                    detail: album.isEmpty ? '默认相册' : album,
                    onTap: () async {
                      final p = await context.ask(
                        '相册名称',
                        initial: album,
                        empty: true,
                        limit: 30,
                        hint: '默认相册',
                      );
                      if (p != null && mounted) setState(() => album = p);
                    },
                  ),
                if (sending) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FeedPage extends StatelessWidget {
  const FeedPage({super.key, this.person, this.post, this.scope = 'feed'});
  final Data? person;
  final String? post;
  final String scope;
  @override
  Widget build(BuildContext context) {
    final key = GlobalKey<_FeedListState>();
    return Scaffold(
      appBar: Header(
        post != null
            ? '动态详情'
            : person != null
            ? (person!.s('id') == context.api.id
                  ? '我的空间'
                  : '${nameOf(person!)}的空间')
            : scope == 'discover'
            ? '发现'
            : '好友动态',
        trailing: [
          if (post == null)
            Tool(CI.add, '发表', () async {
              if (await publish(context)) await key.currentState?.load();
            }, size: 28),
        ],
      ),
      body: FeedList(key: key, person: person, post: post, scope: scope),
    );
  }
}

class AlbumPage extends StatelessWidget {
  const AlbumPage(this.person, {super.key});
  final Data person;
  @override
  Widget build(BuildContext context) {
    final me = person.s('id') == context.app.id;
    final key = GlobalKey<_FeedListState>();
    return Scaffold(
      appBar: Header(
        me ? '我的相册' : '${nameOf(person)}的相册',
        trailing: [
          if (me)
            LinkText('上传', () async {
              if (await publish(context, album: '')) {
                await key.currentState?.load();
              }
            }),
        ],
      ),
      body: FeedList(key: key, person: person, scope: 'album'),
    );
  }
}

class FeedList extends StatefulWidget {
  const FeedList({
    super.key,
    this.person,
    this.post,
    this.scope = 'feed',
    this.showBanner = true,
  });
  final Data? person;
  final String? post;
  final String scope;
  final bool showBanner;
  @override
  State<FeedList> createState() => _FeedListState();
}

class _FeedListState extends State<FeedList> {
  final entries = <Data>[];
  bool loading = true, more = false;
  int generation = 0;
  String error = '';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load([bool next = false]) async {
    final serial = ++generation;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final path = Uri(
        path: 'posts',
        queryParameters: {
          'scope': widget.scope,
          if (widget.person != null) 'owner': widget.person!.s('id'),
          if (widget.post != null) 'post': widget.post!,
          if (next) 'before': entries.last.s('id'),
        },
      );
      final data = await context.api.call('$path');
      if (!mounted || serial != generation) return;
      if (!next) entries.clear();
      entries.addAll(data.list('data'));
      more = data.yes('more');
    } catch (e) {
      if (mounted && serial == generation) error = '$e';
    }
    if (mounted && serial == generation) setState(() => loading = false);
  }

  Future<Data?> change(
    Data entry,
    String action, [
    Data extra = const {},
  ]) async {
    final id = entry.s('id'), api = context.api;
    final ok = await context.submit('posts/${urlPart(id)}/action', {
      'action': action,
      ...extra,
    });
    if (!mounted || ok == null) return null;
    if (action == 'delete' || action == 'save' && widget.scope == 'saved') {
      setState(() => entries.remove(entry));
      return null;
    }
    final latest = await context.attempt(
      () => api.call('posts?post=${urlPart(id)}'),
    );
    if (!mounted || latest == null) return null;
    final idx = entries.indexWhere((p) => p.s('id') == id);
    Data? updated;
    if (idx >= 0) {
      setState(() {
        if (latest.list('data').isEmpty) {
          entries.removeAt(idx);
        } else {
          updated = latest.list('data').first;
          entries[idx] = updated!;
        }
      });
    }
    return updated;
  }

  Future<void> openEngagement(Data post, {int tab = 0}) async {
    await context.sheet(
      _PostEngagementSheet(
        post: post,
        initialTab: tab,
        onAction: (action, extra) => change(post, action, extra),
      ),
      full: true,
      safe: false,
    );
  }

  Future<void> chooseReaction(Data post, Offset anchor) async {
    final current = post.s('reaction');
    final value = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭表态菜单',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (dialogContext, _, _) => _AnchoredReactionMenu(
        anchor: anchor,
        current: current,
        onSelect: (value) => Navigator.of(dialogContext).pop(value),
      ),
      transitionBuilder: (_, animation, _, child) {
        final curve = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curve,
          child: ScaleTransition(
            scale: Tween<double>(begin: .92, end: 1).animate(curve),
            alignment: Alignment.bottomCenter,
            child: child,
          ),
        );
      },
    );
    if (value != null && mounted) {
      await change(post, 'reaction', {'value': value.isEmpty ? null : value});
    }
  }

  Future<void> comment(Data p, [Data? parent]) async {
    final t = await context.ask(
      parent == null ? '评论' : '回复 ${nameOf(parent.item('person'))}',
      action: '发送',
      limit: 500,
      lines: 3,
    );
    if (t != null && mounted) {
      await change(p, 'comment', {
        'text': t,
        if (parent != null) 'reply': parent.s('id'),
      });
    }
  }

  Future<void> menu(Data p) async {
    final choice = await context.choose(
      [
        '发送给好友',
        '转发到空间',
        p.yes('saved') ? '取消收藏' : '收藏',
        if (p.yes('mine')) ...['修改可见范围', '删除'] else '举报',
      ],
      destructive: {'删除'},
    );
    if (!mounted) return;
    switch (choice) {
      case '发送给好友':
        await shareTo(context, {'kind': 'post', 'target': p.s('id')});
      case '转发到空间':
        if (await publish(context, shared: p) && mounted) await load();
      case '收藏':
      case '取消收藏':
        await change(p, 'save', {'value': !p.yes('saved')});
      case '修改可见范围':
        final v = await _privacy(context);
        if (v != null && mounted) await change(p, 'visibility', {'value': v});
      case '删除':
        if (await context.confirm('删除这条动态？', danger: true) && mounted) {
          await change(p, 'delete');
        }
      case '举报':
        await report(context, 'post', p.s('id'));
    }
  }

  Widget banner(Data p) {
    final own = p.s('id') == context.api.id;
    return ColoredBox(
      color: context.paper,
      child: Column(
        children: [
          SizedBox(
            height: 195,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Art(context.api.background(p.item('profile').n('cover'))),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black54],
                    ),
                  ),
                ),
                Positioned(
                  bottom: 14,
                  left: 16,
                  right: 14,
                  child: Row(
                    children: [
                      Face(p, size: 62, onTap: () => showProfile(context, p)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          nameOf(p),
                          maxLines: 2,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w600,
                            color: white,
                          ),
                        ),
                      ),
                      Tool(
                        CI.photo,
                        '相册',
                        () => context.go(AlbumPage(p)),
                        color: white,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (own)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final (i, t, f) in <(IconData, String, VoidCallback)>[
                  (
                    CI.pencil_outline,
                    '说说',
                    () async {
                      if (await publish(context) && mounted) await load();
                    },
                  ),
                  (CI.photo, '相册', () => context.go(AlbumPage(p))),
                  (CI.bell, '与我相关', () => context.go(const ActivityPage())),
                ])
                  Tap(
                    onTap: f,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    child: Row(
                      children: [
                        Icon(i, color: blue, size: 20),
                        const SizedBox(width: 5),
                        Text(t),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget item(Data p) {
    final who = p.item('person'),
        likes = p.list('likes'),
        comments = p.list('comments'),
        liked = p.yes('liked') || p.s('reaction') == 'like',
        reactions = p.list('reactions'),
        original = p.item('original');
    return Container(
      key: ValueKey(p.s('id')),
      margin: const EdgeInsets.fromLTRB(12, 7, 12, 2),
      decoration: BoxDecoration(
        color: context.paper,
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.fromLTRB(15, 14, 13, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Face(who, onTap: () => showProfile(context, who)),
              const SizedBox(width: 10),
              Expanded(
                child: Tap(
                  onTap: () => context.go(FeedPage(person: who)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nameOf(who),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        [
                          shortTime(p.s('time'), full: true),
                          if (p.yes('mine'))
                            _privacyOptions[p.s('visibility')] ?? '',
                          if (p.s('album').isNotEmpty) p.s('album'),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: context.sub),
                      ),
                    ],
                  ),
                ),
              ),
              Tool(CI.ellipsis, '更多', () => menu(p), color: context.sub),
            ],
          ),
          if (p.s('body').isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: SelectableText(
                p.s('body'),
                style: const TextStyle(fontSize: 17, height: 1.4),
              ),
            ),
          if (p.list('media').isNotEmpty) _MediaTiles(p.list('media')),
          if (p.s('shared').isNotEmpty)
            Cell(
              original.isEmpty ? '原动态已删除或不可见' : nameOf(original.item('person')),
              subtitle: original.s('body'),
              background: context.field,
              arrow: false,
              onTap: original.isEmpty
                  ? null
                  : () => context.go(FeedPage(post: original.s('id'))),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _FeedActionButton(
                icon: CI.arrowshape_turn_up_right,
                label: '转发',
                onTap: () => menu(p),
              ),
              const SizedBox(width: 12),
              _FeedActionButton(
                icon: CI.bubble_left,
                label: '评论',
                count: comments.isEmpty ? null : comments.length,
                onTap: () => openEngagement(p, tab: 1),
              ),
              const SizedBox(width: 12),
              _FeedActionButton(
                icon: liked ? CI.hand_thumbsup_fill : CI.hand_thumbsup,
                label: liked ? '取消赞' : '赞',
                onTap: () =>
                    change(p, 'reaction', {'value': liked ? null : 'like'}),
                onLongPressStart: (details) =>
                    chooseReaction(p, details.globalPosition),
                color: liked ? blue : context.sub,
              ),
            ],
          ),
          if (reactions.isNotEmpty || likes.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final r in reactions)
                  Padding(
                    padding: const EdgeInsets.only(right: 6, top: 4),
                    child: _ReactionChip(
                      reaction: r.s('reaction'),
                      count: r.n('count'),
                    ),
                  ),
                if (reactions.isEmpty && likes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '❤️ ${likes.length}',
                      style: TextStyle(color: context.sub, fontSize: 13),
                    ),
                  ),
              ],
            ),
          if (widget.post != null)
            Cell(
              '写评论…',
              onTap: () => comment(p),
              background: context.field,
              arrow: false,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final albums = <String, List<Data>>{};
    if (widget.scope == 'album') {
      for (final p in entries) {
        final k = p.s('album');
        (albums[k.isEmpty ? '默认相册' : k] ??= []).addAll(p.list('media'));
      }
    }
    final p = widget.person ?? context.app.me;
    final children = <WidgetBuilder>[
      if (widget.post == null && widget.scope == 'feed' && widget.showBanner)
        (_) => banner(p),
      if (widget.scope == 'album')
        for (final a in albums.entries)
          (_) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    '${a.key}  ${a.value.length}',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                _MediaTiles(a.value),
              ],
            ),
          )
      else
        for (final (index, p) in entries.indexed) ...[
          (_) => item(p),
          if (index < entries.length - 1)
            (context) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Divider(height: 1, thickness: .5, color: context.line),
            ),
        ],
      if (loading)
        (_) => const Padding(
          padding: EdgeInsets.all(32),
          child: CupertinoActivityIndicator(),
        )
      else if (error.isNotEmpty)
        (_) => Empty(error, action: '重试', onTap: () => load(entries.isNotEmpty))
      else if (entries.isEmpty)
        (_) => Empty(
          widget.post != null
              ? '动态已删除或不可见'
              : widget.scope == 'album'
              ? '还没有照片'
              : widget.scope == 'saved'
              ? '还没有收藏动态'
              : '还没有动态',
          icon: CI.photo,
        )
      else if (more)
        (_) => Center(child: LinkText('查看更多', () => load(true))),
    ];
    return RefreshIndicator(
      onRefresh: load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 44),
        itemCount: children.length,
        itemBuilder: (ctx, i) => children[i](ctx),
      ),
    );
  }
}

class _FeedActionButton extends StatelessWidget {
  const _FeedActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.onLongPressStart,
    this.count,
    this.color,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final void Function(LongPressStartDetails)? onLongPressStart;
  final int? count;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final action = Tap(
      label: label,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: SizedBox(
        height: 44,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color ?? context.sub, size: 21),
            if (count != null) ...[
              const SizedBox(width: 4),
              Text(
                '$count',
                style: TextStyle(color: color ?? context.sub, fontSize: 14),
              ),
            ],
          ],
        ),
      ),
    );
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: onLongPressStart == null
          ? action
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPressStart: onLongPressStart,
              child: action,
            ),
    );
  }
}

class _AnchoredReactionMenu extends StatelessWidget {
  const _AnchoredReactionMenu({
    required this.anchor,
    required this.current,
    required this.onSelect,
  });
  final Offset anchor;
  final String current;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    const menuHeight = 58.0;
    final menuWidth = (6 * 44.0 + 16).clamp(0.0, size.width - 24);
    final left = (anchor.dx - menuWidth / 2).clamp(
      12.0,
      size.width - menuWidth - 12,
    );
    final above = anchor.dy > menuHeight + 28;
    final top = above
        ? anchor.dy - menuHeight - 14
        : (anchor.dy + 14).clamp(12.0, size.height - menuHeight - 12);
    return SafeArea(
      child: Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: menuWidth,
            height: menuHeight,
            child: Material(
              color: context.paper,
              elevation: 14,
              shadowColor: Colors.black.withValues(alpha: .35),
              borderRadius: BorderRadius.circular(29),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final item in _postReactions)
                      Semantics(
                        button: true,
                        label: item.label,
                        child: Tap(
                          onTap: () =>
                              onSelect(current == item.key ? '' : item.key),
                          radius: 22,
                          child: SizedBox(
                            width: 42,
                            height: 42,
                            child: Center(
                              child: Text(
                                item.emoji,
                                style: const TextStyle(fontSize: 28, height: 1),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReactionChip extends StatelessWidget {
  const _ReactionChip({required this.reaction, required this.count});
  final String reaction;
  final int count;

  @override
  Widget build(BuildContext context) {
    final item = _postReactions.where((r) => r.key == reaction).firstOrNull;
    if (item == null) return const SizedBox.shrink();
    return Text(
      '${item.emoji} $count',
      style: TextStyle(color: context.sub, fontSize: 13, height: 1.2),
    );
  }
}

class _PostEngagementSheet extends StatefulWidget {
  const _PostEngagementSheet({
    required this.post,
    required this.initialTab,
    required this.onAction,
  });
  final Data post;
  final int initialTab;
  final Future<Data?> Function(String, Data) onAction;

  @override
  State<_PostEngagementSheet> createState() => _PostEngagementSheetState();
}

class _PostEngagementSheetState extends State<_PostEngagementSheet> {
  late Data post = widget.post;
  late int tab = widget.initialTab;
  final input = TextEditingController();
  bool sending = false;
  double _dragDistance = 0;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> sendComment() async {
    final text = input.text.trim();
    if (sending || text.isEmpty) return;
    setState(() => sending = true);
    final updated = await widget.onAction('comment', {'text': text});
    if (!mounted) return;
    input.clear();
    setState(() {
      sending = false;
      if (updated != null) post = updated;
    });
  }

  @override
  Widget build(BuildContext context) {
    final comments = post.list('comments');
    final reactions = post.list('reactions');
    final activeReactions = _postReactions
        .map(
          (item) => (
            item: item,
            count: reactions
                .firstWhere(
                  (r) => r.s('reaction') == item.key,
                  orElse: () => const {},
                )
                .n('count'),
          ),
        )
        .where((row) => row.count > 0)
        .toList();
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .82,
        child: Column(
          children: [
            GestureDetector(
              onVerticalDragUpdate: (details) {
                if (details.delta.dy > 0) {
                  _dragDistance += details.delta.dy;
                }
              },
              onVerticalDragEnd: (details) {
                if (_dragDistance > 54 ||
                    (details.primaryVelocity ?? 0) > 500) {
                  context.back();
                }
                _dragDistance = 0;
              },
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 9, 0, 4),
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.line,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 7, 20, 9),
                    child: Row(
                      children: [
                        _SheetTab(
                          label: '表态',
                          selected: tab == 0,
                          onTap: () => setState(() => tab = 0),
                        ),
                        const SizedBox(width: 28),
                        _SheetTab(
                          label: '评论',
                          selected: tab == 1,
                          count: comments.isEmpty ? null : comments.length,
                          onTap: () => setState(() => tab = 1),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: tab == 0
                  ? activeReactions.isEmpty
                        ? const Empty('还没有表态')
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
                            children: [
                              for (final row in activeReactions)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 11,
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        row.item.emoji,
                                        style: const TextStyle(fontSize: 28),
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        child: Text(
                                          row.item.label,
                                          style: const TextStyle(fontSize: 16),
                                        ),
                                      ),
                                      Text(
                                        '${row.count} 人表态',
                                        style: TextStyle(
                                          color: context.sub,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
                      itemCount: comments.length,
                      itemBuilder: (context, index) {
                        final comment = comments[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 18),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Face(comment.item('person'), size: 38),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      nameOf(comment.item('person')),
                                      style: TextStyle(
                                        color: context.sub,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      comment.s('body'),
                                      style: const TextStyle(
                                        fontSize: 16,
                                        height: 1.35,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      shortTime(comment.s('time'), full: true),
                                      style: TextStyle(
                                        color: context.sub,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(CI.heart, color: context.sub, size: 20),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            if (tab == 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 7, 14, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        minLines: 1,
                        maxLines: 3,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => sendComment(),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: '期待你的评论',
                          fillColor: context.field,
                          filled: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: '发送评论',
                      onPressed: sendComment,
                      icon: Icon(
                        CI.arrow_up_circle_fill,
                        color: input.text.trim().isEmpty ? context.sub : blue,
                      ),
                    ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
                child: Tap(
                  onTap: () => setState(() => tab = 1),
                  color: context.field,
                  radius: 24,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: const Center(child: Text('写评论…')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SheetTab extends StatelessWidget {
  const _SheetTab({
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });
  final String label;
  final bool selected;
  final int? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    padding: const EdgeInsets.only(top: 5, bottom: 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? context.ink : context.sub,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 4),
              Text(
                '$count',
                style: TextStyle(color: context.sub, fontSize: 14),
              ),
            ],
          ],
        ),
        const SizedBox(height: 7),
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: selected ? 24 : 0,
          height: 3,
          decoration: BoxDecoration(
            color: blue,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ],
    ),
  );
}

class _MediaTiles extends StatelessWidget {
  const _MediaTiles(this.files);
  final List<Data> files;
  @override
  Widget build(BuildContext context) {
    final images = files
        .where((m) => m.s('kind') == 'image')
        .map((m) => "media/${m.s('id')}")
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (images.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: GridView.count(
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              crossAxisCount: images.length == 1
                  ? 1
                  : images.length == 2 || images.length == 4
                  ? 2
                  : 3,
              childAspectRatio: images.length == 1 ? 1.35 : 1,
              crossAxisSpacing: 4,
              mainAxisSpacing: 4,
              children: [
                for (final asset in images)
                  Tap(
                    onTap: () =>
                        context.go(PhotoPage(asset: asset, list: images)),
                    child: Art(asset, radius: 5),
                  ),
              ],
            ),
          ),
        for (final m in files.where((m) => m.s('kind') != 'image'))
          if (m.s('kind') == 'audio')
            VoiceClip(m)
          else
            Cell(
              m.s('name'),
              icon: CI.play_circle,
              onTap: () => showFile(context, m),
            ),
      ],
    );
  }
}
