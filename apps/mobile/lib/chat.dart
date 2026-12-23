part of 'main.dart';

Future<void> openDialog(BuildContext context, Data person) async {
  final id = person.s('id'), a = context.api;
  final thread = a.conversations
      .where((t) => id == a.id ? t.s('kind') == 'self' : t.s('peerId') == id)
      .firstOrNull;
  if (thread != null) {
    await openChat(context, thread);
    return;
  }
  final key = await context.attempt(() => a.dialog(id));
  if (key != null && context.mounted) await openChat(context, a.thread(key));
}

Future<void> openChat(BuildContext context, Data thread, {int? jump}) async {
  if (thread.s('id').isEmpty) {
    context.notice('该会话暂时不可用');
    return;
  }
  await context.go(ChatPage(thread, jump: jump));
}

Future<bool> shareTo(
  BuildContext context,
  Data body, {
  List<Data>? batch,
}) async {
  final a = context.api;
  final target = await context.go<Data>(const ForwardPage(), modal: true);
  if (target == null || !context.mounted) return false;
  final chat = target.s('id');
  if (!await context.confirm(
        '发送给「${target.s('title')}」？',
        detail: batch != null ? '共 ${batch.length} 条消息' : null,
        action: '发送',
      ) ||
      !context.mounted) {
    return false;
  }
  final success = await context.attempt(() async {
    for (final item in batch ?? [body]) {
      await a.call('chats/${urlPart(chat)}/messages', {
        ...item,
        'clientId': requestId(),
      });
    }
    await a.refresh();
    return true;
  }, success: '已发送');
  return success == true;
}

class ForwardPage extends StatefulWidget {
  const ForwardPage({super.key, this.personOnly = false});
  final bool personOnly;
  @override
  State<ForwardPage> createState() => _ForwardPageState();
}

class _ForwardPageState extends State<ForwardPage> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final a = context.app;
    final rows = a.conversations.where(
      (t) => !t.yes('hidden') && t.n('seq') > 0 && matches(q, t),
    );
    return Scaffold(
      backgroundColor: context.canvas,
      appBar: Header(
        widget.personOnly ? '选择联系人' : '发送到',
        leading: Tool(CI.xmark, '取消', () => context.back(), size: 22),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: CupertinoSearchTextField(
              placeholder: '搜索',
              onChanged: (v) => setState(() => q = v),
            ),
          ),
          if (!widget.personOnly && q.isEmpty)
            Cell(
              '我的电脑',
              icon: CI.desktopcomputer,
              iconColor: blue,
              onTap: () => select(a.me),
            ),
          if (!widget.personOnly && rows.isNotEmpty)
            Block([
              for (final t in rows)
                PersonRow(t, status: false, onTap: () => context.back(t)),
            ], label: '最近聊天'),
          Block([
            for (final p in a.friends.where((v) => matches(q, v)))
              PersonRow(p, status: false, onTap: () => select(p)),
          ], label: '我的好友'),
        ],
      ),
    );
  }

  Future<void> select(Data person) async {
    if (widget.personOnly) {
      context.back(person);
      return;
    }
    final a = context.api;
    final key = await context.attempt(() => a.dialog(person.s('id')));
    if (mounted && key != null) context.back(a.thread(key));
  }
}

enum _Panel { voice, faces, more }

final _activeChat = ValueNotifier<String?>(null);

class ChatPage extends StatefulWidget {
  const ChatPage(this.thread, {super.key, this.jump});
  final Data thread;
  final int? jump;
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  final input = TextEditingController(), scroll = ScrollController();
  final focus = FocusNode();
  final selected = <String>{}, mentions = <String, String>{};
  final pending = <Data>[];

  late final Client api;
  late final String id, path;
  StreamSubscription<Data>? events;
  Timer? typing, refreshTimer, saveTimer;
  bool writing = false,
      busy = false,
      olderBusy = false,
      more = false,
      fresh = true,
      paused = false,
      queued = false,
      anchored = false;
  String? error;
  int lastRead = 0;
  int? highlighted;
  Data? quote;
  _Panel? panel;
  List<Data> messages = [];
  Data get thread => api.thread(id).isEmpty ? widget.thread : api.thread(id);
  bool get group => thread.s('kind') == 'group';
  bool get official => api.isOfficialChat(thread);
  bool get available => api.thread(id).isNotEmpty;
  String get myId => api.id;
  String? oldActive;
  bool get visible =>
      mounted && !paused && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    api = context.api;
    id = widget.thread.s('id');
    path = 'chats/${urlPart(id)}';
    input.text = api.drafts[id] ?? '';
    oldActive = _activeChat.value;
    _activeChat.value = id;
    focus.addListener(() {
      if (mounted && focus.hasFocus && panel != null) {
        setState(() => panel = null);
      }
    });
    scroll.addListener(() {
      if (!scroll.hasClients) return;
      if (scroll.position.maxScrollExtent - scroll.offset < 115 &&
          scroll.position.maxScrollExtent > 50 &&
          more &&
          !busy &&
          !olderBusy) {
        older();
      }
      if (scroll.offset < 60 && messages.isNotEmpty) read();
    });
    events = api.events.listen((e) {
      if (!mounted) return;
      if (e.s('type') == 'connected') {
        reload();
        return;
      }
      if (e.s('id') != id) return;
      if (e.s('type') == 'typing') {
        typing?.cancel();
        setState(() => writing = true);
        typing = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => writing = false);
        });
        return;
      }
      if (e.s('type') == 'chat' || e.s('type') == 'call') reload();
    });
    refreshTimer = Timer.periodic(const Duration(seconds: 14), (_) {
      if (visible) reload();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) bootstrap();
    });
  }

  Future<void> bootstrap() async {
    final cached = await api.cachedMessages(id);
    final queued = await api.localStore.readPending(id);
    if (!mounted) return;
    if (cached.isNotEmpty || queued.isNotEmpty) {
      final queuedIds = queued.map((m) => m.s('clientId')).toSet();
      setState(() {
        messages = cached.where((m) => !queuedIds.contains(m.s('id'))).toList();
        pending
          ..clear()
          ..addAll(queued);
        more = cached.length >= 60;
        fresh = false;
      });
      toEnd();
    }
    await reload();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    paused = state != AppLifecycleState.resumed;
    if (!paused) {
      reload();
    } else {
      unawaited(save());
    }
  }

  Future<void> save() async {
    if (myId.isEmpty || !available) return;
    if ((api.drafts[id] ?? '') != input.text) {
      await api.saveDraft(id, input.text);
    }
  }

  @override
  void dispose() {
    if (_activeChat.value == id) _activeChat.value = oldActive;
    WidgetsBinding.instance.removeObserver(this);
    events?.cancel();
    typing?.cancel();
    refreshTimer?.cancel();
    saveTimer?.cancel();
    unawaited(save());
    input.dispose();
    scroll.dispose();
    focus.dispose();
    super.dispose();
  }

  void inputChange(String text) {
    if (text.isNotEmpty) api.typing(id);
    saveTimer?.cancel();
    saveTimer = Timer(const Duration(milliseconds: 700), save);
    if (group && text.endsWith('@') && !text.endsWith('@@')) pickMention();
    setState(() {});
  }

  void closePanels() {
    focus.unfocus();
    if (panel != null) setState(() => panel = null);
  }

  void toggle(_Panel target) {
    focus.unfocus();
    setState(() => panel = panel == target ? null : target);
  }

  void toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> read() async {
    if (!visible ||
        messages.isEmpty ||
        anchored ||
        (scroll.hasClients && scroll.offset > 75)) {
      return;
    }
    final seq = messages.last.n('seq');
    if (seq <= lastRead) return;
    lastRead = seq;
    try {
      await api.call('$path/preferences', {'read': seq});
      if (thread.n('unread') > 0) await api.refresh();
    } on ClientError {
      lastRead = 0;
    }
  }

  Future<void> reload() async {
    if (busy) {
      queued = true;
      return;
    }
    if (anchored) return;
    busy = true;
    try {
      do {
        queued = false;
        final jump = fresh ? widget.jump : null;
        final data = await api.call(
          '$path/messages${jump != null ? '?before=${jump + 1}' : ''}',
        );
        if (!mounted) return;
        final latest = data.list('data');
        final first = latest.firstOrNull?.n('seq');
        final retained = !fresh && data.yes('more') && first != null
            ? messages.where((m) => m.n('seq') < first).toList()
            : <Data>[];
        setState(() {
          messages = [...retained, ...latest];
          pending.removeWhere(
            (p) => p['id'] != null && latest.any((m) => m.s('id') == p.s('id')),
          );
          selected.removeWhere(
            (key) =>
                !messages.any((m) => m.s('id') == key && !m.yes('recalled')),
          );
          if (retained.isEmpty) more = data.yes('more');
          error = null;
          fresh = false;
          if (jump != null) {
            highlighted = jump;
            anchored = true;
          }
        });
        unawaited(api.cacheMessages(id, latest));
        if (jump == null) await read();
      } while (mounted && queued && !anchored);
    } catch (e) {
      if (mounted) setState(() => error = displayError(e));
    } finally {
      busy = false;
    }
  }

  Future<void> older() async {
    if (olderBusy || messages.isEmpty) return;
    olderBusy = true;
    try {
      final before = messages.first.n('seq');
      final data = await api.call('$path/messages?before=$before');
      if (!mounted || messages.isEmpty || messages.first.n('seq') != before) {
        return;
      }
      setState(() {
        messages.insertAll(0, data.list('data'));
        more = data.yes('more');
      });
      unawaited(api.cacheMessages(id, data.list('data')));
    } catch (e) {
      if (mounted) context.notice(displayError(e));
    } finally {
      olderBusy = false;
    }
  }

  void latest() {
    setState(() {
      anchored = false;
      fresh = false;
      highlighted = null;
      messages = [];
      more = false;
    });
    reload();
    toEnd();
  }

  Future<void> send(Data payload, {File? file}) async {
    if (!available) {
      context.notice('会话已结束');
      return;
    }
    final request = <String, dynamic>{
      'clientId': requestId(),
      ...payload,
      if (quote != null) 'quote': quote!.s('id'),
      if (mentions.isNotEmpty)
        'mentions': mentions.keys
            .where((id) => payload.s('text').contains('@${mentions[id]}'))
            .toList(),
    };
    final msg = <String, dynamic>{
      'id': request['clientId'],
      'clientId': request['clientId'],
      'kind': payload.s('kind', 'text'),
      'body': payload.s('text', file?.uri.pathSegments.last ?? '发送中'),
      'senderId': myId,
      'sender': api.me,
      'request': request,
      'localFile': file,
      'local': true,
      'createdAt': DateTime.now().toIso8601String(),
    };
    if (anchored) latest();
    setState(() {
      if (payload.s('kind', 'text') == 'text') {
        input.clear();
        mentions.clear();
        unawaited(save());
      }
      quote = null;
      pending.add(msg);
    });
    await api.localStore.savePending(id, msg);
    await api.cacheMessages(id, [msg]);
    toEnd();
    await deliver(msg);
  }

  Future<void> deliver(Data local) async {
    if (local.yes('sending')) return;
    setState(() {
      local['sending'] = true;
      local.remove('failed');
    });
    try {
      final request = local.item('request');
      if (local['localFile'] != null && !request.containsKey('mediaId')) {
        request['mediaId'] = await api.upload(
          local['localFile'] as File,
          request.s('kind'),
        );
      }
      final result = await api.call('$path/messages', request);
      if (!mounted) return;
      setState(() {
        local['id'] = result.s('id');
        if (messages.any((m) => m.s('id') == result.s('id'))) {
          pending.remove(local);
        }
      });
      await api.localStore.removePending(local.s('clientId'));
      await Future.wait([api.refresh(), reload()]);
      if (mounted) toEnd();
    } catch (e) {
      if (mounted) setState(() => local['failed'] = displayError(e));
    } finally {
      if (mounted) setState(() => local['sending'] = false);
    }
  }

  void sendText() {
    final text = input.text.trim();
    if (text.isEmpty) return;
    if (text.length > 5000) {
      context.notice('单条消息最多 5000 字');
      return;
    }
    send({'text': text});
  }

  Future<void> pickMention([Data? person]) async {
    if (!group) return;
    final p = person ?? await context.go<Data>(MembersPage(thread, pick: true));
    if (!mounted || p == null) return;
    mentions[p.s('id')] = nameOf(p);
    if (input.text.endsWith('@')) {
      input.text = input.text.substring(0, input.text.length - 1);
    }
    input.text += '@${nameOf(p)} ';
    input.selection = TextSelection.collapsed(offset: input.text.length);
    focus.requestFocus();
    setState(() {});
  }

  Future<void> attachment(String kind, {bool camera = false}) async {
    closePanels();
    final file = await pickFile(context, kind, camera: camera);
    if (!mounted || file == null) return;
    if (await file.length() > 20 * 1024 * 1024) {
      if (mounted) context.notice('文件不能超过 20 MB');
      return;
    }
    if (!mounted) return;
    if (!await context.confirm(
          '发送给${thread.s('title')}？',
          detail: file.uri.pathSegments.last,
          action: '发送',
        ) ||
        !mounted) {
      return;
    }
    await send({'kind': kind}, file: file);
  }

  Future<void> act(Data msg, String action) async {
    final key = msg.s('id'), endpoint = 'messages/$key/action';
    final isSaved = msg.yes('saved');
    Data? patch;
    switch (action) {
      case '复制':
        await Clipboard.setData(ClipboardData(text: msg.s('body')));
        if (mounted) context.notice('已复制');
        return;
      case '回复':
        setState(() => quote = msg);
        focus.requestFocus();
        return;
      case '转发':
        await shareTo(context, {'forward': key});
        return;
      case '收藏':
      case '取消收藏':
        patch = {'action': 'save', 'value': !isSaved};
        break;
      case '多选':
        setState(() => selected.add(key));
        return;
      case '撤回':
        patch = {'action': 'recall'};
        break;
      case '举报':
        await report(context, 'message', key);
        return;
      case '删除':
        if (!await context.confirm(
          '删除该消息？',
          detail: '仅从你的聊天记录中删除。',
          danger: true,
          action: '删除',
        )) {
          return;
        }
        patch = {'action': 'delete'};
        break;
      default:
        patch = {
          'action': 'react',
          'emoji': msg.s('reaction') == action ? '' : action,
        };
    }
    if (!mounted) return;
    final result = await context.submit(endpoint, patch);
    if (result != null && mounted) {
      if (action == '收藏') context.notice('已收藏');
      if (action == '撤回' &&
          msg.s('kind') == 'text' &&
          msg.s('senderId') == myId &&
          input.text.isEmpty) {
        input.text = msg.s('body');
        input.selection = TextSelection.collapsed(offset: input.text.length);
      }
      if (anchored) {
        await reloadAnchor();
      } else {
        await reload();
      }
    }
  }

  Future<void> reloadAnchor() async {
    final seq = highlighted;
    if (seq == null) return;
    final data = await context.attempt(
      () => api.call('$path/messages?before=${seq + 1}'),
    );
    if (data != null && mounted) {
      setState(() {
        messages = data.list('data');
        more = data.yes('more');
      });
    }
  }

  Future<void> menu(Data msg, Offset location) async {
    if (msg.yes('local') || ['system', 'nudge'].contains(msg.s('kind'))) return;
    closePanels();
    final stamp = DateTime.tryParse(msg.s('createdAt')) ?? DateTime(2000);
    final recall = msg.s('senderId') == myId
        ? DateTime.now().difference(stamp).inSeconds < 120
        : group && thread.s('role') != 'member';
    final actions = [
      if (!msg.yes('recalled')) ...[
        if (msg.s('kind') == 'text') ('复制', CI.doc_on_doc),
        if (!official) ('回复', CI.arrowshape_turn_up_left),
        if (!['call', 'poll'].contains(msg.s('kind')))
          ('转发', CI.arrowshape_turn_up_right),
        (msg.yes('saved') ? '取消收藏' : '收藏', CI.star),
        ('多选', CI.checkmark_circle),
        if (recall) ('撤回', CI.arrow_uturn_left),
        if (msg.s('senderId') != myId) ('举报', CI.exclamationmark_circle),
      ],
      ('删除', CI.trash),
    ];
    HapticFeedback.selectionClick();
    final size = MediaQuery.sizeOf(context);
    final width = (size.width - 28).clamp(195.0, 320.0);
    final height = msg.yes('recalled')
        ? 81.0
        : actions.length > 5
        ? 197.0
        : 131.0;
    final top = location.dy > height + 65
        ? location.dy - height - 22
        : location.dy + 20;
    final choice = await showGeneralDialog<String>(
      context: context,
      barrierLabel: '关闭消息操作',
      barrierDismissible: true,
      barrierColor: Colors.black12,
      transitionDuration: const Duration(milliseconds: 130),
      pageBuilder: (ctx, _, _) => Stack(
        children: [
          Positioned(
            top: top.clamp(
              12.0,
              (size.height - height - 20).clamp(12.0, 2000.0),
            ),
            left: (location.dx - width / 2).clamp(10, size.width - width - 10),
            width: width,
            child: Material(
              color: const Color(0xF32C2D32),
              borderRadius: BorderRadius.circular(13),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!msg.yes('recalled') &&
                      api.options('reaction').isNotEmpty) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: width),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            for (final s
                                in api
                                    .options('reaction')
                                    .map((e) => e.s('title')))
                              Tap(
                                onTap: () => ctx.back(s),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 7,
                                ),
                                child: Text(
                                  s,
                                  style: const TextStyle(fontSize: 23),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(height: 1, color: Colors.white12),
                  ],
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      for (final pair in actions)
                        Tap(
                          onTap: () => ctx.back(pair.$1),
                          child: SizedBox(
                            width: width / 5,
                            height: 62,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(pair.$2, color: white, size: 21),
                                const SizedBox(height: 5),
                                Text(
                                  pair.$1,
                                  style: const TextStyle(
                                    color: white,
                                    fontSize: 11.5,
                                  ),
                                  textScaler: TextScaler.noScaling,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (mounted && choice != null) await act(msg, choice);
  }

  Future<void> multi(bool forward) async {
    final rows = messages
        .where((msg) => selected.contains(msg.s('id')))
        .toList();
    if (forward) {
      if (!await shareTo(
        context,
        {},
        batch: rows.map((m) => {'forward': m.s('id')}).toList(),
      )) {
        return;
      }
    } else {
      if (!await context.confirm(
            '删除 ${rows.length} 条消息？',
            action: '删除',
            danger: true,
          ) ||
          !mounted) {
        return;
      }
      final done = await context.attempt(() async {
        for (final row in rows) {
          await api.call('messages/${row.s('id')}/action', {
            'action': 'delete',
          });
        }
        await api.refresh();
        return true;
      });
      if (done == null) return;
    }
    if (mounted) {
      setState(() => selected.clear());
      if (anchored) {
        reloadAnchor();
      } else {
        reload();
      }
    }
  }

  Future<void> moreAction(String name) async {
    closePanels();
    switch (name) {
      case '视频通话':
      case '语音通话':
        await startCall(
          context,
          thread,
          mode: name == '语音通话' ? 'audio' : 'video',
        );
        break;
      case '视频':
        await attachment('video');
        break;
      case '拍视频':
        await attachment('video', camera: true);
        break;
      case '文件':
        await attachment('file');
        break;
      case '个人名片':
        final p = await context.go<Data>(const ForwardPage(personOnly: true));
        if (mounted && p != null) {
          await send({
            'kind': 'profile',
            'target': p.s('id'),
            'text': nameOf(p),
          });
        }
        break;
      case '投票':
        final poll = await context.go<Data>(const PollEditor(), modal: true);
        if (mounted && poll != null) await send(poll);
        break;
      case '提醒成员':
        await pickMention();
        break;
      case '聊天记录':
        await history();
        break;
      case '收藏':
        final choice = await context.go<Data>(const SavedPicker());
        if (mounted && choice != null) {
          await send({'forward': choice.s('id'), 'text': choice.s('body')});
        }
        break;
    }
    if (mounted) read();
  }

  Future<void> history() async {
    await context.go(
      Scaffold(
        backgroundColor: context.canvas,
        appBar: const Header('查找聊天记录'),
        body: HistoryPage(thread: thread),
      ),
    );
    if (mounted) reload();
  }

  Future<void> settings() async {
    closePanels();
    final res = await context.go<String>(ChatSettings(thread));
    if (!mounted) return;
    if (!available || res == 'removed') {
      context.back();
      return;
    }
    if (res == 'clear') {
      latest();
    } else {
      reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final t = thread, peer = api.user(t.s('peerId'));
    final self = t.s('kind') == 'self';
    final wall = int.tryParse(api.settings.s('wallpaper')) ?? -1;
    final status = peer.s('status', '离线');
    final total = messages.length + pending.length;
    final selectable = selected.isNotEmpty;
    final tooSmall = MediaQuery.sizeOf(context).height < 460;
    final muted =
        t.yes('noTalk') || (t.yes('silenced') && t.s('role') == 'member');
    final title = selectable
        ? '已选 ${selected.length} 条'
        : t.s('title') + (group ? ' (${t.n('count')})' : '');
    final themeArt = api.dress(api.settings.n('appearance'));
    final bg =
        themeArt?.surface(context) ??
        (context.dark ? context.canvas : const Color(0xFFF1F2F5));
    return PopScope(
      canPop: panel == null && !selectable,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (selectable) {
          setState(() => selected.clear());
        } else {
          closePanels();
        }
      },
      child: Scaffold(
        backgroundColor: bg,
        appBar: Header(
          title,
          center: selectable,
          color: bg,
          onTitle: selectable
              ? null
              : group || self
              ? settings
              : () => showProfile(context, peer),
          leading: selectable
              ? Tool(CI.xmark, '取消多选', () => setState(() => selected.clear()))
              : null,
          subtitle: selectable || group || self
              ? null
              : official
              ? const Text('官方认证', style: TextStyle(fontSize: 12, color: blue))
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusColor(status),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      writing ? '对方正在输入…' : status,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.15,
                        color: context.sub,
                      ),
                    ),
                  ],
                ),
          trailing: selectable
              ? []
              : [
                  if (!self && !group && !official)
                    Tool(
                      CI.phone,
                      '音视频通话',
                      () => startCall(context, t),
                      size: 23,
                    ),
                  Tool(CI.line_horizontal_3, '聊天设置', settings, size: 25),
                ],
        ),
        body: Column(
          children: [
            if (group && t.s('announcement').isNotEmpty && !tooSmall)
              Tap(
                onTap: () => context.confirm(
                  '群公告',
                  detail: t.s('announcement'),
                  action: '知道了',
                ),
                color: context.paper,
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    const Icon(CI.speaker_2, color: blue, size: 17),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t.s('announcement'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                    const Icon(CI.chevron_right, size: 14, color: faint),
                  ],
                ),
              ),
            if (error != null)
              Tap(
                onTap: reload,
                color: context.paper,
                padding: const EdgeInsets.all(9),
                child: Center(
                  child: Text(
                    '$error，轻点重试',
                    style: const TextStyle(color: red, fontSize: 13),
                  ),
                ),
              ),
            Expanded(
              child: GestureDetector(
                onTap: closePanels,
                behavior: HitTestBehavior.translucent,
                child: Stack(
                  children: [
                    if (wall >= 0)
                      Positioned.fill(
                        child: Art(api.background(wall, wall: true)),
                      ),
                    if (fresh && error == null)
                      const Center(child: CupertinoActivityIndicator())
                    else if (total == 0 && error == null)
                      Center(
                        child: Text(
                          anchored
                              ? '这条消息已不在聊天记录中'
                              : official
                              ? '暂无官方通知'
                              : '',
                          style: TextStyle(color: context.sub),
                        ),
                      )
                    else
                      Align(
                        alignment: Alignment.topCenter,
                        child: ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                          reverse: true,
                          controller: scroll,
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: total + (more ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index == total) {
                              return LinkText('查看更多消息', older);
                            }
                            final i = total - 1 - index;
                            final msg = i >= messages.length
                                ? pending[i - messages.length]
                                : messages[i];
                            final prev = i > 0 && i <= messages.length
                                ? messages[i - 1]
                                : null;
                            final time =
                                DateTime.tryParse(msg.s('createdAt')) ??
                                DateTime.now();
                            final showTime =
                                prev == null ||
                                time
                                        .difference(
                                          DateTime.tryParse(
                                                prev.s('createdAt'),
                                              ) ??
                                              time,
                                        )
                                        .inMinutes >=
                                    5;
                            final sender = msg.item('sender');
                            final own = msg.s('senderId') == myId;
                            final key = msg.s('id');
                            final seq = msg.n('seq');
                            final read =
                                own &&
                                !group &&
                                !self &&
                                seq > 0 &&
                                t.n('peerSeen') >= seq &&
                                i == messages.length - 1;
                            return Column(
                              key: ValueKey(
                                msg.s('id', msg.item('request').s('clientId')),
                              ),
                              children: [
                                if (showTime)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 15,
                                    ),
                                    child: Container(
                                      padding: wall >= 0
                                          ? const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            )
                                          : null,
                                      decoration: wall >= 0
                                          ? BoxDecoration(
                                              color: const Color(0x990e1626),
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                            )
                                          : null,
                                      child: Text(
                                        shortTime(
                                          msg.s('createdAt'),
                                          full: true,
                                        ),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: wall >= 0
                                              ? white
                                              : context.sub,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (msg.yes('recalled') ||
                                    msg.s('kind') == 'system')
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    child: Text(
                                      msg.yes('recalled')
                                          ? '${own ? '你' : nameOf(sender)}撤回了一条消息'
                                          : msg.s('body'),
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: context.sub,
                                      ),
                                    ),
                                  )
                                else
                                  _MessageRow(
                                    msg,
                                    group: group,
                                    own: own,
                                    read: read,
                                    highlight: highlighted == seq,
                                    selectable: selectable,
                                    selected: selected.contains(key),
                                    onSelect: () {
                                      if (key.isNotEmpty) {
                                        setState(() {
                                          if (!selected.add(key)) {
                                            selected.remove(key);
                                          }
                                        });
                                      }
                                    },
                                    onMenu: (pos) => menu(msg, pos),
                                    onNudge: self || official
                                        ? null
                                        : () async {
                                            HapticFeedback.lightImpact();
                                            final done = await context.submit(
                                              '$path/nudge',
                                              {'peer': sender.s('id')},
                                            );
                                            if (mounted && done != null) {
                                              await reload();
                                              if (mounted) toEnd();
                                            }
                                          },
                                    mention: () => pickMention(sender),
                                    onRetry: () async {
                                      final result = await context.choose(
                                        ['重新发送', '删除'],
                                        title: msg.s('failed'),
                                        destructive: {'删除'},
                                      );
                                      if (!mounted) return;
                                      if (result == '重新发送') {
                                        deliver(msg);
                                      } else if (result == '删除') {
                                        setState(() => pending.remove(msg));
                                      }
                                    },
                                    onRefresh: anchored ? reloadAnchor : reload,
                                    onQuote: () => openChat(
                                      context,
                                      t,
                                      jump: msg.item('quote').n('seq'),
                                    ),
                                    onCall: () => startCall(
                                      context,
                                      t,
                                      mode: msg.item('extra').s('mode'),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    if (anchored)
                      Positioned(
                        right: 0,
                        bottom: 16,
                        child: Tap(
                          onTap: latest,
                          radius: 14,
                          color: context.paper,
                          padding: const EdgeInsets.all(11),
                          child: const Text(
                            '回到最新消息',
                            style: TextStyle(color: blue),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (selectable)
              SafeArea(
                top: false,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Tool(
                      CI.arrowshape_turn_up_right,
                      '逐条转发',
                      () => multi(true),
                    ),
                    Tool(CI.trash, '删除所选', () => multi(false), color: red),
                  ],
                ),
              )
            else if (muted || !available || official)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(17),
                  child: Text(
                    !available
                        ? '会话已结束'
                        : official
                        ? '此账号仅发布通知，暂不接收回复'
                        : '当前已禁言',
                    style: TextStyle(color: context.sub, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else
              composer(context),
          ],
        ),
      ),
    );
  }

  Widget composer(BuildContext context) {
    final active = input.text.trim().isNotEmpty;
    final short = MediaQuery.sizeOf(context).height < 460;
    final hasCalls = ['group', 'direct'].contains(thread.s('kind'));
    final actions = [
      if (hasCalls) ...[(CI.phone, '语音通话'), (CI.videocam, '视频通话')],
      (CI.play_rectangle, '视频'),
      (CI.video_camera, '拍视频'),
      (CI.person_crop_rectangle, '个人名片'),
      (CI.doc, '文件'),
      (CI.star, '收藏'),
      if (group) ...[(CI.chart_bar, '投票'), (CI.at, '提醒成员')],
      (CI.clock, '聊天记录'),
    ];
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (quote != null)
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '回复 ${nameOf(quote!.item('sender'))}：${quote!.s('body')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: context.sub, fontSize: 13),
                    ),
                  ),
                  Tool(
                    CI.xmark_circle_fill,
                    '取消回复',
                    () => setState(() => quote = null),
                    color: faint,
                    size: 18,
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 5, 12, 1),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('message-input'),
                    controller: input,
                    focusNode: focus,
                    onChanged: inputChange,
                    minLines: 1,
                    maxLines: short ? 1 : 4,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) {
                      sendText();
                      focus.requestFocus();
                    },
                    style: TextStyle(
                      fontSize: 17,
                      height: 1.28,
                      color: context.ink,
                    ),
                    decoration: InputDecoration(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 10,
                      ),
                      filled: true,
                      fillColor: context.paper,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                if (active) ...[
                  const SizedBox(width: 8),
                  Tap(
                    onTap: sendText,
                    color: blue,
                    radius: 10,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 10,
                    ),
                    child: const Text(
                      '发送',
                      style: TextStyle(fontSize: 15, color: white),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Tool(
                  panel == _Panel.voice ? CI.keyboard : CI.mic,
                  '语音消息',
                  () => toggle(_Panel.voice),
                  size: 25,
                  color: panel == _Panel.voice ? blue : null,
                ),
                Tool(CI.photo, '相册', () => attachment('image'), size: 25),
                Tool(
                  CI.camera,
                  '拍照',
                  () => attachment('image', camera: true),
                  size: 26,
                ),
                Tool(CI.folder, '发送文件', () => attachment('file'), size: 25),
                Tool(
                  panel == _Panel.faces ? CI.keyboard : CI.smiley,
                  '表情',
                  () => toggle(_Panel.faces),
                  size: 27,
                  color: panel == _Panel.faces ? blue : null,
                ),
                Tool(
                  CI.plus_circle,
                  '更多功能',
                  () => toggle(_Panel.more),
                  size: 27,
                  color: panel == _Panel.more ? blue : null,
                ),
              ],
            ),
          ),
          if (panel != null)
            SizedBox(
              height: (MediaQuery.sizeOf(context).height * .29).clamp(155, 260),
              child: switch (panel) {
                _Panel.voice => SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: RecordPad(
                      (file, length) => send({
                        'kind': 'audio',
                        'duration': length,
                      }, file: file),
                    ),
                  ),
                ),
                _Panel.faces => _FacesPanel(
                  onSelect: (value) {
                    if (value == 'back') {
                      if (input.text.isNotEmpty) {
                        input.text = input.text.characters
                            .skipLast(1)
                            .toString();
                      }
                    } else {
                      final selection = input.selection;
                      final offset = selection.isValid
                          ? selection.start
                          : input.text.length;
                      input.value = TextEditingValue(
                        text: input.text.replaceRange(
                          offset,
                          selection.isValid ? selection.end : offset,
                          value,
                        ),
                        selection: TextSelection.collapsed(
                          offset: offset + value.length,
                        ),
                      );
                    }
                    inputChange(input.text);
                  },
                  sticker: (n) => send({'kind': 'sticker', 'text': '$n'}),
                ),
                _ => GridView.count(
                  key: const ValueKey('chat-plus-menu'),
                  crossAxisCount: 4,
                  mainAxisSpacing: 7,
                  crossAxisSpacing: 5,
                  padding: const EdgeInsets.fromLTRB(11, 10, 11, 22),
                  childAspectRatio: .96,
                  children: [
                    for (final pair in actions)
                      Tap(
                        onTap: () => moreAction(pair.$2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Container(
                                width: 55,
                                height: 55,
                                decoration: BoxDecoration(
                                  color: context.paper,
                                  borderRadius: BorderRadius.circular(15),
                                ),
                                child: Icon(
                                  pair.$1,
                                  size: 27,
                                  color: context.ink,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              pair.$2,
                              maxLines: 1,
                              style: TextStyle(
                                color: context.sub,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              },
            ),
        ],
      ),
    );
  }
}

class _FacesPanel extends StatefulWidget {
  const _FacesPanel({required this.onSelect, required this.sticker});
  final ValueChanged<String> onSelect;
  final ValueChanged<int> sticker;
  @override
  State<_FacesPanel> createState() => _FacesPanelState();
}

class _FacesPanelState extends State<_FacesPanel> {
  bool stickers = false;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: GridView.count(
          crossAxisCount: stickers ? 5 : 7,
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
          children: [
            if (stickers)
              for (final item in context.app.options('sticker'))
                Tap(
                  onTap: () => widget.sticker(item.n('id')),
                  label: item.s('title'),
                  padding: const EdgeInsets.all(5),
                  child: Art(item.s('asset'), radius: 8),
                )
            else
              for (final face
                  in context.app.options('emoji').map((e) => e.s('title')))
                Tap(
                  onTap: () => widget.onSelect(face),
                  child: Center(
                    child: Text(face, style: const TextStyle(fontSize: 26)),
                  ),
                ),
          ],
        ),
      ),
      Row(
        children: [
          LinkText(
            '表情',
            () => setState(() => stickers = false),
            color: stickers ? context.sub : blue,
          ),
          LinkText(
            '贴纸',
            () => setState(() => stickers = true),
            color: stickers ? blue : context.sub,
          ),
          const Spacer(),
          Tool(CI.delete_left, '删除一个字符', () => widget.onSelect('back')),
        ],
      ),
    ],
  );
}

class _MessageRow extends StatelessWidget {
  const _MessageRow(
    this.msg, {
    required this.group,
    required this.own,
    required this.read,
    required this.highlight,
    required this.selectable,
    required this.selected,
    required this.onSelect,
    required this.onMenu,
    required this.onNudge,
    required this.mention,
    required this.onRetry,
    required this.onRefresh,
    required this.onQuote,
    required this.onCall,
  });
  final Data msg;
  final bool group, own, read, highlight, selectable, selected;
  final VoidCallback onSelect, mention, onRetry, onQuote, onCall;
  final ValueChanged<Offset> onMenu;
  final VoidCallback? onNudge;
  final Future<void> Function() onRefresh;
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final person = own ? api.me : msg.item('sender');
    final avatar = GestureDetector(
      onLongPress: group && !own ? mention : null,
      onDoubleTap: onNudge,
      child: Face(person, size: 40, onTap: () => showProfile(context, person)),
    );
    final simple = ['text', 'audio', 'call'].contains(msg.s('kind'));
    final skin = simple ? api.dress(person.item('profile').n('bubble')) : null;
    final filled = own && simple;
    final fg = skin?.ink ?? (filled ? white : context.ink);
    final quote = msg.item('quote'), reactions = msg.list('reactions');
    final kind = msg.s('kind');
    final wrapContent =
        ['image', 'video', 'sticker'].contains(kind) && !msg.yes('local');
    final name = msg.s('nickname').isNotEmpty
        ? msg.s('nickname')
        : nameOf(person);
    final noticeImage = msg.item('extra').s('noticeImage');
    final message = noticeImage.isNotEmpty && !own
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 246,
                  maxHeight: 300,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    api.officialImageUrl(noticeImage),
                    headers: api.headers,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('图片加载失败'),
                    ),
                  ),
                ),
              ),
              if (msg.s('body').trim() != '[图片]' &&
                  msg.s('body').trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Text(
                    msg.s('body'),
                    style: TextStyle(fontSize: 16, color: context.ink),
                  ),
                ),
            ],
          )
        : msg.yes('local')
        ? Text(
            msg.s('body'),
            style: TextStyle(fontSize: 16, color: fg),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          )
        : contentFor(context, fg);
    final noticeTitle = !own && person.yes('official') && kind == 'text'
        ? msg.item('extra').s('title').trim()
        : '';
    final content = Container(
      constraints: BoxConstraints(
        maxWidth: (MediaQuery.sizeOf(context).width * .68).clamp(138, 426),
      ),
      decoration: BoxDecoration(
        color: wrapContent || skin != null
            ? null
            : (filled
                  ? api.dress(api.settings.n('appearance'))?.accent ?? blue
                  : context.paper),
        borderRadius: BorderRadius.circular(13),
        border: highlight ? Border.all(color: Colors.amber, width: 2) : null,
      ),
      padding: wrapContent || skin != null
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: noticeTitle.isNotEmpty
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  noticeTitle,
                  style: TextStyle(
                    color: context.ink,
                    height: 1.35,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 7),
                message,
              ],
            )
          : skin == null
          ? message
          : DressBubble(skin, outgoing: own, child: message),
    );
    final body = Column(
      crossAxisAlignment: own
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (group && !own)
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 4),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: context.sub),
            ),
          ),
        GestureDetector(
          onLongPressStart: (e) => onMenu(e.globalPosition),
          onDoubleTap: kind == 'text'
              ? () => context.go(FullText(msg.s('body')))
              : null,
          child: content,
        ),
        if (quote.isNotEmpty)
          Tap(
            onTap: onQuote,
            color: context.sub.withValues(alpha: .12),
            radius: 6,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Text(
              '${quote.s('title')}：${quote.s('body')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: context.sub),
            ),
          ),
        if (reactions.isNotEmpty)
          Wrap(
            spacing: 3,
            children: [
              for (final emoji in reactions.map((r) => r.s('emoji')).toSet())
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(
                    vertical: 3,
                    horizontal: 6,
                  ),
                  decoration: BoxDecoration(
                    color: context.paper,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$emoji ${reactions.where((e) => e.s('emoji') == emoji).map((e) => e.s('title')).join('、')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: context.sub),
                  ),
                ),
            ],
          ),
        if (read)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '已读',
              style: TextStyle(fontSize: 11, color: context.sub),
            ),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 17),
      child: GestureDetector(
        onTap: selectable ? onSelect : null,
        behavior: HitTestBehavior.opaque,
        child: IgnorePointer(
          ignoring: selectable,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selectable)
                Padding(
                  padding: const EdgeInsets.only(right: 8, top: 9),
                  child: Icon(
                    selected ? CI.checkmark_circle_fill : CI.circle,
                    color: selected ? blue : faint,
                    size: 22,
                  ),
                ),
              if (!own) ...[
                avatar,
                const SizedBox(width: 10),
              ] else
                const Spacer(),
              if (msg['failed'] != null)
                Tool(
                  CI.exclamationmark_circle_fill,
                  '发送失败，点击重试',
                  onRetry,
                  color: red,
                  size: 21,
                  width: 32,
                )
              else if (msg.yes('local'))
                const Padding(
                  padding: EdgeInsets.only(top: 14, right: 9),
                  child: CupertinoActivityIndicator(radius: 7),
                ),
              Expanded(flex: 5, child: body),
              if (own) ...[
                const SizedBox(width: 10),
                avatar,
              ] else
                const Spacer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget contentFor(BuildContext context, Color fg) {
    final f = msg.item('media'),
        extra = msg.item('extra'),
        text = msg.s('body'),
        api = context.api;
    final kind = msg.s('kind');
    final target = extra.s('target');
    switch (kind) {
      case 'image':
      case 'video':
        return Tap(
          onTap: () => showFile(context, f),
          radius: 12,
          child: kind == 'image'
              ? ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 212,
                    maxHeight: 240,
                  ),
                  child: Image.network(
                    api.fileUrl(f.s('id')),
                    headers: api.headers,
                    fit: BoxFit.contain,
                    loadingBuilder: (ctx, img, p) => p == null
                        ? img
                        : Container(
                            width: 150,
                            height: 160,
                            color: context.paper,
                            child: const Center(
                              child: CupertinoActivityIndicator(),
                            ),
                          ),
                    errorBuilder: (_, _, _) => const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('图片加载失败'),
                    ),
                  ),
                )
              : Container(
                  height: 138,
                  width: 185,
                  color: const Color(0xFF292D34),
                  child: const Icon(CI.play_circle, color: white, size: 45),
                ),
        );
      case 'audio':
        return VoiceClip(f, length: extra.n('duration'), color: fg);
      case 'sticker':
        return Art(extra.s('asset', 'sticker/$text'), size: 102, radius: 12);
      case 'story':
        final item = api.stories.where((s) => s.s('id') == target).firstOrNull;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tap(
              onTap: () {
                if (item == null) {
                  context.notice('限时动态已过期或无法查看');
                  return;
                }
                context.go(
                  StoryViewerPage(
                    groups: [
                      [item],
                    ],
                  ),
                  modal: true,
                );
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CI.play_circle, size: 17, color: fg),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      item == null ? '限时动态已失效' : '回复限时动态',
                      style: TextStyle(
                        color: fg.withValues(alpha: .8),
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            Text(text, style: TextStyle(color: fg, fontSize: 16)),
          ],
        );
      case 'room':
        return const Text('邀请已失效');
      case 'file':
      case 'profile':
      case 'post':
        final label = switch (kind) {
          'post' => '空间动态',
          'profile' => '个人名片',
          _ => fileSize(f.n('bytes')),
        };
        final leading = switch (kind) {
          'profile' =>
            api.user(target).isEmpty
                ? const IconTile(CI.person_fill, blue)
                : Face(api.user(target), size: 41),
          'post' => const IconTile(CI.star_fill, Colors.amber),
          _ => const IconTile(CI.doc_fill, blue, size: 43),
        };
        return Tap(
          onTap: () async {
            switch (kind) {
              case 'file':
                await showFile(context, f);
                break;
              case 'post':
                await context.go(FeedPage(post: target));
                break;
              case 'profile':
                final result = await context.attempt(
                  () => api.call('users/${urlPart(target)}'),
                );
                if (context.mounted && result != null) {
                  await showProfile(context, result.item('person'));
                }
            }
          },
          child: SizedBox(
            width: 214,
            child: Row(
              children: [
                leading,
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          color: context.ink,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        label,
                        style: TextStyle(color: context.sub, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      case 'poll':
        return PollBubble(msg, onRefresh);
      case 'call':
        return Tap(
          onTap: onCall,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                extra.s('mode') == 'video' ? CI.videocam_fill : CI.phone_fill,
                size: 18,
                color: fg,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(text, style: TextStyle(fontSize: 15, color: fg)),
              ),
            ],
          ),
        );
      default:
        return Text(
          text,
          style: TextStyle(fontSize: 16.5, height: 1.34, color: fg),
        );
    }
  }
}

class FullText extends StatelessWidget {
  const FullText(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const Header('消息内容'),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(25),
          child: SelectableText(
            text,
            style: const TextStyle(fontSize: 24, height: 1.5),
          ),
        ),
      ),
    ),
  );
}

class PollBubble extends StatelessWidget {
  const PollBubble(this.msg, this.refresh, {super.key});
  final Data msg;
  final Future<void> Function() refresh;
  @override
  Widget build(BuildContext context) {
    final options = (msg.item('extra')['options'] as List? ?? [])
        .cast<String>();
    final votes = msg.list('votes');
    return SizedBox(
      width: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(CI.chart_bar_alt_fill, color: blue, size: 18),
              SizedBox(width: 6),
              Text('群投票', style: TextStyle(color: blue, fontSize: 13)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            msg.s('body'),
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          ),
          for (int i = 0; i < options.length; i++)
            Builder(
              builder: (ctx) {
                final count = votes.where((v) => v.n('choice') == i).length;
                final mine = votes.any(
                  (v) => v.n('choice') == i && v.yes('mine'),
                );
                return Padding(
                  padding: const EdgeInsets.only(top: 9),
                  child: Tap(
                    onTap: () async {
                      final ok = await context.submit(
                        'messages/${msg.s('id')}/action',
                        {'action': 'vote', 'choice': i},
                      );
                      if (ok != null) await refresh();
                    },
                    radius: 9,
                    color: context.field,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: votes.isEmpty
                                ? 0
                                : count / votes.length,
                            child: ColoredBox(
                              color: blue.withValues(alpha: .15),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(9),
                          child: Row(
                            children: [
                              if (mine)
                                const Icon(
                                  CI.check_mark,
                                  size: 15,
                                  color: blue,
                                ),
                              Expanded(
                                child: Text(
                                  options[i],
                                  style: TextStyle(
                                    color: mine ? blue : context.ink,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              Text(
                                '$count',
                                style: TextStyle(
                                  color: context.sub,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 8),
          Text(
            '${votes.length} 人参与 · 单选',
            style: TextStyle(color: context.sub, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class PollEditor extends StatefulWidget {
  const PollEditor({super.key});
  @override
  State<PollEditor> createState() => _PollEditorState();
}

class _PollEditorState extends State<PollEditor> {
  final title = TextEditingController();
  final options = [TextEditingController(), TextEditingController()];
  @override
  void dispose() {
    for (final f in [title, ...options]) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageList(
    '发起投票',
    [
      Block([
        TextField(
          controller: title,
          maxLength: 120,
          decoration: const InputDecoration(hintText: '投票主题', counterText: ''),
        ),
      ]),
      Block([
        for (final pair in options.asMap().entries)
          TextField(
            controller: pair.value,
            maxLength: 64,
            decoration: InputDecoration(
              counterText: '',
              hintText: '选项 ${pair.key + 1}',
              suffixIcon: options.length > 2
                  ? Tool(
                      CI.minus_circle,
                      '删除选项',
                      () => setState(() {
                        options.removeAt(pair.key).dispose();
                      }),
                      color: red,
                    )
                  : null,
            ),
          ),
        if (options.length < 10)
          Cell(
            '添加选项',
            onTap: () => setState(() => options.add(TextEditingController())),
            icon: CI.plus_circle_fill,
            iconColor: blue,
            arrow: false,
          ),
      ]),
    ],
    trailing: [
      LinkText('发布', () {
        final values = options
            .map((f) => f.text.trim())
            .where((v) => v.isNotEmpty)
            .toSet();
        if (title.text.trim().isEmpty || values.length < 2) {
          context.notice('请填写主题和至少两个不同选项');
          return;
        }
        context.back({
          'kind': 'poll',
          'text': title.text.trim(),
          'options': values.toList(),
        });
      }),
    ],
  );
}

class SavedPicker extends StatelessWidget {
  const SavedPicker({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const Header('从收藏中选择'),
    body: Fetch('history?kind=saved', (ctx, data, _) {
      final items = data
          .list('data')
          .where((r) => !['call', 'poll', 'system'].contains(r.s('kind')));
      return ListView(
        children: [
          if (items.isEmpty) const Empty('没有可以转发的收藏'),
          for (final msg in items)
            Cell(
              msg.s('body'),
              subtitle: nameOf(msg.item('sender')),
              onTap: () => context.back(msg),
            ),
        ],
      );
    }),
  );
}

class ChatSettings extends StatelessWidget {
  const ChatSettings(this.initial, {super.key});
  final Data initial;
  @override
  Widget build(BuildContext context) {
    final api = context.app, id = initial.s('id');
    final t = api.thread(id);
    final group = t.s('kind') == 'group';
    final self = t.s('kind') == 'self';
    final owner = t.s('role') == 'owner',
        admin = owner || t.s('role') == 'admin';
    final peer = api.user(t.s('peerId'));
    final prefs = 'chats/${urlPart(id)}/preferences',
        settings = 'groups/$id/settings';
    if (t.isEmpty) return const PageList('聊天设置', [Empty('该会话已结束')]);
    Future<void> edit(
      String title,
      String key, {
      int max = 50,
      bool personal = false,
    }) async {
      final value = await context.ask(
        title,
        initial: t.s(key),
        limit: max,
        lines: max > 60 ? 4 : 1,
        empty: key != 'title',
      );
      if (context.mounted && value != null) {
        await context.submit(personal ? prefs : settings, {key: value});
      }
    }

    return PageList(group ? '群聊设置' : '聊天设置', [
      if (group) ...[
        Block([
          Cell(
            t.s('title'),
            leading: Face(t, size: 58),
            subtitle: '群号：${t.s('number')}',
            tail: Tool(
              CI.qrcode,
              '群二维码',
              () => context.go(CodePage(t, group: true)),
            ),
            onTap: admin ? () => edit('群聊名称', 'title', max: 40) : null,
          ),
          Fetch(
            'groups/$id',
            (ctx, data, _) => Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final m in data.list('members').take(8))
                    Face(
                      m.item('person'),
                      onTap: () => showProfile(context, m.item('person')),
                      size: 44,
                    ),
                  Tool(
                    CI.plus_circle,
                    '邀请好友',
                    () => context.go(CreateGroupPage(invite: id)),
                    size: 35,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
          Cell(
            '群成员',
            detail: '${t.n('count')}人',
            onTap: () => context.go(MembersPage(t)),
          ),
          Cell(
            '群公告',
            detail: t.s('announcement').isEmpty ? '暂无' : t.s('announcement'),
            onTap: admin
                ? () => edit('编辑群公告', 'announcement', max: 1000)
                : () => context.confirm(
                    '群公告',
                    detail: t.s('announcement'),
                    action: '知道了',
                  ),
          ),
          Cell(
            '群介绍',
            detail: t.s('description'),
            onTap: admin ? () => edit('群介绍', 'description', max: 250) : null,
          ),
          Cell(
            '我的群昵称',
            detail: t.s('nickname'),
            onTap: () => edit('我的群昵称', 'nickname', max: 24, personal: true),
          ),
        ]),
        if (admin)
          Block([
            Cell(
              '群头像',
              tail: Face(t, size: 36),
              onTap: () async {
                final n = await selectArt(context, 'cover');
                if (n != null && context.mounted) {
                  await context.submit(settings, {
                    'avatar': api.option('cover', n).s('code'),
                  });
                }
              },
            ),
            Cell(
              '入群欢迎语',
              detail: t.s('welcome'),
              onTap: () => edit('入群欢迎语', 'welcome', max: 250),
            ),
            Cell(
              '加群方式',
              detail: switch (t.s('access')) {
                'open' => '允许任何人',
                'invite' => '仅限邀请',
                _ => '需要审批',
              },
              onTap: () async {
                const choices = {
                  '允许任何人': 'open',
                  '需要审批': 'approval',
                  '仅限邀请': 'invite',
                };
                final action = await context.choose(
                  choices.keys.toList(),
                  title: '加群方式',
                );
                if (action != null && context.mounted) {
                  await context.submit(settings, {'access': choices[action]});
                }
              },
            ),
            Cell(
              '入群申请',
              tail: Dot(api.groupRequests.length),
              onTap: () => context.go(const RequestsPage(groups: true)),
            ),
            SwitchCell(
              '全员禁言',
              t.yes('silenced'),
              (v) => context.submit(settings, {'silenced': v}),
            ),
          ], label: '群管理'),
      ] else if (!self)
        Block([
          PersonRow(
            peer,
            sub: 'YOYO 号：${peer.s('number')}',
            tail: const Icon(CI.chevron_right, size: 15, color: faint),
          ),
          if (peer.yes('friend'))
            Cell('好友设置', onTap: () => contactActions(context, peer)),
        ]),
      Block([
        Cell(
          '查找聊天记录',
          icon: CI.search,
          onTap: () => context.go(
            Scaffold(
              backgroundColor: context.canvas,
              appBar: const Header('查找聊天记录'),
              body: HistoryPage(thread: t),
            ),
          ),
        ),
        if (!api.isOfficialChat(t))
          Cell(
            group ? '群文件' : '聊天文件',
            icon: CI.folder,
            onTap: () => context.go(FilesPage(thread: t)),
          ),
      ]),
      Block([
        SwitchCell(
          '设为置顶',
          t.yes('pinned'),
          (v) => context.submit(prefs, {'pinned': v}),
        ),
        SwitchCell(
          '消息免打扰',
          t.yes('muted'),
          (v) => context.submit(prefs, {'muted': v}),
        ),
        Cell('聊天背景', onTap: () => wallpaper(context)),
        Cell(
          '清空聊天记录',
          onTap: () async {
            if (!await context.confirm(
                  '清空聊天记录？',
                  detail: '仅清除你在此会话中的消息记录，其他成员不受影响。',
                  action: '清空',
                  danger: true,
                ) ||
                !context.mounted) {
              return;
            }
            if (await context.submit(prefs, {'clear': true}) != null &&
                context.mounted) {
              context.back('clear');
            }
          },
        ),
      ]),
      if (!self)
        Block([
          Cell(
            '举报',
            onTap: () => report(
              context,
              group ? 'group' : 'user',
              group ? id : peer.s('id'),
            ),
          ),
          if (group)
            Cell(
              owner ? '解散群聊' : '退出群聊',
              danger: true,
              onTap: () async {
                if (!await context.confirm(
                      owner ? '解散群聊？' : '退出群聊？',
                      detail: owner ? '解散后所有群成员都无法继续聊天。' : null,
                      danger: true,
                    ) ||
                    !context.mounted) {
                  return;
                }
                if (await context.submit('groups/$id/member', {
                          'peer': api.id,
                          'action': owner ? 'close' : 'leave',
                        }) !=
                        null &&
                    context.mounted) {
                  context.back('removed');
                }
              },
            )
          else if (!peer.yes('blocked'))
            Cell(
              '加入黑名单',
              danger: true,
              onTap: () async {
                if (await context.confirm('加入黑名单并解除好友关系？', danger: true) &&
                    context.mounted &&
                    await context.submit("contacts/${peer.s('id')}", {
                          'blocked': true,
                        }) !=
                        null &&
                    context.mounted) {
                  context.back('removed');
                }
              },
            ),
        ]),
    ]);
  }
}
