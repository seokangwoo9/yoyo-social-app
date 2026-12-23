part of 'main.dart';

Future<void> showProfile(BuildContext context, Data person) async {
  if (person.s('id').isEmpty) return;
  await context.go(ProfilePage(person));
}

Future<int?> selectArt(BuildContext context, String kind) => context.sheet<int>(
  Padding(
    padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          kind == 'face' ? '选择头像' : '选择封面',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        Flexible(
          child: GridView.count(
            shrinkWrap: true,
            crossAxisCount: 3,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            children: [
              for (final item in context.api.options(kind))
                Tap(
                  onTap: () => context.back(item.n('id')),
                  label: item.s('title'),
                  child: Art(
                    item.s('asset'),
                    radius: kind == 'face' ? 100 : 12,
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

Future<void> report(BuildContext context, String kind, String target) async {
  final feedback = kind == 'feedback';
  final text = await context.ask(
    feedback ? '意见反馈' : '举报',
    hint: feedback ? '请描述遇到的问题' : '请填写举报原因',
    lines: 4,
    limit: 500,
    action: '提交',
  );
  if (text != null && context.mounted) {
    await context.submit('reports', {
      'target': target,
      'kind': kind,
      'body': text,
    }, feedback ? '已收到反馈，谢谢你' : '举报已提交');
  }
}

class ProfileDrawer extends StatelessWidget {
  const ProfileDrawer({super.key});
  @override
  Widget build(BuildContext context) {
    final api = context.app, me = api.me;
    final cover = me.item('profile').n('cover');
    void show(Widget page) {
      final nav = Navigator.of(context);
      nav.pop();
      nav.push(CupertinoPageRoute(builder: (_) => page));
    }

    return Drawer(
      width: (MediaQuery.sizeOf(context).width * .84).clamp(273, 410),
      backgroundColor: context.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(20)),
      ),
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                Stack(
                  children: [
                    Positioned.fill(child: Art(context.api.background(cover))),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black26,
                              context.paper.withValues(alpha: .88),
                              context.paper,
                            ],
                          ),
                        ),
                      ),
                    ),
                    SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Tool(
                                  CI.qrcode,
                                  '我的二维码',
                                  () => show(CodePage(me)),
                                  color: white,
                                ),
                                Tool(
                                  CI.xmark,
                                  '关闭侧栏',
                                  () => context.back(),
                                  color: white,
                                  size: 21,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Tap(
                              onTap: () => show(ProfilePage(me)),
                              padding: const EdgeInsets.fromLTRB(15, 8, 14, 9),
                              child: Row(
                                children: [
                                  Face(me, size: 66),
                                  const SizedBox(width: 13),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          nameOf(me),
                                          style: TextStyle(
                                            color: context.ink,
                                            fontSize: 21,
                                            fontWeight: FontWeight.w600,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                          maxLines: 1,
                                        ),
                                        const SizedBox(height: 5),
                                        Levels(me),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    CI.chevron_right,
                                    size: 19,
                                    color: context.sub,
                                  ),
                                ],
                              ),
                            ),
                            Tap(
                              onTap: () => show(const EditProfilePage()),
                              padding: const EdgeInsets.fromLTRB(16, 8, 14, 12),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      me.s('bio').isEmpty
                                          ? '点击编辑个性签名'
                                          : me.s('bio'),
                                      style: TextStyle(
                                        color: context.sub,
                                        fontSize: 14,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Icon(CI.pencil, size: 17, color: context.sub),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                Cell(
                  '我的个性装扮',
                  icon: CI.paintbrush,
                  divider: false,
                  arrow: false,
                  onTap: () => show(const DressPage()),
                ),
                Cell(
                  '我的收藏',
                  icon: CI.star,
                  divider: false,
                  arrow: false,
                  onTap: () => show(const FavoritesPage()),
                ),
                Cell(
                  '我的相册',
                  icon: CI.photo_on_rectangle,
                  divider: false,
                  arrow: false,
                  onTap: () => show(AlbumPage(me)),
                ),
                Cell(
                  '我的文件',
                  icon: CI.folder,
                  divider: false,
                  arrow: false,
                  onTap: () => show(const FilesPage()),
                ),
                Cell(
                  '我的空间',
                  icon: CI.globe,
                  divider: false,
                  arrow: false,
                  onTap: () => show(FeedPage(person: me)),
                ),
                Cell(
                  '我的好友',
                  icon: CI.person_2,
                  divider: false,
                  arrow: false,
                  detail: '${api.friends.length}',
                  onTap: () => show(const FriendsPage()),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final pair in [
                    (CI.gear_alt, '设置'),
                    (
                      context.dark ? CI.sun_max : CI.moon,
                      context.dark ? '日间' : '夜间',
                    ),
                    (CI.person_crop_circle, '状态'),
                  ])
                    Expanded(
                      child: Tap(
                        onTap: () {
                          if (pair.$2 == '设置') {
                            show(const SettingsPage());
                          } else if (pair.$2 == '状态') {
                            changeStatus(context);
                          } else {
                            context.attempt(
                              () => api.preference({
                                'theme': context.dark ? 'light' : 'dark',
                              }),
                            );
                          }
                        },
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Column(
                          children: [
                            Icon(pair.$1, size: 24, color: context.ink),
                            const SizedBox(height: 6),
                            Text(
                              pair.$2,
                              style: TextStyle(
                                fontSize: 13,
                                color: context.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class Levels extends StatelessWidget {
  const Levels(this.person, {super.key});
  final Data person;
  @override
  Widget build(BuildContext context) {
    return Text(
      '账号等级 Lv.${person.n('accountLevel')}',
      style: TextStyle(
        color: context.sub,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage(this.person, {super.key});
  final Data person;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  Data? fresh;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final api = context.api;
    if (widget.person.s('id') == api.id) return;
    try {
      final info = await api.call("users/${urlPart(widget.person.s('id'))}");
      if (mounted) setState(() => fresh = info.item('person'));
    } on ClientError catch (e) {
      if (mounted && e.code != 404) context.notice(e.message);
    }
  }

  Future<void> options(Data p) async {
    final api = context.api;
    final id = p.s('id'), own = id == api.id;
    final action = await context.choose(
      own
          ? ['编辑资料', '我的二维码', '个人资料设置']
          : p.yes('official')
          ? ['查看通知', '分享名片', '举报']
          : [
              if (p.yes('friend')) '好友设置',
              p.yes('following') ? '取消关注' : '关注',
              '分享名片',
              p.yes('blocked') ? '移出黑名单' : '加入黑名单',
              '举报',
            ],
      destructive: {'加入黑名单', '举报'},
    );
    if (action == null || !mounted) return;
    switch (action) {
      case '编辑资料':
        await context.go(const EditProfilePage());
        break;
      case '我的二维码':
        await context.go(CodePage(p));
        break;
      case '个人资料设置':
        await context.go(const PrivacyPage());
        break;
      case '好友设置':
        await contactActions(context, p);
        break;
      case '关注':
      case '取消关注':
        await context.submit('contacts/$id', {
          'following': !p.yes('following'),
        });
        break;
      case '分享名片':
        await shareTo(context, {'kind': 'profile', 'target': id});
        break;
      case '查看通知':
        await openDialog(context, p);
        break;
      case '加入黑名单':
      case '移出黑名单':
        if (await context.confirm(
              '$action？',
              detail: p.yes('blocked')
                  ? '解除后可重新申请好友。'
                  : '双方好友关系会解除，对方也无法再发来消息。',
              danger: !p.yes('blocked'),
            ) &&
            mounted) {
          if (await context.submit('contacts/$id', {
                    'blocked': !p.yes('blocked'),
                  }) !=
                  null &&
              mounted) {
            context.back();
            return;
          }
        }
        break;
      case '举报':
        await report(context, 'user', id);
    }
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final id = widget.person.s('id'), own = api.id == id;
    final p = own
        ? api.me
        : api.user(id).isNotEmpty
        ? api.user(id)
        : fresh ?? widget.person;
    final prefs = p.item('profile');
    final tags = [
      for (final f in [
        'gender',
        'area',
        'birthday',
        'school',
        'profession',
        'tags',
      ])
        if (prefs.s(f).isNotEmpty && prefs.s(f) != '保密') prefs.s(f),
    ];
    final friend = p.yes('friend');
    return Scaffold(
      backgroundColor: context.canvas,
      body: ListView(
        padding: EdgeInsets.zero,
        physics: const BouncingScrollPhysics(),
        children: [
          ColoredBox(
            color: context.paper,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    SizedBox(
                      height: 225,
                      width: double.infinity,
                      child: Art(context.api.background(prefs.n('cover'))),
                    ),
                    Container(
                      height: 225,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.black45, Colors.transparent],
                        ),
                      ),
                    ),
                    SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Row(
                          children: [
                            Tool(
                              CI.chevron_back,
                              '返回',
                              () => context.back(),
                              color: white,
                            ),
                            const Spacer(),
                            if (own)
                              Tool(
                                CI.qrcode,
                                '我的二维码',
                                () => context.go(CodePage(p)),
                                color: white,
                              ),
                            Tool(
                              CI.ellipsis,
                              '更多资料操作',
                              () => options(p),
                              color: white,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 180, 18, 0),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Face(
                            p,
                            size: 84,
                            onTap: () => context.go(
                              PhotoPage(asset: p.s('avatarAsset')),
                            ),
                          ),
                          const Spacer(),
                          Tap(
                            onTap: () async {
                              if (own) {
                                await context.go(
                                  const VisitorsPage(likes: true),
                                );
                              } else {
                                if (await context.submit(
                                          'users/$id/like',
                                          {},
                                        ) !=
                                        null &&
                                    mounted) {
                                  await load();
                                }
                              }
                            },
                            padding: const EdgeInsets.all(8),
                            child: Row(
                              children: [
                                const Icon(
                                  CI.hand_thumbsup,
                                  size: 23,
                                  color: blue,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  p.s('likes', '0'),
                                  style: const TextStyle(color: blue),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(21, 10, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              nameOf(p),
                              style: TextStyle(
                                color: context.ink,
                                fontWeight: FontWeight.w600,
                                fontSize: 24,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (p.yes('official')) ...[
                            const SizedBox(width: 6),
                            const OfficialBadge(size: 18),
                          ],
                          const SizedBox(width: 8),
                          if (p.yes('starred'))
                            const Icon(
                              CI.star_fill,
                              size: 18,
                              color: Colors.amber,
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Tap(
                        onTap: () async {
                          await Clipboard.setData(
                            ClipboardData(text: p.s('number')),
                          );
                          if (context.mounted) context.notice('已复制 YOYO 号');
                        },
                        child: Text(
                          'YOYO 号：${p.s('number')}  ·  ${p.s('status')}',
                          style: TextStyle(color: context.sub, fontSize: 14),
                        ),
                      ),
                      if (p.s('note').isNotEmpty)
                        Text(
                          '昵称：${p.s('displayName')}',
                          style: TextStyle(color: context.sub),
                        ),
                      const SizedBox(height: 10),
                      Levels(p),
                      if (p.s('bio').isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          p.s('bio'),
                          style: TextStyle(fontSize: 15, color: context.ink),
                        ),
                      ],
                      if (tags.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          tags.join('  ·  '),
                          style: TextStyle(color: context.sub, fontSize: 14),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Block([
            Cell(
              own ? '我的空间' : 'TA 的空间',
              icon: CI.globe,
              iconColor: const Color(0xFFF9B129),
              onTap: () => context.go(FeedPage(person: p)),
            ),
            Cell(
              '相册',
              icon: CI.photo,
              iconColor: blue,
              onTap: () => context.go(AlbumPage(p)),
            ),
            if (own)
              Cell(
                '个性装扮',
                icon: CI.paintbrush,
                iconColor: Colors.deepPurpleAccent,
                onTap: () => context.go(const DressPage()),
              ),
            if (friend)
              Cell(
                '备注与分组',
                detail: p.s('label'),
                onTap: () => contactActions(context, p),
              ),
          ]),
          if (!own)
            Block([
              Cell(
                p.yes('following') ? '已关注' : '关注',
                icon: p.yes('following') ? CI.checkmark_circle : CI.plus_circle,
                iconColor: blue,
                onTap: () => optionsFollow(p),
              ),
            ]),
          const SizedBox(height: 25),
        ],
      ),
      bottomNavigationBar: ColoredBox(
        color: context.paper,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                if (own) ...[
                  Expanded(
                    child: Primary(
                      '编辑资料',
                      () => context.go(const EditProfilePage()),
                      secondary: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Primary(
                      '分享名片',
                      () => shareTo(context, {'kind': 'profile', 'target': id}),
                    ),
                  ),
                ] else if (p.yes('official'))
                  Row(
                    children: [
                      Expanded(
                        child: Primary(
                          '查看通知',
                          () => openDialog(context, p),
                          secondary: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Primary(
                          '分享名片',
                          () => shareTo(context, {
                            'kind': 'profile',
                            'target': id,
                          }),
                        ),
                      ),
                    ],
                  )
                else if (p.yes('blocked'))
                  Expanded(child: Primary('移出黑名单', () => options(p)))
                else ...[
                  Expanded(
                    child: Primary(
                      friend ? '音视频通话' : '加好友',
                      friend
                          ? () => callPerson(context, p)
                          : () => addFriend(context, p),
                      secondary: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Primary('发消息', () => openDialog(context, p))),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> optionsFollow(Data p) async {
    await context.submit('contacts/${p.s('id')}', {
      'following': !p.yes('following'),
    });
    if (mounted) await load();
  }
}

class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key});
  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  late final Data fields;
  late final Data profile;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    final me = context.api.me;
    fields = {
      for (final f in ['displayName', 'avatarAsset', 'bio']) f: me.s(f),
    };
    profile = {...me.item('profile')}
      ..remove('bubble')
      ..remove('frame');
  }

  Future<void> pick() async {
    final choice = await context.choose(['从手机相册选择', '拍照', '选择系统头像']);
    if (choice == null || !mounted) return;
    if (choice == '选择系统头像') {
      final i = await selectArt(context, 'face');
      if (i != null && mounted) {
        setState(
          () => fields['avatarAsset'] = context.api.option('face', i).s('code'),
        );
      }
    } else {
      final api = context.api;
      final file = await pickFile(
        context,
        'image',
        camera: choice == '拍照',
        avatar: true,
      );
      if (file == null || !mounted) return;
      setState(() => busy = true);
      final media = await context.attempt(() => api.upload(file, 'image'));
      if (mounted) {
        setState(() {
          busy = false;
          if (media != null) fields['avatarAsset'] = 'media/$media';
        });
      }
    }
  }

  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    final result = await context.submit('profile', {
      ...fields,
      'profile': profile,
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (result != null) context.back();
  }

  @override
  Widget build(BuildContext context) {
    Future<void> field(Data data, String key, String title, int max) async {
      final text = await context.ask(
        title,
        initial: data.s(key),
        limit: max,
        empty: key != 'displayName',
        lines: max > 60 ? 3 : 1,
      );
      if (text != null && mounted) setState(() => data[key] = text);
    }

    return PageList(
      '编辑资料',
      [
        Block([
          Cell('头像', tail: Face(fields, size: 52), onTap: pick),
          Cell(
            '昵称',
            detail: fields.s('displayName'),
            onTap: () => field(fields, 'displayName', '昵称', 24),
          ),
          Cell(
            '个性签名',
            detail: fields.s('bio'),
            onTap: () => field(fields, 'bio', '个性签名', 120),
          ),
          Cell(
            '资料卡背景',
            tail: Art(
              context.api.background(profile.n('cover')),
              size: 52,
              radius: 8,
            ),
            onTap: () async {
              final index = await selectArt(context, 'cover');
              if (index != null && mounted) {
                setState(() => profile['cover'] = index);
              }
            },
          ),
        ]),
        Block([
          Cell(
            '性别',
            detail: profile.s('gender', '保密'),
            onTap: () async {
              final value = await context.choose(['男', '女', '保密']);
              if (mounted && value != null) {
                setState(() => profile['gender'] = value);
              }
            },
          ),
          Cell(
            '生日',
            detail: profile.s('birthday', '未填写'),
            onTap: () async {
              final pick = await pickDay(
                context,
                firstDate: DateTime(1900),
                lastDate: DateTime.now(),
                initialDate:
                    DateTime.tryParse(profile.s('birthday')) ?? DateTime(2000),
              );
              if (mounted && pick != null) {
                setState(
                  () => profile['birthday'] = pick.toIso8601String().substring(
                    0,
                    10,
                  ),
                );
              }
            },
            onLongPress: () => setState(() => profile['birthday'] = ''),
          ),
          for (final f in [
            ('area', '所在地', 40),
            ('school', '学校', 40),
            ('profession', '职业', 35),
            ('tags', '兴趣爱好', 60),
          ])
            Cell(
              f.$2,
              detail: profile.s(f.$1, '未填写'),
              onTap: () => field(profile, f.$1, f.$2, f.$3),
            ),
        ], footer: '资料卡信息将对其他用户展示。长按生日可清除。'),
      ],
      trailing: [LinkText('完成', busy ? null : save, bold: true)],
    );
  }
}

Future<void> wallpaper(BuildContext context) async {
  final pick = await context.choose(['系统默认', '选择背景']);
  if (pick == null || !context.mounted) return;
  final index = pick == '系统默认' ? -1 : await selectArt(context, 'cover');
  if (index != null && context.mounted) {
    await context.attempt(() => context.api.preference({'wallpaper': index}));
  }
}

class FriendsPage extends StatelessWidget {
  const FriendsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final friends = context.app.friends;
    return PageList(
      '我的好友',
      [
        if (friends.isEmpty)
          const Empty('暂时还没有好友')
        else
          for (final p in friends)
            PersonRow(p, onLongPress: () => contactActions(context, p)),
      ],
      trailing: [
        Tool(CI.person_badge_plus, '添加好友', () => context.go(const AddPage())),
      ],
    );
  }
}

class VisitorsPage extends StatelessWidget {
  const VisitorsPage({super.key, this.likes = false});
  final bool likes;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: Header(likes ? '赞过我的人' : '我的粉丝'),
    body: Fetch('profile/visitors', (ctx, data, refresh) {
      final list = data
          .list('data')
          .where((r) => likes ? r.n('likes') > 0 : r.yes('follower'));
      return RefreshIndicator.adaptive(
        onRefresh: refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (list.isEmpty) const Empty('暂无记录', icon: CI.heart),
            for (final row in list)
              PersonRow(
                row.item('person'),
                sub: likes ? '赞了 ${row.n('likes')} 次' : null,
              ),
          ],
        ),
      );
    }),
  );
}

Future<void> themeChoice(BuildContext context) async {
  const choices = {'跟随系统': 'system', '日间模式': 'light', '夜间模式': 'dark'};
  final value = await context.choose(choices.keys.toList(), title: '主题模式');
  if (value != null && context.mounted) {
    await context.attempt(
      () => context.api.preference({'theme': choices[value]}),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    return PageList('设置', [
      Block([
        PersonRow(
          api.me,
          sub: 'YOYO 号：${api.me.s('number')}',
          tail: const Icon(CI.chevron_right, size: 16, color: faint),
          onTap: () => context.go(const EditProfilePage()),
        ),
      ]),
      Block([
        Cell('账号管理', onTap: () => context.go(const AccountPage())),
        Cell('账号安全', onTap: () => context.go(const DevicesPage())),
        Cell('隐私', onTap: () => context.go(const PrivacyPage())),
      ]),
      Block([
        Cell('消息通知', onTap: () => context.go(const NotificationsPage())),
        Cell('通用', onTap: () => context.go(const GeneralPage())),
        Cell('辅助功能', onTap: () => context.go(const AccessPage())),
        Cell('聊天背景', onTap: () => wallpaper(context)),
      ]),
      Block([
        Cell('帮助与反馈', onTap: () => report(context, 'feedback', api.id)),
        Cell('关于 YOYO', onTap: () => context.go(const AboutPage())),
      ]),
      Block([
        Cell('退出登录', arrow: false, danger: true, onTap: () => logout(context)),
      ]),
    ]);
  }
}

Future<void> logout(BuildContext context) async {
  if (!await context.confirm('退出当前账号？', action: '退出登录', danger: true) ||
      !context.mounted) {
    return;
  }
  await context.attempt(() => context.api.signOut());
}

class AccountPage extends StatelessWidget {
  const AccountPage({super.key});
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    return PageList('账号管理', [
      Block([
        PersonRow(
          api.me,
          sub: '当前账号 · ${api.me.s('number')}',
          tail: const Icon(CI.check_mark_circled_solid, color: green),
        ),
      ]),
      Block([
        if (api.local)
          Cell(
            '切换体验账号',
            onTap: () async {
              final id = await sandboxAccount(context);
              if (!context.mounted || id == null || id == api.id) return;
              await context.attempt(() async {
                await api.signOut();
                await api.authenticate('sandbox', {'id': id});
              });
            },
          ),
        Cell('登录设备管理', onTap: () => context.go(const DevicesPage())),
        Cell('退出登录', danger: true, onTap: () => logout(context)),
      ]),
    ]);
  }
}

class DevicesPage extends StatelessWidget {
  const DevicesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    return PageList('账号与安全', [
      Block([
        Cell('YOYO 号', detail: api.me.s('number')),
        if (!api.me.yes('demo')) Cell('绑定邮箱', detail: api.me.s('email')),
        if (!api.me.yes('demo'))
          Cell(
            '修改密码',
            onTap: () async {
              final old = await context.ask(
                '请输入原密码',
                limit: 128,
                obscure: true,
              );
              if (old == null || !context.mounted) return;
              final next = await context.ask(
                '设置新密码',
                limit: 128,
                obscure: true,
                hint: '至少 8 位',
              );
              if (next != null && context.mounted) {
                await context.submit('auth/password', {
                  'oldPassword': old,
                  'password': next,
                }, '密码已修改，其他设备已下线');
              }
            },
          ),
      ]),
      Block([
        Fetch(
          'auth/devices',
          (ctx, data, refresh) => Column(
            children: [
              for (final device in data.list('data'))
                Cell(
                  device.s('device'),
                  icon: CI.device_phone_portrait,
                  subtitle:
                      '最近使用 ${shortTime(device.s('lastUsed'), full: true)}',
                  arrow: false,
                  tail: device.yes('current')
                      ? const Text('本机', style: TextStyle(color: green))
                      : LinkText('下线', () async {
                          if (!await context.confirm(
                                '移除该设备？',
                                detail: '这台设备需要重新登录。',
                                danger: true,
                              ) ||
                              !context.mounted) {
                            return;
                          }
                          if (await context.submit(
                                'auth/devices/${device.s('id')}/revoke',
                              ) !=
                              null) {
                            await refresh();
                          }
                        }, color: red),
                ),
            ],
          ),
        ),
      ], label: '登录设备管理'),
      if (!api.me.yes('demo'))
        Block([
          Cell(
            '申请注销账号',
            danger: true,
            onTap: () async {
              if (await context.confirm(
                    '提交账号注销申请？',
                    detail: '将提交人工核对申请，账号与数据不会立即删除。',
                    action: '提交申请',
                    danger: true,
                  ) &&
                  context.mounted) {
                await context.submit('reports', {
                  'target': api.id,
                  'kind': 'account',
                  'body': '申请注销账号及删除数据',
                }, '已提交注销申请');
              }
            },
          ),
        ]),
    ]);
  }
}

class PrefToggle extends StatelessWidget {
  const PrefToggle(
    this.title,
    this.name, {
    super.key,
    this.sub,
    this.initial = true,
  });
  final String title, name;
  final bool initial;
  final String? sub;
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    return SwitchCell(
      title,
      api.settings[name] as bool? ?? initial,
      (enabled) => context.attempt(() => api.preference({name: enabled})),
      subtitle: sub,
    );
  }
}

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final blocked = api.data.list('users').where((v) => v.yes('blocked'));
    return PageList('隐私', [
      const Block([
        PrefToggle('允许通过昵称找到我', 'searchable'),
        PrefToggle('允许加我为好友', 'requests'),
        PrefToggle('向好友展示在线状态', 'showStatus'),
      ]),
      Block([
        SwitchCell(
          '只接收好友私聊',
          api.settings.s('direct') == 'friends',
          (enabled) => context.attempt(
            () => api.preference({'direct': enabled ? 'friends' : 'all'}),
          ),
        ),
        const PrefToggle('展示正在输入状态', 'typing'),
        const PrefToggle('展示已读状态', 'readReceipts'),
      ]),
      Block([
        if (blocked.isEmpty)
          const Cell('暂无黑名单用户')
        else
          for (final p in blocked)
            PersonRow(
              p,
              status: false,
              tail: LinkText(
                '移出',
                () =>
                    context.submit('contacts/${p.s('id')}', {'blocked': false}),
              ),
            ),
      ], label: '黑名单'),
    ]);
  }
}

class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key});
  @override
  Widget build(BuildContext context) => const PageList('消息通知', [
    Block([
      PrefToggle('接收新消息提醒', 'notifications'),
      PrefToggle('显示消息内容', 'details'),
      PrefToggle('声音', 'sound'),
      PrefToggle('振动', 'vibrate'),
    ], footer: '设置应用内的通知提醒。好友或群聊可在聊天设置中单独开启消息免打扰。'),
  ]);
}

class GeneralPage extends StatelessWidget {
  const GeneralPage({super.key});
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    return PageList('通用', [
      Block([
        Cell('主题模式', onTap: () => themeChoice(context)),
        Cell('字体大小', onTap: () => fontChoice(context)),
        Cell('主页底部导航栏设置', onTap: () => context.go(const DiscoverySettings())),
      ]),
      Block([
        Cell(
          '清空搜索历史',
          onTap: () async {
            if (!await context.confirm('清空当前账号的搜索历史？', danger: true)) return;
            final p = await SharedPreferences.getInstance();
            await p.remove('search.${api.id}');
            if (context.mounted) context.notice('已清空');
          },
        ),
        Cell(
          '清理缓存',
          onTap: () async {
            if (!await context.confirm(
                  '清理本机临时图片和下载缓存？',
                  detail: '聊天记录不受影响。',
                  danger: true,
                ) ||
                !context.mounted) {
              return;
            }
            await context.attempt(() async {
              PaintingBinding.instance.imageCache.clear();
              final dir = Directory(
                '${(await getTemporaryDirectory()).path}/yoyo/${api.id}',
              );
              if (await dir.exists()) await dir.delete(recursive: true);
              return true;
            }, success: '缓存已清理');
          },
        ),
        Cell(
          '导出聊天记录',
          subtitle: '导出本机缓存的最近 90 天消息和未送达消息',
          onTap: () => exportChatArchive(context),
        ),
        Cell(
          '导入聊天记录',
          subtitle: '从另一台设备恢复 YOYO 导出的记录',
          onTap: () => importChatArchive(context),
        ),
      ]),
    ]);
  }
}

Future<void> exportChatArchive(BuildContext context) async {
  if (!await context.confirm(
        '导出聊天记录？',
        detail: '导出文件包含聊天原文和未送达消息，请只分享给自己的设备并妥善保管。',
        action: '继续导出',
      ) ||
      !context.mounted) {
    return;
  }
  await context.attempt(() async {
    final archive = await context.api.localStore.exportArchive();
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/yoyo-chat-export-${DateTime.now().millisecondsSinceEpoch}.json',
    );
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(archive),
      flush: true,
    );
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        title: 'YOYO 聊天记录',
        subject: 'YOYO 聊天记录导出',
        files: [XFile(file.path, mimeType: 'application/json')],
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }, success: '聊天记录已准备好');
}

Future<void> importChatArchive(BuildContext context) async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['json'],
  );
  if (picked.isEmpty || !context.mounted) return;
  final file = picked.first;
  final path = file.path;
  if (path == null) {
    context.notice('无法读取导出文件');
    return;
  }
  try {
    final raw = await File(path).readAsString();
    final archive = object(jsonDecode(raw));
    final owner = archive.s('account');
    if (owner.isNotEmpty && owner != context.api.id) {
      context.notice('这个导出文件不属于当前账号');
      return;
    }
    if (!await context.confirm(
          '导入聊天记录？',
          detail: '导入会合并本机缓存，不会删除服务器上的内容。',
          action: '继续导入',
        ) ||
        !context.mounted) {
      return;
    }
    await context.attempt(() async {
      await context.api.localStore.importArchive(archive);
      final snapshot = await context.api.localStore.readSnapshot();
      if (snapshot != null) {
        context.api.data = snapshot;
        context.api.emit();
      }
    }, success: '聊天记录已导入');
  } catch (_) {
    if (context.mounted) context.notice('导出文件格式不正确');
  }
}

Future<void> fontChoice(BuildContext context) async {
  const options = {'小': .9, '标准': 1.0, '大': 1.15, '特大': 1.3, '关怀模式': 1.5};
  final result = await context.choose(options.keys.toList(), title: '字体大小');
  if (result != null && context.mounted) {
    await context.attempt(
      () => context.api.preference({'font': options[result]}),
    );
  }
}

class AccessPage extends StatelessWidget {
  const AccessPage({super.key});
  @override
  Widget build(BuildContext context) => PageList('辅助功能', [
    Block([
      Cell('字体大小', onTap: () => fontChoice(context)),
      Cell('主页底部导航栏设置', onTap: () => context.go(const DiscoverySettings())),
      Cell('系统权限管理', onTap: openAppSettings),
    ]),
  ]);
}

class DiscoverySettings extends StatelessWidget {
  const DiscoverySettings({super.key});
  @override
  Widget build(BuildContext context) => PageList('主页底部导航栏设置', [
    const Block([
      Cell('消息', detail: '常驻'),
      Cell('联系人', detail: '常驻'),
      Cell('空间', detail: '常驻'),
    ]),
  ]);
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});
  @override
  Widget build(BuildContext context) => PageList('关于 YOYO', [
    const SizedBox(height: 45),
    const Center(child: Art('brand/0', size: 96, radius: 28)),
    const SizedBox(height: 16),
    const Center(
      child: Text(
        'YOYO',
        style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700),
      ),
    ),
    const SizedBox(height: 25),
    Block([
      FutureBuilder<PackageInfo>(
        future: PackageInfo.fromPlatform(),
        builder: (context, snapshot) {
          final v = snapshot.data?.version;
          return Cell(
            '当前版本',
            detail: v == null
                ? '—'
                : context.app.sandbox
                ? '$v 体验版'
                : v,
          );
        },
      ),
      for (final page in [('about', '应用介绍'), ('help', '常见问题')])
        if (context.app.config.s(page.$1).trim().isNotEmpty)
          Cell(
            page.$2,
            onTap: () => context.go(
              PageList(page.$2, [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: SelectableText(
                    context.api.config.s(page.$1),
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.55,
                      color: context.ink,
                    ),
                  ),
                ),
              ]),
            ),
          ),
      Cell('帮助与反馈', onTap: () => report(context, 'feedback', context.api.id)),
    ]),
  ]);
}
