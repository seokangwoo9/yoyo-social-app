part of 'main.dart';

class PersonRow extends StatelessWidget {
  const PersonRow(
    this.person, {
    super.key,
    this.onTap,
    this.tail,
    this.sub,
    this.onLongPress,
    this.status = true,
    this.size = 44,
  });
  final Data person;
  final VoidCallback? onTap, onLongPress;
  final Widget? tail;
  final String? sub;
  final bool status;
  final double size;
  @override
  Widget build(BuildContext context) {
    final state = person.s('status', '离线');
    return Cell(
      nameOf(person),
      leading: Face(person, size: size),
      titleWidget: officialName(person),
      subtitle: sub ?? (status ? '[$state] ${person.s('bio')}' : null),
      tail: tail,
      arrow: false,
      divider: false,
      height: 64,
      onLongPress: onLongPress,
      onTap: onTap ?? () => showProfile(context, person),
    );
  }
}

class ContactsTab extends StatefulWidget {
  const ContactsTab({super.key});
  @override
  State<ContactsTab> createState() => _ContactsTabState();
}

class _ContactsTabState extends State<ContactsTab> {
  int current = 0;
  final opened = <String>{};
  @override
  Widget build(BuildContext context) {
    final a = context.app;
    final friends = a.friends;
    final labels = [
      '特别关心',
      '我的好友',
      ...a.data.list('labels').map((e) => e.s('label')),
    ];
    final groups = a.groups;
    final buckets = <Map<String, List<Data>>>[
      {
        for (final label in labels)
          label: friends
              .where(
                (p) =>
                    label == '特别关心' ? p.yes('starred') : p.s('label') == label,
              )
              .toList(),
      },
      {
        '我创建的群聊': groups.where((g) => g.s('role') == 'owner').toList(),
        '我管理的群聊': groups.where((g) => g.s('role') == 'admin').toList(),
        '我加入的群聊': groups.where((g) => g.s('role') == 'member').toList(),
      },
    ].elementAt(current == 0 ? 0 : 1);
    return RefreshIndicator.adaptive(
      onRefresh: a.refresh,
      child: ListView(
        padding: EdgeInsets.zero,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        children: [
          SearchBarButton(() => context.go(const SearchPage(filter: '联系人'))),
          Cell(
            '新朋友',
            height: 49,
            tail: Dot(a.requests.length),
            onTap: () => context.go(const RequestsPage()),
          ),
          Cell(
            '群通知',
            height: 49,
            divider: false,
            tail: Dot(a.groupRequests.length),
            onTap: () => context.go(const RequestsPage(groups: true)),
          ),
          Container(height: 8, color: context.canvas),
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 6),
            child: Row(
              children: [
                for (final pair in ['好友', '群聊', '设备', '关注'].asMap().entries)
                  Flexible(
                    child: Tap(
                      onTap: () => setState(() => current = pair.key),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            const SizedBox(height: 13),
                            Text(
                              pair.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: current == pair.key
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                color: current == pair.key
                                    ? context.ink
                                    : context.sub,
                              ),
                            ),
                            const SizedBox(height: 7),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 170),
                              width: current == pair.key ? 19 : 0,
                              height: 3,
                              decoration: BoxDecoration(
                                color: blue,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const Spacer(),
                if (current == 0)
                  Tool(
                    CI.list_bullet,
                    '分组管理',
                    () => context.go(const LabelPage()),
                    color: context.sub,
                    size: 20,
                  ),
                if (current == 1)
                  Tool(
                    CI.plus_circle,
                    '创建群聊',
                    () => context.go(const CreateGroupPage()),
                    color: context.sub,
                    size: 20,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (current <= 1) ...[
            for (final bucket in buckets.entries) ...[
              Tap(
                onLongPress: current == 0
                    ? () => context.go(const LabelPage())
                    : null,
                onTap: () => setState(() {
                  if (!opened.add(bucket.key)) opened.remove(bucket.key);
                }),
                padding: const EdgeInsets.symmetric(horizontal: 15),
                child: SizedBox(
                  height: 50,
                  child: Row(
                    children: [
                      AnimatedRotation(
                        turns: opened.contains(bucket.key) ? .25 : 0,
                        duration: const Duration(milliseconds: 120),
                        child: Icon(
                          CI.arrowtriangle_right_fill,
                          color: context.sub,
                          size: 11,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          bucket.key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 16, color: context.ink),
                        ),
                      ),
                      Text(
                        current == 0
                            ? '${bucket.value.where((v) => v.s('status') != '离线').length}/${bucket.value.length}'
                            : '${bucket.value.length}',
                        style: TextStyle(color: context.sub, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
              if (opened.contains(bucket.key)) ...[
                for (final row in bucket.value)
                  if (current == 0)
                    PersonRow(
                      row,
                      onLongPress: () => contactActions(context, row),
                    )
                  else
                    GroupRow(row),
                if (bucket.value.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: Text(
                        '暂无${current == 0 ? '好友' : '群聊'}',
                        style: TextStyle(color: context.sub, fontSize: 13),
                      ),
                    ),
                  ),
              ],
            ],
            if (current == 1)
              LinkText('创建群聊', () => context.go(const CreateGroupPage())),
          ] else if (current == 2) ...[
            Cell(
              '我的电脑',
              leading: const IconTile(
                CI.desktopcomputer,
                blue,
                round: true,
                size: 43,
              ),
              subtitle: '同一账号登录后互传文件',
              onTap: () => openDialog(context, a.me),
            ),
            Cell(
              '登录设备管理',
              icon: CI.device_phone_portrait,
              onTap: () => context.go(const DevicesPage()),
            ),
          ] else ...[
            Cell(
              '我的粉丝',
              icon: CI.heart,
              detail: a.me.s('followers', '0'),
              onTap: () => context.go(const VisitorsPage()),
            ),
            for (final row
                in a.data.list('users').where((v) => v.yes('following')))
              PersonRow(row),
            if (!a.data.list('users').any((v) => v.yes('following')))
              const Empty('还没有关注的人', icon: CI.person_2),
          ],
          const SizedBox(height: 35),
        ],
      ),
    );
  }
}

class LabelPage extends StatelessWidget {
  const LabelPage({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.app;
    Future<void> rename([String? label]) async {
      final name = await context.ask(
        label == null ? '添加分组' : '重命名分组',
        initial: label ?? '',
        limit: 16,
      );
      if (context.mounted && name != null && name != label) {
        await context.submit('contacts/labels', {
          'label': label ?? name,
          if (label != null) 'rename': name,
        });
      }
    }

    return PageList('分组管理', [
      Block([
        Cell(
          '添加分组',
          icon: CI.plus_circle_fill,
          iconColor: blue,
          onTap: () => rename(),
          arrow: false,
        ),
      ]),
      Block([
        const Cell('我的好友', detail: '默认分组'),
        for (final row in a.data.list('labels'))
          Cell(
            row.s('label'),
            onTap: () => rename(row.s('label')),
            tail: Tool(CI.minus_circle, '删除分组', () async {
              if (await context.confirm(
                    '删除这个分组？',
                    detail: '其中的好友将移至「我的好友」。',
                    danger: true,
                  ) &&
                  context.mounted) {
                await context.submit('contacts/labels', {
                  'label': row.s('label'),
                  'remove': true,
                });
              }
            }, color: red),
            arrow: false,
          ),
      ]),
    ]);
  }
}

Future<void> contactActions(BuildContext context, Data person) async {
  final api = context.api;
  final action = await context.choose(
    [
      '发消息',
      '修改备注',
      '移动至分组',
      person.yes('starred') ? '取消特别关心' : '设为特别关心',
      '删除好友',
    ],
    title: nameOf(person),
    destructive: {'删除好友'},
  );
  if (!context.mounted || action == null) return;
  final path = 'contacts/${person.s('id')}';
  switch (action) {
    case '发消息':
      await openDialog(context, person);
      break;
    case '修改备注':
      final note = await context.ask(
        '修改备注',
        hint: person.s('displayName'),
        initial: person.s('note'),
        limit: 32,
        empty: true,
      );
      if (note != null && context.mounted) {
        await context.submit(path, {'note': note});
      }
      break;
    case '移动至分组':
      final label = await context.choose([
        '我的好友',
        ...api.data.list('labels').map((v) => v.s('label')),
        '新建分组',
      ], title: '选择分组');
      if (label == null || !context.mounted) return;
      if (label == '新建分组') {
        final text = await context.ask('新建分组', limit: 16);
        if (!context.mounted ||
            text == null ||
            await context.submit('contacts/labels', {'label': text}) == null) {
          return;
        }
        if (context.mounted) await context.submit(path, {'label': text});
      } else {
        await context.submit(path, {'label': label});
      }
      break;
    case '删除好友':
      if (await context.confirm(
            '删除好友「${nameOf(person)}」？',
            detail: '双方将从彼此好友列表中移除。',
            action: '删除',
            danger: true,
          ) &&
          context.mounted) {
        await context.submit(path, {'remove': true}, '已删除好友');
      }
      break;
    default:
      await context.submit(path, {'starred': !person.yes('starred')});
  }
}

Future<void> addFriend(BuildContext context, Data person) async {
  final api = context.api;
  final text = await context.ask(
    '申请添加好友',
    hint: '验证消息',
    initial: '我是${api.me.s('displayName')}',
    limit: 100,
    empty: true,
    action: '发送',
  );
  if (context.mounted && text != null) {
    await context.submit('contacts/request', {
      'peer': person.s('id'),
      'note': text,
    }, '好友申请已发送');
  }
}

class RequestsPage extends StatelessWidget {
  const RequestsPage({super.key, this.groups = false});
  final bool groups;
  @override
  Widget build(BuildContext context) {
    final a = context.app;
    final all = a.data
        .list(groups ? 'groupRequests' : 'requests')
        .where((r) => r.s('state') != 'cancelled')
        .toList();
    return Scaffold(
      backgroundColor: context.canvas,
      appBar: Header(
        groups ? '群通知' : '新朋友',
        trailing: [
          LinkText(
            groups ? '找群' : '加好友',
            () => context.go(AddPage(groups: groups)),
          ),
        ],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: a.refresh,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (all.isEmpty) Empty(groups ? '暂无群通知' : '暂无好友申请', icon: CI.bell),
            for (final r in all)
              Builder(
                builder: (ctx) {
                  final p = r.item('person');
                  final incoming = groups
                      ? r.yes('actionable')
                      : r.s('recipient') == a.id;
                  final pending = r.s('state') == 'pending';
                  final path = groups
                      ? 'group-requests/${r.s('id')}'
                      : 'contacts/requests/${r.s('id')}';
                  final caption = groups
                      ? r['inviter'] != null
                            ? '邀请你加入「${r.s('title')}」'
                            : '申请加入「${r.s('title')}」'
                      : incoming
                      ? '申请添加你为好友'
                      : '已发送好友申请';
                  return Block([
                    PersonRow(
                      p,
                      sub: [
                        caption,
                        if (r.s('note').isNotEmpty) r.s('note'),
                      ].join('\n'),
                      tail: pending && incoming
                          ? null
                          : Text(
                              switch (r.s('state')) {
                                'accepted' => '已同意',
                                'rejected' => '已拒绝',
                                _ => '等待验证',
                              },
                              style: const TextStyle(
                                fontSize: 13,
                                color: muted,
                              ),
                            ),
                    ),
                    if (incoming && pending)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          LinkText(
                            '拒绝',
                            () => context.submit(path, {'accept': false}),
                            color: context.sub,
                          ),
                          LinkText('同意', () async {
                            String? note = '';
                            if (!groups) {
                              note = await context.ask(
                                '同意好友申请',
                                hint: '设置备注（选填）',
                                empty: true,
                                action: '完成',
                                limit: 32,
                              );
                            }
                            if (note != null && context.mounted) {
                              await context.submit(path, {
                                'accept': true,
                                'note': note,
                              }, '已同意');
                            }
                          }, bold: true),
                          const SizedBox(width: 8),
                        ],
                      ),
                  ]);
                },
              ),
          ],
        ),
      ),
    );
  }
}

class GroupRow extends StatelessWidget {
  const GroupRow(this.group, {super.key, this.onTap});
  final Data group;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final joined = context.app.thread(group.s('id'));
    return Cell(
      group.s('title'),
      leading: Face(group, size: 45),
      arrow: false,
      divider: false,
      subtitle: '${group.s('count')} 人  ·  ${group.s('number')}',
      onTap:
          onTap ??
          () => joined.isNotEmpty
              ? openChat(context, joined)
              : joinGroup(context, group),
      tail: joined.isNotEmpty
          ? null
          : const Text('加入', style: TextStyle(color: blue, fontSize: 14.5)),
    );
  }
}

Future<void> joinGroup(BuildContext context, Data g) async {
  final id = g.s('id');
  final approval = g.s('access') == 'approval';
  String? note;
  if (approval) {
    note = await context.ask(
      '申请加入${g.s('title')}',
      hint: '填写验证信息',
      limit: 100,
      empty: true,
      action: '申请',
    );
  } else {
    note =
        (await context.confirm(
          '加入「${g.s('title')}」？',
          detail: g.s('description'),
          action: '加入',
        )
        ? ''
        : null);
  }
  if (!context.mounted || note == null) return;
  final res = await context.submit('groups/$id/join', {'note': note});
  if (res == null || !context.mounted) return;
  if (res.yes('joined')) {
    await openChat(context, context.api.thread(id));
  } else {
    context.notice('已提交申请，等待群管理员审核');
  }
}

class CreateGroupPage extends StatefulWidget {
  const CreateGroupPage({super.key, this.invite});
  final String? invite;
  @override
  State<CreateGroupPage> createState() => _CreateGroupPageState();
}

class _CreateGroupPageState extends State<CreateGroupPage> {
  final selected = <String>{};
  final title = TextEditingController(), filter = TextEditingController();
  Set<String> existing = {};
  late int cover = context.api.options('cover').firstOrNull?.n('id') ?? 0;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    if (widget.invite != null) load();
  }

  Future<void> load() async {
    final result = await context.attempt(
      () => context.api.call('groups/${widget.invite}'),
    );
    if (result != null && mounted) {
      setState(
        () => existing = result.list('members').map((p) => p.s('id')).toSet(),
      );
    }
  }

  @override
  void dispose() {
    title.dispose();
    filter.dispose();
    super.dispose();
  }

  Future<void> done() async {
    if (busy) return;
    final api = context.api;
    if (widget.invite != null && selected.isEmpty) {
      context.notice('请选择好友');
      return;
    }
    final name = title.text.trim().isNotEmpty
        ? title.text.trim()
        : [
            api.me.s('displayName'),
            ...selected.take(3).map((id) => nameOf(api.user(id))),
          ].join('、');
    if (widget.invite == null &&
        selected.isEmpty &&
        title.text.trim().isEmpty) {
      context.notice('请填写名称或选择好友');
      return;
    }
    setState(() => busy = true);
    final Data? result;
    if (widget.invite != null) {
      result = await context.submit('groups/${widget.invite}/invite', {
        'members': selected.toList(),
      }, '群邀请已发送');
    } else {
      result = await context.submit('groups', {
        'title': name.characters.take(40).toString(),
        'avatar': context.api.option('cover', cover).s('code'),
        'kind': 'group',
        'access': 'approval',
        'members': selected.toList(),
      });
    }
    if (!mounted) return;
    setState(() => busy = false);
    if (result == null) return;
    if (widget.invite != null) {
      context.back();
      return;
    }
    final thread = api.thread(result.s('id'));
    Navigator.of(
      context,
    ).pushReplacement(CupertinoPageRoute(builder: (_) => ChatPage(thread)));
  }

  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final friends = api.friends
        .where((v) => matches(filter.text, v) && !existing.contains(v.s('id')))
        .toList();
    return Scaffold(
      backgroundColor: context.canvas,
      appBar: Header(
        widget.invite != null ? '邀请好友' : '创建群聊',
        trailing: [
          LinkText(
            '完成${selected.isEmpty ? '' : '(${selected.length})'}',
            busy ? null : done,
            bold: true,
          ),
        ],
      ),
      body: Column(
        children: [
          if (widget.invite == null)
            Block([
              Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(13, 10, 0, 10),
                    child: Tap(
                      label: '选择头像',
                      onTap: () async {
                        final next = await selectArt(context, 'cover');
                        if (next != null && mounted) {
                          setState(() => cover = next);
                        }
                      },
                      child: Art(
                        context.api.option('cover', cover).s('code'),
                        size: 48,
                        radius: 24,
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      maxLength: 40,
                      controller: title,
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: '群聊名称（可选）',
                      ),
                    ),
                  ),
                ],
              ),
            ]),
          Padding(
            padding: const EdgeInsets.all(14),
            child: CupertinoSearchTextField(
              controller: filter,
              placeholder: '搜索好友',
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(
            child: ColoredBox(
              color: context.paper,
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  if (friends.isEmpty)
                    const Empty('没有可选择的好友', icon: CI.person_2),
                  for (final friend in friends)
                    PersonRow(
                      friend,
                      status: false,
                      tail: Icon(
                        selected.contains(friend.s('id'))
                            ? CI.checkmark_circle_fill
                            : CI.circle,
                        color: selected.contains(friend.s('id')) ? blue : faint,
                      ),
                      onTap: () => setState(() {
                        if (!selected.add(friend.s('id'))) {
                          selected.remove(friend.s('id'));
                        }
                      }),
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

class MembersPage extends StatefulWidget {
  const MembersPage(
    this.thread, {
    super.key,
    this.pick = false,
    this.filter = false,
  });
  final Data thread;
  final bool pick, filter;
  @override
  State<MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends State<MembersPage> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final api = context.app, t = api.thread(widget.thread.s('id'));
    final owner = t.s('role') == 'owner',
        admin = owner || t.s('role') == 'admin';
    final path = 'groups/${t.s('id')}';
    return Scaffold(
      backgroundColor: context.canvas,
      appBar: Header(
        widget.filter
            ? '选择群成员'
            : widget.pick
            ? '选择提醒的人'
            : '群成员 (${t.n('count')})',
        trailing: [
          if (!widget.pick)
            Tool(
              CI.person_badge_plus,
              '邀请好友',
              () => context.go(CreateGroupPage(invite: t.s('id'))),
            ),
        ],
      ),
      body: Fetch(
        path,
        (context, data, refresh) => ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: CupertinoSearchTextField(
                placeholder: '搜索成员',
                onChanged: (s) => setState(() => q = s),
              ),
            ),
            if (admin && widget.pick && !widget.filter)
              Cell(
                '全体成员',
                icon: CI.person_2,
                onTap: () => context.back({'id': 'all', 'title': '全体成员'}),
              ),
            for (final row
                in data
                    .list('members')
                    .where(
                      (m) =>
                          matches(q, m.item('person')) ||
                          m.s('nickname').contains(q),
                    ))
              Builder(
                builder: (ctx) {
                  final peer = row.item('person');
                  final canEdit =
                      admin &&
                      row.s('role') != 'owner' &&
                      (owner || row.s('role') == 'member') &&
                      peer.s('id') != api.id;
                  final label = switch (row.s('role')) {
                    'owner' => '群主',
                    'admin' => '管理员',
                    _ => '群成员',
                  };
                  Future<void> manage() async {
                    final actions = <String, String>{
                      row.yes('silenced') ? '解除禁言' : '禁言': row.yes('silenced')
                          ? 'unmute'
                          : 'mute',
                      if (owner)
                        row.s('role') == 'admin' ? '取消管理员' : '设为管理员':
                            row.s('role') == 'admin' ? 'member' : 'admin',
                      if (owner) '转让群主': 'transfer',
                      '移出群聊': 'remove',
                    };
                    final action = await context.choose(
                      actions.keys.toList(),
                      title: nameOf(peer),
                      destructive: {'移出群聊', '转让群主'},
                    );
                    if (!context.mounted || action == null) return;
                    if (['移出群聊', '转让群主'].contains(action) &&
                        !await context.confirm(
                          '$action？',
                          detail: nameOf(peer),
                          action: '确定',
                          danger: true,
                        )) {
                      return;
                    }
                    if (!context.mounted) return;
                    if (await context.submit('$path/member', {
                              'peer': peer.s('id'),
                              'action': actions[action],
                            }) !=
                            null &&
                        context.mounted) {
                      await refresh();
                    }
                  }

                  return PersonRow(
                    peer,
                    sub: [
                      label,
                      if (row.s('nickname').isNotEmpty) row.s('nickname'),
                      if (row.yes('silenced')) '已禁言',
                    ].join(' · '),
                    onTap: widget.pick
                        ? () => context.back({
                            ...peer,
                            if (row.s('nickname').isNotEmpty)
                              'title': row.s('nickname'),
                          })
                        : null,
                    tail: canEdit && !widget.pick
                        ? Tool(CI.ellipsis, '管理成员', manage)
                        : null,
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
