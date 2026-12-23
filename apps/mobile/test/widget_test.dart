import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yoyo_mobile/main.dart';
import 'package:yoyo_mobile/ui.dart';

const other = {
  'id': 'yan',
  'title': '小颜',
  'displayName': '小颜',
  'avatarAsset': 'art/face4.webp',
  'friend': true,
};

Data pack(int i) => {
  'id': i,
  'backgroundId': i == 4 ? 505 : i + 8,
  'frameAsset': 'frame-$i',
  'bubbleAsset': 'bubble-$i',
  'wallAsset': 'wall-$i',
  'bannerAsset': 'card-$i',
  'status': 'published',
  'featured': true,
  'carouselEnabled': true,
  'carouselRank': i,
  'style': {
    'cut': [36, 30, 84, 44],
  },
};

class Fixture extends Client {
  List<Data>? custom;
  Data? publishedContent;

  Fixture({bool small = false}) {
    loading = false;
    installContent({
      'revision': '1',
      'art': [
        for (int i in [1, 2, 3, 4, 5, 917]) pack(i),
      ],
      'items': [
        for (int i = 0; i < 5; i++)
          {
            'id': i,
            'kind': 'entry',
            'title': ['气泡', '头像框', '主题', '名片', '背景'][i],
            'status': 'published',
          },
        {
          'kind': 'cover',
          'id': 988,
          'title': '春风',
          'code': 'cover/988',
          'status': 'published',
          'asset': 'landscape',
        },
        {
          'kind': 'face',
          'id': 74,
          'title': '旧头像',
          'code': 'face/74',
          'status': 'archived',
          'asset': 'legacy',
        },
        {'kind': 'category', 'id': 35, 'title': '音乐', 'status': 'published'},
        {'kind': 'status', 'id': 0, 'title': '在线', 'status': 'published'},
        {'kind': 'status', 'id': 1, 'title': '隐身', 'status': 'published'},
        {'kind': 'status', 'id': 999, 'title': '忙碌', 'status': 'published'},
      ],
    });
    data = {
      'sandbox': true,
      'flags': {'commerce.decorations.buy': true},
      'me': {
        'id': 'me',
        'displayName': '小叶',
        'avatarAsset': 'art/face0.webp',
        'settings': {
          'theme': small ? 'dark' : 'light',
          'font': small ? 1.15 : 1.0,
        },
      },
      'users': [other],
      'conversations': [
        {
          'id': 'pair',
          'peerId': 'yan',
          'title': '小颜',
          'avatarAsset': 'art/face4.webp',
          'kind': 'direct',
          'seq': 5,
          'unread': 3,
          'preview': '明天见',
        },
        {
          'id': 'group',
          'title': '周末去哪里玩儿',
          'avatarAsset': 'art/cover2.webp',
          'kind': 'group',
          'count': 5,
          'seq': 2,
          'unread': 0,
          'preview': '小夏：记得带上野餐垫',
        },
      ],
    };
  }
  final messages = <Data>[];
  final calls = <String>[];
  final decorationOwned = <Data>[];
  final favorites = <Data>[], history = <Data>[];
  final equipped = {'bubble': 0, 'frame': 0};
  Data? profileBody;
  int coins = 120;
  bool failOnce = false;
  final ids = <String>[];
  int refreshCount = 0;
  @override
  Future<void> refresh() {
    refreshCount++;
    return super.refresh();
  }

  @override
  Future<Data> call(String path, [Data? body]) async {
    calls.add(path);
    if (path == 'content') return publishedContent ?? content;
    if (path.startsWith('history?') ||
        path.startsWith('chats/pair/messages?')) {
      final kinds = Uri.parse(path).queryParameters['kind']?.split(',');
      return {
        'data': messages
            .where((m) => kinds == null || kinds.contains(m.s('kind')))
            .toList(),
      };
    }
    if (path == 'chats/pair/messages') {
      if (body == null) {
        return {
          'data': [...messages],
        };
      }
      ids.add(body.s('clientId'));
      if (failOnce) {
        failOnce = false;
        throw const ClientError('消息未送达');
      }
      final m = {
        'body': body['text'],
        'kind': 'text',
        'seq': messages.length + 1,
        'id': 'm${messages.length}',
        'sender': me,
        'senderId': 'me',
        'mine': true,
      };
      messages.add(m);
      return m;
    }
    if (path == 'profile') {
      profileBody = body;
      for (final field in ['settings', 'profile']) {
        if (body?[field] != null) {
          me[field] = {...me.item(field), ...body!.item(field)};
        }
      }
    }
    if (path == 'decorations') {
      const titles = ['云朵邮局', '桃桃汽水', '星愿列车', '青竹茶会', '霓虹电玩'];
      return {
        'collections':
            custom ??
            [
              for (var i = 1; i <= 5; i++)
                {
                  ...pack(i),
                  'title': titles[i - 1],
                  'tags': i == 4 ? '绿色 熊猫' : '',
                  'slogan': '今天也要开心',
                },
            ],
        'catalog': [
          for (var i = 1; i <= 5; i++)
            for (final kind in ['bubble', 'frame'])
              {
                'id': i,
                'kind': kind,
                'permanentPrice': kind == 'bubble' ? 60 : 80,
                'monthlyPrice': kind == 'bubble' ? 10 : 12,
              },
        ],
        'owned': [...decorationOwned],
        'favorites': [...favorites],
        'history': [...history],
        'equipped': {...equipped},
        'wallet': {'coins': coins},
      };
    }
    if (path == 'decorations/favorite') {
      favorites.removeWhere(
        (v) =>
            v.s('kind') == body!.s('kind') && v.n('itemId') == body.n('itemId'),
      );
      if (body!.yes('saved')) favorites.add(body);
      return {'ok': true};
    }
    if (path == 'decorations/purchase' || path == 'decorations/equip') {
      final id = body!.n('itemId');
      final set = body.s('kind') == 'set';
      final permanent = body.s('plan') == 'permanent';
      var cost = 0;
      for (final kind in set ? ['frame', 'bubble'] : [body.s('kind')]) {
        if (body.yes('equip') || path == 'decorations/equip') {
          equipped[kind] = id;
        }
        if (path == 'decorations/equip') continue;
        bool matches(Data v) => v.s('kind') == kind && v.n('itemId') == id;
        final prev = decorationOwned.where(matches).firstOrNull;
        if (set && prev != null && (!permanent || prev.yes('permanent'))) {
          continue;
        }
        cost += kind == 'bubble'
            ? (permanent ? 60 : 10)
            : (permanent ? 80 : 12);
        decorationOwned.removeWhere(matches);
        decorationOwned.add({
          'kind': kind,
          'itemId': id,
          'permanent': permanent,
          if (!permanent) 'expiresAt': '2030-01-10T12:00:00Z',
        });
      }
      if (path == 'decorations/purchase') {
        expect(body.s('clientId'), isNotEmpty);
        expect(body.n('expectedPrice'), cost);
        coins -= cost;
        history.add({...body, 'price': cost, 'time': '2026-12-19T12:00:00Z'});
      }
      return {'ok': true};
    }
    if (path.startsWith('posts?')) {
      return {
        'data': [
          {
            'id': '1',
            'body': '蓝天白云',
            'person': other,
            'likes': [me],
          },
        ],
      };
    }
    return {};
  }

  @override
  Future<void> saveDraft(String chat, String value) async {
    drafts[chat] = value;
  }
}

Future<Fixture> start(WidgetTester t, {bool small = false}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = small ? const Size(320, 568) : const Size(390, 844);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
    (_) async => null,
  );
  final api = Fixture(small: small);
  await t.pumpWidget(YoyoApp(client: api));
  await t.pumpAndSettle();
  addTearDown(api.dispose);
  return api;
}

Future<void> tap(WidgetTester t, String label) async {
  await t.tap(find.text(label).last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('My Files hides voice notes but keeps uploaded audio files', (
    t,
  ) async {
    final api = await start(t);
    api.messages.addAll([
      for (final (kind, name) in [
        ('audio', 'voice-1.m4a'),
        ('file', 'song.mp3'),
      ])
        {
          'chat': 'pair',
          'sender': other,
          'kind': kind,
          'media': {'name': name, 'kind': kind},
        },
    ]);
    final home = t.element(find.byType(YoyoHome));
    unawaited(home.go(const FilesPage()));
    await t.pumpAndSettle();
    expect(find.text('song.mp3'), findsOneWidget);
    expect(find.text('voice-1.m4a'), findsNothing);

    unawaited(
      t
          .element(find.byType(FilesPage))
          .go(FilesPage(thread: api.thread('pair'))),
    );
    await t.pumpAndSettle();
    expect(find.text('song.mp3'), findsOneWidget);
    expect(find.text('voice-1.m4a'), findsOneWidget);
  });

  testWidgets(
    'Story camera tools remain usable on a small screen without a camera',
    (t) async {
      final api = await start(t, small: true);
      api.data['flags'] = {
        'social.stories.view': true,
        'social.stories.publish': true,
        'social.chat.media': true,
        'social.dynamic.publish': true,
      };
      api.emit();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('toggle-stories')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('add-story')));
      await t.pump();
      await t.pump(const Duration(seconds: 10));
      expect(find.text('重试'), findsOneWidget);
      expect(find.byType(StoryCameraPage), findsOneWidget);
      expect(find.text('Boomerang'), findsOneWidget);
      await tap(t, 'REEL');
      expect(find.text('免提录制'), findsOneWidget);
      await tap(t, 'POST');
      await tap(t, 'STORY');
      await tap(t, 'Layout');
      expect(find.text('1/4'), findsOneWidget);
      await tap(t, '切换布局');
      expect(find.text('1/2'), findsOneWidget);
      await tap(t, '退出拼图');
      await t.tap(find.byIcon(Icons.settings_outlined));
      await t.pumpAndSettle();
      expect(find.text('显示网格'), findsOneWidget);
      await tap(t, '完成');
      await tap(t, 'Create');
      expect(find.byType(TextField), findsOneWidget);
      await t.enterText(find.byType(TextField), '云边见');
      await tap(t, '完成');
      expect(find.text('发布限时动态'), findsOneWidget);
      expect(find.text('云边见'), findsOneWidget);
      await tap(t, '好友可见');
      await tap(t, '仅自己可见');
      expect(find.text('仅自己可见'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  for (final small in [false, true]) {
    testWidgets(
      'Story drawer opens behind the inbox by pulling a chat, small=$small',
      (t) async {
        final api = await start(t, small: small);
        final now = DateTime.now();
        Data item(
          String id,
          String who,
          int minutes, {
          bool seen = false,
          bool gone = false,
        }) => {
          'id': id,
          'person': {
            'id': who,
            'displayName': who,
            'avatarAsset': other['avatarAsset'],
          },
          'time': now.subtract(Duration(minutes: minutes)).toIso8601String(),
          'expires': now.add(Duration(hours: gone ? -1 : 22)).toIso8601String(),
          'viewed': seen,
          'media': 'test-$id',
          'mediaKind': 'image',
        };
        expect(find.text('限时动态'), findsNothing);
        api.data['flags'] = {
          'social.stories.view': true,
          'social.stories.publish': true,
          'social.chat.media': true,
        };
        api.data['stories'] = <Data>[
          item('gone', '过期', 66, gone: true),
          item('seen', '小乐', 1, seen: true),
          item('old', '夏天的第一场暴雨', 100),
          item('new', '夏天的第一场暴雨', 3, seen: true),
          item('fresh', '小悦', 2),
        ];
        api.emit();
        await t.pumpAndSettle();
        final panel = find.byKey(const ValueKey('inbox-panel'));
        final toggle = find.byKey(const ValueKey('toggle-stories'));
        final search = find.byType(SearchBarButton).first;
        final top = t.getTopLeft(search).dy;
        final closed = t.getTopLeft(panel).dy;
        await t.drag(find.text('小颜').first, const Offset(0, 115));
        await t.pumpAndSettle();
        final distance = t.getTopLeft(panel).dy - closed;
        expect(distance, inInclusiveRange(88, 100));
        expect(t.getTopLeft(search).dy, closeTo(top + distance, .01));
        expect(
          t.getBottomLeft(find.byType(StoryRail)).dy,
          closeTo(t.getTopLeft(panel).dy, .01),
        );
        expect(
          find.descendant(of: panel, matching: find.byType(StoryRail)),
          findsNothing,
        );
        expect(find.text('你的动态'), findsOneWidget);
        expect(find.text('过期'), findsNothing);
        final latest = find.text('小悦'), older = find.text('夏天的第一场暴雨');
        expect(older, findsOneWidget);
        expect(t.getCenter(latest).dx, lessThan(t.getCenter(older).dx));
        expect(
          t.getCenter(older).dx,
          lessThan(t.getCenter(find.text('小乐')).dx),
        );
        expect(find.byKey(const ValueKey('add-story')), findsOneWidget);
        expect(
          t.getSize(find.byKey(const ValueKey('story-ring-小悦-new'))).width,
          lessThanOrEqualTo(60),
        );
        expect(
          find.byKey(const ValueKey('story-ring-小乐-seen')),
          findsOneWidget,
        );
        await t.drag(search, const Offset(0, -28));
        await t.pumpAndSettle();
        expect(t.getTopLeft(search).dy, top);
        await t.tap(toggle);
        await t.pumpAndSettle();
        expect(t.getTopLeft(search).dy, greaterThan(top));
        api.data['flags'] = {'social.stories.view': true};
        api.emit();
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('add-story')), findsNothing);
        expect(find.text('你的动态'), findsNothing);
        await t.tap(find.byKey(const ValueKey('profile-avatar')));
        await t.pumpAndSettle();
        expect(find.byType(ProfileDrawer), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'Story drag waits for the first row and a second pull refreshes the inbox',
    (t) async {
      final api = await start(t);
      api.data['flags'] = {
        'social.stories.view': true,
        'social.stories.publish': true,
        'social.chat.media': true,
      };
      api.data['conversations'] = [
        for (var i = 0; i < 24; i++)
          {'id': 'group$i', 'title': '聊天$i', 'kind': 'group', 'seq': 2},
      ];
      api.emit();
      await t.pumpAndSettle();
      final panel = find.byKey(const ValueKey('inbox-panel'));
      final top = t.getTopLeft(panel).dy;
      final refreshes = api.refreshCount;
      Future<void> drag(double dy) async {
        await t.dragFrom(const Offset(175, 380), Offset(0, dy));
        await t.pumpAndSettle();
      }

      await drag(-290);
      await drag(85);
      expect(t.getTopLeft(panel).dy, top);
      expect(find.byType(SearchBarButton).hitTestable(), findsNothing);
      await drag(325);
      final opened = t.getTopLeft(panel).dy;
      expect(opened - top, inInclusiveRange(88, 100));
      expect(api.refreshCount, refreshes);
      await drag(340);
      expect(api.refreshCount, refreshes + 1);
      expect(t.getTopLeft(panel).dy, opened);
      await drag(-26);
      expect(t.getTopLeft(panel).dy, top);
      expect(find.byType(SearchBarButton).hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Unread story rings follow every clip without affecting group marks or chat entry',
    (t) async {
      final api = await start(t);
      api.data['flags'] = {'social.stories.view': true};
      Data item(String id, bool viewed) => {
        'id': id,
        'person': other,
        'media': 'image-$id',
        'viewed': viewed,
        'caption': id,
        'time': DateTime.now().toIso8601String(),
        'expires': DateTime.now()
            .add(const Duration(hours: 2))
            .toIso8601String(),
      };
      final second = item('second', false);
      api.data['stories'] = <Data>[item('first', true), second];
      api.emit();
      await t.pumpAndSettle();
      final ring = find.byKey(const ValueKey('unread-story-outline'));
      expect(ring, findsOneWidget);
      expect(find.byIcon(CI.person_2_fill), findsWidgets);
      await t.tapAt(t.getCenter(ring));
      await t.pump();
      await t.pump(const Duration(milliseconds: 550));
      expect(find.byType(StoryViewerPage), findsOneWidget);
      expect(find.text('second'), findsOneWidget);
      await t.tap(find.byIcon(CI.xmark).last);
      await t.pumpAndSettle();
      second['viewed'] = true;
      api.emit();
      await t.pumpAndSettle();
      expect(ring, findsNothing);
      expect(find.byIcon(CI.person_2_fill), findsWidgets);
      await t.tap(find.text('明天见'));
      await t.pumpAndSettle();
      expect(find.byType(StoryViewerPage), findsNothing);
      expect(find.byType(ChatPage), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'An existing Story keeps a separate add button and revocation closes the viewer',
    (t) async {
      final api = await start(t);
      api.data['flags'] = {
        'social.stories.view': true,
        'social.stories.publish': true,
        'social.chat.media': true,
      };
      api.data['stories'] = <Data>[
        {
          'id': 'own',
          'person': api.me,
          'mine': true,
          'media': 'own',
          'expires': DateTime.now()
              .add(const Duration(hours: 5))
              .toIso8601String(),
          'caption': '我的第一条',
        },
      ];
      api.emit();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('toggle-stories')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('add-story')), findsOneWidget);
      await t.tap(find.text('你的动态'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(StoryViewerPage), findsOneWidget);
      expect(find.text('我的第一条'), findsOneWidget);
      api.data['stories'] = <Data>[];
      api.emit();
      await t.pumpAndSettle();
      expect(find.byType(StoryViewerPage), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'art comes from the remote catalog with stable references and independent background IDs',
    (t) async {
      final files = (await AssetManifest.loadFromAssetBundle(
        rootBundle,
      )).listAssets();
      expect(
        files.where(
          (f) => f.startsWith('assets/dress/') || f.startsWith('assets/art/'),
        ),
        isEmpty,
      );
      final api = Fixture();
      addTearDown(api.dispose);
      expect(api.dress(917)?.frame, 'frame-917');
      expect(api.dress(4)?.cut.isEmpty, isFalse);
      expect(api.background(505), 'card-4');
      expect(api.background(505, wall: true), 'wall-4');
      expect(api.background(988), 'landscape');
      expect(api.imageId('face/74'), 'legacy');
      expect(api.options('face'), isEmpty);
    },
  );
  testWidgets('video invite and message banner work above the navigator', (
    t,
  ) async {
    final api = await start(t, small: true);
    api.me.item('settings')['notifications'] = false;
    api.data['calls'] = [
      {'id': 'incoming', 'chat': 'pair', 'mode': 'video', 'myState': 'invited'},
    ];
    api.notifyListeners();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('邀请你视频通话'), findsOneWidget);
    final banner = find.byType(IncomingCallOverlay);
    Finder action(String name) => find.descendant(
      of: banner,
      matching: find.byWidgetPredicate((w) => w is Tap && w.label == name),
    );
    expect(action('接听'), findsOneWidget);
    expect(action('拒绝'), findsOneWidget);
    expect(find.text('关相机'), findsNothing);
    expect(api.calls.where((path) => path.endsWith('/token')), isEmpty);
    await t.tap(action('拒绝'));
    await t.pumpAndSettle();
    expect(api.calls, contains('calls/incoming/action'));
    api.data['calls'] = [];
    api.me['settings'] = {
      'theme': 'dark',
      'notifications': true,
      'sound': false,
      'vibrate': false,
    };
    api.conversations.first['unread'] = 4;
    api.notifyListeners();
    await t.pumpAndSettle();
    expect(action('关闭提醒'), findsOneWidget);
    await t.tap(action('关闭提醒'));
    await t.pumpAndSettle();
    expect(action('关闭提醒'), findsNothing);
    expect(t.takeException(), isNull);
  });
  for (final small in [false, true]) {
    testWidgets('three default tabs and space scopes, small=$small', (t) async {
      await start(t, small: small);
      expect(find.text('小叶'), findsOneWidget);
      expect(find.text('明天见'), findsOneWidget);
      await tap(t, '联系人');
      expect(find.text('群通知'), findsOneWidget);
      await tap(t, '空间');
      expect(find.text('朋友'), findsOneWidget);
      expect(find.text('广场'), findsOneWidget);
      await tap(t, '广场');
      expect(find.text('蓝天白云'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('type and send a real payload from inbox', (t) async {
    final api = await start(t);
    await tap(t, '小颜');
    await t.enterText(find.byType(TextField).last, '测试消息');
    await t.pump();
    await tap(t, '发送');
    expect(api.messages.single['body'], '测试消息');
    expect(find.text('测试消息'), findsOneWidget);
  });
  testWidgets('official account places its badge after the name', (t) async {
    final api = await start(t);
    api.data['users'] = [
      ...api.data['users'],
      {
        'id': 'official-yoyo',
        'displayName': 'YOYO 官方',
        'title': 'YOYO 官方',
        'avatarAsset': 'art/mascot.webp',
        'official': true,
        'profile': {'frame': 0, 'bubble': 0},
      },
    ];
    api.data['conversations'] = [
      ...api.data['conversations'],
      {
        'id': 'official-chat',
        'peerId': 'official-yoyo',
        'title': 'YOYO 官方',
        'avatarAsset': 'art/mascot.webp',
        'kind': 'direct',
        'official': true,
        'seq': 9,
        'unread': 1,
        'preview': '欢迎来到 YOYO',
      },
    ];
    api.notifyListeners();
    await t.pumpAndSettle();
    final row = find.byKey(const ValueKey('official-chat'));
    final face = find.descendant(of: row, matching: find.byType(Face));
    expect(find.text('YOYO 官方', findRichText: true), findsOneWidget);
    expect(find.byIcon(Icons.workspace_premium_rounded), findsOneWidget);
    expect(find.byType(OfficialBadge), findsNothing);
    expect(t.getRect(face).width, greaterThan(0));
    expect(t.takeException(), isNull);
  });
  for (final small in [false, true]) {
    testWidgets(
      'group badge overlays the avatar without shifting titles or previews, small=$small',
      (t) async {
        final api = await start(t, small: small);
        api.data['conversations'] = [
          ...api.conversations,
          {'id': 'self', 'title': '我的电脑', 'kind': 'self', 'seq': 1},
        ];
        api.notifyListeners();
        await t.pumpAndSettle();
        Finder inRow(String id, Finder match) =>
            find.descendant(of: find.byKey(ValueKey(id)), matching: match);
        final icon = find.byIcon(CupertinoIcons.person_2_fill);
        final badge = inRow('group', icon);
        expect(badge, findsOneWidget);
        expect(find.bySemanticsLabel('群聊头像'), findsOneWidget);
        for (final id in ['pair', 'self']) {
          expect(inRow(id, find.byType(Face)), findsOneWidget);
          expect(inRow(id, icon), findsNothing);
        }
        final background = find.ancestor(
          of: badge,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color == blue,
          ),
        );
        expect(background, findsOneWidget);
        final area = t.getRect(inRow('group', find.byType(Face)));
        final center = t.getCenter(badge);
        expect(area.contains(center), isTrue);
        expect(center.dx, greaterThan(area.center.dx));
        expect(center.dy, greaterThan(area.center.dy));
        expect(
          t.getTopLeft(find.text('周末去哪里玩儿')).dx,
          t.getTopLeft(find.text('小颜')).dx,
        );
        expect(
          t.getTopLeft(find.text('小夏：记得带上野餐垫')).dx,
          t.getTopLeft(find.text('明天见')).dx,
        );
        expect(t.getSize(inRow('pair', find.byType(Face))), area.size);
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets('space opens without legacy room controls', (t) async {
    await start(t);
    await tap(t, '空间');
    expect(find.text('朋友'), findsOneWidget);
    expect(find.text('广场'), findsOneWidget);
    expect(find.byTooltip('创建语音房'), findsNothing);
    expect(find.text('语音房'), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets('drag to clear one badge or all, leaving the inbox open', (
    t,
  ) async {
    final api = await start(t);
    await t.drag(find.text('3').first, const Offset(-110, 40));
    await t.pumpAndSettle();
    expect(api.calls, contains('chats/pair/preferences'));
    await t.drag(find.text('3').last, const Offset(60, -145));
    await t.pumpAndSettle();
    expect(api.calls, contains('inbox/read'));
    expect(find.text('小叶'), findsOneWidget);
  });
  testWidgets(
    'own messages align right, other messages align left and start at top',
    (t) async {
      final api = await start(t);
      api.messages.addAll([
        {
          'id': 'a',
          'seq': 1,
          'senderId': 'yan',
          'sender': other,
          'body': '左侧',
          'kind': 'text',
        },
        {
          'id': 'b',
          'seq': 2,
          'senderId': 'me',
          'sender': api.me,
          'body': '右侧',
          'kind': 'text',
        },
      ]);
      await tap(t, '小颜');
      expect(t.getCenter(find.text('左侧')).dx, lessThan(150));
      expect(t.getCenter(find.text('右侧')).dx, greaterThan(240));
      expect(t.getCenter(find.text('左侧')).dy, lessThan(250));
    },
  );
  testWidgets(
    'all art packs support both message directions and multiline text',
    (t) async {
      for (final id in [1, 2, 3, 4, 5, 917]) {
        final api = await start(t, small: id.isEven);
        final peer = id >= 5 ? 1 : id + 1;
        api.me['profile'] = {'bubble': id, 'frame': id};
        api.messages.addAll([
          {
            'id': 'left-$id',
            'seq': 1,
            'senderId': 'yan',
            'sender': {
              ...other,
              'profile': {'bubble': peer, 'frame': peer},
            },
            'body': '好',
            'kind': 'text',
          },
          {
            'id': 'right-$id',
            'seq': 2,
            'senderId': 'me',
            'sender': api.me,
            'body': '那就明天见！\n到了记得给我发个消息，我们在门口集合。',
            'kind': 'text',
          },
        ]);
        await tap(t, '小颜');
        final bubbles = t.widgetList<DressBubble>(find.byType(DressBubble));
        expect(bubbles.singleWhere((b) => b.outgoing).art.id, id);
        expect(bubbles.singleWhere((b) => !b.outgoing).art.id, peer);
        expect(find.byKey(ValueKey('dress-frame-$id')), findsWidgets);
        expect(find.byKey(ValueKey('dress-frame-$peer')), findsWidgets);
        expect(
          t.getCenter(find.text('好')).dx,
          lessThan(t.getCenter(find.textContaining('到了记得')).dx),
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      }
    },
  );
  testWidgets('retry keeps the same client id', (t) async {
    final api = await start(t);
    api.failOnce = true;
    await tap(t, '小颜');
    await t.enterText(find.byType(TextField).last, '断网重试');
    await t.pump();
    await tap(t, '发送');
    expect(api.messages, isEmpty);
    await t.tap(find.bySemanticsLabel('发送失败，点击重试').first);
    await t.pumpAndSettle();
    await tap(t, '重新发送');
    expect(api.ids, hasLength(2));
    expect(api.ids.first, api.ids.last);
  });
  testWidgets('profile pages keep content visible and actions compact', (
    t,
  ) async {
    final api = await start(t);
    api.me['profile'] = {'bubble': 1, 'frame': 2, 'cover': 3};
    await t.pumpWidget(
      Session(
        client: api,
        child: MaterialApp(home: ProfilePage(api.me)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('YOYO 号'), findsOneWidget);
    expect(find.text('编辑资料'), findsOneWidget);
    expect(find.text('分享名片'), findsOneWidget);
    expect(t.getRect(find.text('编辑资料')).height, lessThan(64));
    expect(t.getRect(find.text('分享名片')).height, lessThan(64));
    await t.tap(find.text('编辑资料'));
    await t.pumpAndSettle();
    expect(find.text('资料卡背景'), findsOneWidget);
    expect(find.text('昵称'), findsOneWidget);
    expect(find.text('完成'), findsOneWidget);
    await tap(t, '完成');
    expect(api.profileBody?.item('profile'), {'cover': 3});
  });
  Future<Fixture> shop(WidgetTester t, {bool small = false}) async {
    final api = await start(t, small: small);
    await t.pumpWidget(
      Session(
        client: api,
        child: MaterialApp(
          theme: small ? ThemeData.dark() : ThemeData.light(),
          home: const DressPage(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('个性装扮'), findsOneWidget);
    return api;
  }

  Future<void> press(WidgetTester t, String text) async {
    await t.tap(find.text(text).hitTestable().first);
    await t.pumpAndSettle();
  }

  Future<void> finishShop(WidgetTester t) async {
    await t.pump(const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox.shrink());
    expect(t.takeException(), isNull);
  }

  testWidgets(
    'recommendations have equal bounds and a single new item can replace the entire catalog',
    (t) async {
      final api = await shop(t);
      Size size(String key) => t.getSize(find.byKey(ValueKey(key)).first);
      expect(size('product-frame-1'), size('product-wall-1'));
      expect(size('product-frame-1'), size('product-bubble-1'));
      api.custom = [
        {
          ...pack(917),
          'title': '新气泡',
          'frameAsset': null,
          'wallAsset': null,
          'bannerAsset': null,
          'carouselEnabled': false,
        },
      ];
      api.installContent({...api.content, 'revision': '2'});
      api.emit();
      await t.pumpAndSettle();
      expect(find.text('精品套装'), findsNothing);
      expect(find.text('新气泡'), findsOneWidget);
      expect(find.text('立即试穿'), findsNothing);
      await press(t, '新气泡');
      expect(find.text('气泡详情'), findsOneWidget);
      expect(find.text('同系列装扮'), findsNothing);
      await finishShop(t);
    },
  );
  testWidgets('more recommendations opens a mixed, refreshable product list', (
    t,
  ) async {
    final api = await shop(t);
    final more = find.byKey(const ValueKey('more-精选推荐'));
    await t.ensureVisible(more);
    await t.pumpAndSettle();
    await t.tap(more);
    await t.pumpAndSettle();
    expect(find.text('精选推荐'), findsOneWidget);
    expect(find.text('装扮分类'), findsNothing);
    for (final kind in ['bubble', 'frame', 'wall']) {
      expect(find.byKey(ValueKey('product-$kind-1')), findsOneWidget);
    }
    api.custom = [];
    api.installContent({...api.content, 'revision': '3'});
    api.emit();
    await t.pumpAndSettle();
    expect(find.text('暂无精选装扮'), findsOneWidget);
    await finishShop(t);
  });
  testWidgets('search updates while products are removed', (t) async {
    final api = await shop(t);
    await t.tap(find.byTooltip('搜索装扮').first);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '熊猫');
    await t.pumpAndSettle();
    expect(find.text('青竹茶会'), findsWidgets);
    api.custom = [];
    api.installContent({...api.content, 'revision': '3'});
    api.emit();
    await t.pumpAndSettle();
    expect(find.text('没有找到相关装扮'), findsOneWidget);
    expect(find.text('青竹茶会'), findsNothing);
    await finishShop(t);
  });
  testWidgets('space navigation keeps the identity of each page', (t) async {
    final api = await start(t);
    api.installContent({
      ...api.content,
      'revision': '7',
      'config': {
        'tabs': ['messages', 'contacts', 'space'],
      },
    });
    api.emit();
    await t.pumpAndSettle();
    expect(find.text('空间'), findsWidgets);
    await tap(t, '空间');
    expect(find.text('朋友'), findsOneWidget);
    expect(find.text('广场'), findsOneWidget);
    await tap(t, '联系人');
    expect(find.text('新朋友'), findsWidgets);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'a live catalog change replaces template copy and handles retirement on the detail page',
    (t) async {
      final api = await shop(t);
      api.custom = [
        {...pack(917), 'title': '夏季限定', 'carouselAsset': 'custom-poster'},
      ];
      api.installContent({
        ...api.content,
        'revision': '2',
        'config': {'carouselSeconds': 0},
      });
      api.emit();
      await t.pumpAndSettle();
      final banner = find.byWidgetPredicate(
        (w) => w is ContentImage && w.asset == 'custom-poster',
      );
      expect(banner, findsOneWidget);
      expect(find.text('立即试穿'), findsNothing);
      await t.tap(find.ancestor(of: banner, matching: find.byType(Tap)).first);
      await t.pumpAndSettle();
      expect(find.text('套装详情'), findsOneWidget);
      api.custom = [];
      api.installContent({...api.content, 'revision': '3'});
      api.emit();
      await t.pumpAndSettle();
      expect(find.text('这件装扮已下架'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('暂无上架的装扮'), findsOneWidget);
      await finishShop(t);
    },
  );
  testWidgets('a calibration-only save redraws an already open frame detail', (
    t,
  ) async {
    final api = await shop(t);
    await press(t, '头像框');
    await press(t, '云朵邮局');
    expect(find.text('头像框详情'), findsOneWidget);
    final photo = find.byKey(const ValueKey('avatar-frame-avatar-1')).first;
    final artwork = find.byKey(const ValueKey('dress-frame-1')).first;
    final photoRect = t.getRect(photo);
    final center = t.getCenter(artwork);
    final width = t.getSize(artwork).width;
    expect(width, closeTo(96 * 512 / 320, .001));
    expect(photoRect.width, closeTo(96, .001));
    final changes = {
      'frameScale': 0.92,
      'frameOffsetX': -13,
      'frameOffsetY': 17,
    };
    api.publishedContent = {
      ...api.content,
      'revision': '2',
      'art': [
        for (final item in api.content.list('art'))
          if (item.n('id') == 1)
            {
              ...item,
              'style': {...item.item('style'), 'frame': changes},
            }
          else
            item,
      ],
    };
    await api.refreshContent();
    await t.pumpAndSettle();
    expect(find.text('头像框详情'), findsOneWidget);
    expect(t.widget<ContentImage>(artwork).asset, 'frame-1');
    expect(t.getRect(photo), photoRect);
    final shift = t.getCenter(artwork) - center;
    expect(shift.dx, closeTo(-13 * width / 512, .001));
    expect(shift.dy, closeTo(17 * width / 512, .001));
    final painted = t.getBottomRight(artwork) - t.getTopLeft(artwork);
    expect(painted.dx, closeTo(width * .92, .001));
    expect(painted.dy, closeTo(width * .92, .001));
    await finishShop(t);
  });
  testWidgets('decoration shop supports permanent ownership and reuse', (
    t,
  ) async {
    final api = await shop(t);
    await press(t, '气泡');
    await press(t, '云朵邮局');
    expect(find.text('120'), findsOneWidget);
    await press(t, '永久拥有');
    await press(t, '购买并使用 · 60 钻石');
    expect(find.text('购买云朵邮局气泡？'), findsOneWidget);
    await press(t, '购买');
    expect(api.decorationOwned, hasLength(1));
    expect(api.equipped['bubble'], 1);
    expect(api.coins, 60);
    await press(t, '卸下装扮');
    expect(api.equipped['bubble'], 0);
    await press(t, '立即使用');
    expect(api.equipped['bubble'], 1);
    expect(api.coins, 60);
    await finishShop(t);
  });
  testWidgets('small shop previews, cancels, renews and upgrades a frame', (
    t,
  ) async {
    final api = await shop(t, small: true);
    await press(t, '头像框');
    await press(t, '云朵邮局');
    await press(t, '购买并使用 · 12 钻石');
    await press(t, '取消');
    expect(api.coins, 120);
    expect(api.calls, isNot(contains('decorations/purchase')));
    for (final label in ['购买并使用 · 12 钻石', '续期 30 天', '永久拥有']) {
      if (!label.startsWith('购买')) {
        expect(find.text('续期 30 天'), findsNothing);
        await press(t, '续期');
      }
      await press(t, label);
      await press(t, '购买');
      await t.pump(const Duration(seconds: 3));
      expect(api.equipped['frame'], 1);
      if (label != '永久拥有') {
        expect(find.textContaining('到期'), findsOneWidget);
        expect(
          t.getSize(find.byKey(const ValueKey('dress-actions'))).height,
          lessThan(80),
        );
        expect(find.text('头像框详情').hitTestable(), findsOneWidget);
      }
    }
    expect(api.coins, 16);
    expect(api.decorationOwned.single.yes('permanent'), isTrue);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await press(t, '气泡');
    await press(t, '云朵邮局');
    await t.ensureVisible(find.text('永久拥有'));
    await press(t, '永久拥有');
    expect(find.text('44'), findsOneWidget);
    expect(api.coins, 16);
    await finishShop(t);
  });
  testWidgets('a set charges only missing pieces and can be saved and reset', (
    t,
  ) async {
    final api = await shop(t);
    api.decorationOwned.add({'kind': 'bubble', 'itemId': 1, 'permanent': true});
    await press(t, '我的');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await press(t, '头像框');
    await press(t, '套装');
    await press(t, '云朵邮局');
    expect(find.textContaining('仅需购买头像框'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('收藏装扮').first);
    await t.pumpAndSettle();
    expect(api.favorites.single.s('kind'), 'set');
    await press(t, '购买并使用 · 12 钻石');
    await press(t, '购买');
    expect(api.equipped, {'bubble': 1, 'frame': 1});
    expect(api.coins, 108);
    await press(t, '卸下装扮');
    expect(api.equipped, {'bubble': 0, 'frame': 0});
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('装扮分类'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await press(t, '我的');
    await press(t, '我的收藏 · 1');
    await press(t, '云朵邮局');
    expect(find.text('云朵邮局套装'), findsOneWidget);
    await finishShop(t);
  });
  Future<void> popShop(WidgetTester t) async {
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
  }

  testWidgets(
    'wardrobe categories return home and nested previews return to their source',
    (t) async {
      final api = await shop(t);
      expect(find.text('首页'), findsNothing);
      expect(find.text('种草'), findsNothing);
      expect(find.text('分类'), findsNothing);
      expect(t.getCenter(find.text('我的')).dy, lessThan(60));
      for (final item in ['气泡', '头像框', '主题', '名片', '背景']) {
        await press(t, item);
        expect(find.text(item == '主题' ? '个性主题' : '装扮分类'), findsOneWidget);
        if (item == '头像框') {
          await press(t, '云朵邮局');
          await t.ensureVisible(find.text('气泡').first);
          await press(t, '气泡');
          expect(find.text('气泡详情'), findsOneWidget);
          await popShop(t);
          expect(find.text('头像框详情'), findsOneWidget);
          await popShop(t);
          expect(find.text('全部头像框'), findsOneWidget);
        }
        await t.tap(find.byTooltip('返回').first);
        await t.pumpAndSettle();
        expect(find.text('个性装扮'), findsOneWidget);
      }
      expect(api.profileBody, isNull);
      expect(api.coins, 120);
      await finishShop(t);
    },
  );

  testWidgets(
    'wardrobe keeps a filter and reuses a rented frame without purchasing',
    (t) async {
      final api = await shop(t, small: true);
      api.decorationOwned.addAll([
        {'kind': 'frame', 'itemId': 1, 'expiresAt': '2030-01-10T12:00:00Z'},
        {'kind': 'bubble', 'itemId': 2, 'permanent': true},
      ]);
      await press(t, '我的');
      expect(find.text('已拥有 · 2'), findsOneWidget);
      expect(find.text('我的收藏 · 0'), findsOneWidget);
      expect(find.text('购买记录'), findsNothing);
      expect(find.text('恢复默认'), findsNothing);
      await press(t, '头像框');
      expect(find.byKey(const ValueKey('product-bubble-2')), findsNothing);
      await press(t, '云朵邮局');
      expect(find.text('120'), findsNothing);
      expect(find.text('立即使用'), findsOneWidget);
      expect(find.text('购买并使用 · 12 钻石'), findsNothing);
      await press(t, '立即使用');
      expect(api.equipped['frame'], 1);
      expect(api.coins, 120);
      await popShop(t);
      expect(find.text('使用中'), findsOneWidget);
      expect(find.byKey(const ValueKey('product-bubble-2')), findsNothing);
      await press(t, '我的收藏 · 0');
      expect(find.text('还没有收藏装扮'), findsOneWidget);
      await press(t, '已拥有 · 2');
      expect(find.byKey(const ValueKey('product-bubble-2')), findsOneWidget);
      await t.tap(find.byTooltip('更多操作'));
      await t.pumpAndSettle();
      await press(t, '购买记录');
      expect(find.text('暂无购买记录'), findsOneWidget);
      await popShop(t);
      for (final confirm in ['取消', '恢复']) {
        await t.tap(find.byTooltip('更多操作'));
        await t.pumpAndSettle();
        await press(t, '恢复默认');
        expect(find.text('恢复默认装扮？'), findsOneWidget);
        await press(t, confirm);
        expect(api.equipped['frame'], confirm == '取消' ? 1 : 0);
      }
      expect(api.decorationOwned, hasLength(2));
      expect(api.calls, isNot(contains('decorations/purchase')));
      expect(api.profileBody, isNull);
      await finishShop(t);
    },
  );

  testWidgets(
    'wardrobe opens selected theme and backgrounds with no automatic change',
    (t) async {
      final api = await shop(t);
      await press(t, '我的');
      await press(t, '主题');
      await press(t, '桃桃汽水');
      expect(find.text('桃桃汽水主题'), findsOneWidget);
      expect(api.profileBody, isNull);
      await press(t, '使用主题');
      await popShop(t);
      expect(find.text('我的装扮'), findsOneWidget);
      expect(api.settings.n('appearance'), 2);
      await press(t, '名片');
      await press(t, '云朵邮局');
      expect(find.text('设为资料卡背景'), findsOneWidget);
      await popShop(t);
      await press(t, '背景');
      await press(t, '青竹茶会');
      expect(find.text('设为聊天背景'), findsOneWidget);
      await popShop(t);
      await popShop(t);
      expect(find.text('个性装扮'), findsOneWidget);
      expect(api.profileBody, {
        'settings': {'appearance': 2},
      });
      await finishShop(t);
    },
  );

  testWidgets('looks page and featured products keep home scroll position', (
    t,
  ) async {
    final api = await shop(t);
    final list = find.byKey(const PageStorageKey('dress-home'));
    await t.drag(list, const Offset(0, -208));
    await t.pumpAndSettle();
    final more = find.byKey(const ValueKey('more-精品套装'));
    await t.ensureVisible(more);
    await t.pumpAndSettle();
    final original = t.getCenter(more);
    await t.tap(more);
    await t.pumpAndSettle();
    expect(find.text('穿搭灵感'), findsOneWidget);
    await press(t, '试穿同款');
    expect(find.text('套装详情'), findsOneWidget);
    await popShop(t);
    await popShop(t);
    expect(t.getCenter(more), original);
    expect(api.coins, 120);
    await finishShop(t);
  });

  testWidgets('search by theme, preview free backgrounds without paying', (
    t,
  ) async {
    final api = await shop(t);
    await t.tap(find.byTooltip('搜索装扮').first);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '熊猫');
    await t.pumpAndSettle();
    expect(find.text('青竹茶会'), findsNWidgets(5));
    expect(find.text('云朵邮局'), findsNothing);
    await press(t, '背景');
    await press(t, '设为聊天背景');
    expect(api.profileBody!.item('settings').n('wallpaper'), 505);
    expect(api.coins, 120);
    await finishShop(t);
  });
  testWidgets('free theme changes preserve wallpaper, mode and paid items', (
    t,
  ) async {
    final api = await shop(t);
    api.settings['wallpaper'] = 9;
    api.equipped['frame'] = 1;
    await press(t, '主题');
    await press(t, '桃桃汽水');
    expect(api.profileBody, isNull);
    await press(t, '使用主题');
    expect(api.profileBody, {
      'settings': {'appearance': 2},
    });
    expect(api.settings.n('wallpaper'), 9);
    expect(api.settings.s('theme'), 'light');
    expect(api.settings.n('appearance'), 2);
    await press(t, '默认');
    await press(t, '使用主题');
    expect(api.settings.n('appearance'), 0);
    expect(api.equipped['frame'], 1);
    expect(api.coins, 120);
    await finishShop(t);
  });
  testWidgets('owned filter and custom preview only change the preview', (
    t,
  ) async {
    final api = await shop(t);
    await press(t, '气泡');
    await press(t, '只看已拥有');
    expect(find.text('暂无已拥有的气泡'), findsOneWidget);
    await press(t, '去挑选');
    await press(t, '青竹茶会');
    final button = find
        .ancestor(of: find.text('试写一句话'), matching: find.byType(Tap))
        .first;
    expect(t.getSize(button).height, greaterThanOrEqualTo(44));
    await press(t, '试写一句话');
    await t.enterText(find.byType(TextField), '今天见面吗？');
    await press(t, '确定');
    await press(t, '同款背景');
    expect(find.text('今天见面吗？'), findsOneWidget);
    expect(api.messages, isEmpty);
    expect(api.coins, 120);
    expect(api.profileBody, isNull);
    await finishShop(t);
  });
  testWidgets('other profiles show readable contact actions', (t) async {
    final api = await start(t);
    final friend = {
      ...other,
      'number': '10001',
      'status': '在线',
      'profile': {'cover': 1},
      'likes': 2,
    };
    await t.pumpWidget(
      Session(
        client: api,
        child: MaterialApp(home: ProfilePage(friend)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('音视频通话'), findsOneWidget);
    expect(find.text('发消息'), findsOneWidget);
    expect(find.textContaining('YOYO 号'), findsOneWidget);
    expect(t.getRect(find.text('音视频通话')).height, lessThan(64));
    expect(t.getRect(find.text('发消息')).height, lessThan(64));
  });
  testWidgets('business card picker has a normal page layout', (t) async {
    final api = await start(t);
    await t.pumpWidget(
      Session(
        client: api,
        child: MaterialApp(home: ForwardPage(personOnly: true)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('选择联系人'), findsOneWidget);
    expect(find.text('我的好友'), findsOneWidget);
    expect(find.byType(CupertinoSearchTextField), findsOneWidget);
  });
  testWidgets('custom overlays handle confirm, input, choices and dates', (
    t,
  ) async {
    final api = await start(t);
    await t.pumpWidget(
      Session(
        client: api,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  Tap(
                    label: '确认',
                    child: const Text('确认'),
                    onTap: () => context.confirm('确认标题', detail: '确认内容'),
                  ),
                  Tap(
                    label: '输入',
                    child: const Text('输入'),
                    onTap: () => context.ask('输入标题', hint: '输入内容'),
                  ),
                  Tap(
                    label: '选项',
                    child: const Text('选项'),
                    onTap: () => context.choose(['第一项', '第二项']),
                  ),
                  Tap(
                    label: '日期',
                    child: const Text('日期'),
                    onTap: () => pickDay(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('确认'));
    await t.pumpAndSettle();
    expect(find.text('确认标题'), findsOneWidget);
    expect(find.text('确认内容'), findsOneWidget);
    await t.tap(find.text('取消').last);
    await t.pumpAndSettle();
    await t.tap(find.text('输入'));
    await t.pumpAndSettle();
    expect(find.text('输入标题'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await t.tap(find.text('取消').last);
    await t.pumpAndSettle();
    await t.tap(find.text('选项'));
    await t.pumpAndSettle();
    expect(find.text('第一项'), findsOneWidget);
    await t.tap(find.text('第一项'));
    await t.pumpAndSettle();
    await t.tap(find.text('日期'));
    await t.pumpAndSettle();
    expect(find.text('选择日期'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    await t.tap(find.text('取消').last);
  });
  for (final small in [false, true]) {
    testWidgets(
      'nickname sheet stays anchored while keyboard opens and closes, small=$small',
      (t) async {
        await start(t, small: small);
        final home = t.element(find.byType(YoyoHome));
        unawaited(home.go(const EditProfilePage()));
        await t.pumpAndSettle();
        await tap(t, '昵称');
        final panel = find.byKey(const ValueKey('input-panel'));
        Finder inside(Finder item) =>
            find.descendant(of: panel, matching: item);
        final field = inside(find.byType(TextField));
        final title = inside(find.text('昵称'));
        final confirm = inside(find.widgetWithText(Primary, '确定'));
        final cancel = inside(find.widgetWithText(Primary, '取消'));
        final view = t.view.physicalSize;
        expect(t.getRect(panel).bottom, view.height);
        if (!small) {
          expect(t.getRect(panel).top, closeTo(view.height * .25, .5));
        }
        expect(t.getRect(panel).width, view.width);
        final box = t.widget<TextField>(field);
        expect(box.autofocus, isTrue);
        expect(box.controller!.text, '小叶');
        expect(box.controller!.selection.baseOffset, 2);
        expect(box.decoration!.filled, isTrue);
        final paper = t.widget<Material>(panel).color;
        final fill = box.decoration!.fillColor!;
        expect(fill, isNot(paper));
        expect(fill.computeLuminance() > paper!.computeLuminance(), small);
        expect(
          box.decoration!.focusedBorder!.borderSide.color,
          isNot(box.decoration!.enabledBorder!.borderSide.color),
        );
        final elements = [panel, title, field, cancel, confirm];
        final rects = elements.map(t.getRect).toList();
        addTearDown(t.view.resetViewInsets);
        for (final h in [80.0, small ? 265.0 : 325.0, 130.0, 0.0]) {
          t.view.viewInsets = FakeViewPadding(bottom: h);
          await t.pumpAndSettle();
          expect(elements.map(t.getRect).toList(), rects);
          expect(t.getRect(confirm).bottom, lessThanOrEqualTo(view.height - h));
          expect(t.takeException(), isNull);
        }
        await t.enterText(field, '   ');
        await t.pump();
        expect(t.widget<Primary>(confirm).tap, isNull);
        await t.enterText(field, '  新昵称  ');
        await t.pump();
        await t.tap(confirm);
        await t.pumpAndSettle();
        expect(find.text('新昵称'), findsOneWidget);
        await tap(t, '昵称');
        await t.enterText(field, '不保存');
        await t.pump();
        await t.tap(cancel);
        await t.pumpAndSettle();
        expect(find.text('新昵称'), findsOneWidget);
        expect(find.text('不保存'), findsNothing);
      },
    );
  }
  testWidgets('input keeps the draft and caret when the keyboard reopens', (
    t,
  ) async {
    await start(t);
    final home = t.element(find.byType(YoyoHome));
    final result = home.ask('修改备注', initial: '小颜');
    await t.pump();
    final panel = find.byKey(const ValueKey('input-panel'));
    final firstFrame = t.getRect(panel);
    expect(firstFrame.bottom, t.view.physicalSize.height);
    await t.pumpAndSettle();
    final field = find.descendant(of: panel, matching: find.byType(TextField));
    expect(t.testTextInput.isVisible, isTrue);
    addTearDown(t.view.resetViewInsets);
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pumpAndSettle();
    const draft = TextEditingValue(
      text: '小颜同学',
      selection: TextSelection.collapsed(offset: 2),
    );
    t.testTextInput.updateEditingValue(draft);
    await t.pump();
    t.testTextInput.hide();
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pumpAndSettle();
    expect(t.getRect(panel), firstFrame);
    expect(t.widget<TextField>(field).controller!.value, draft);
    await t.showKeyboard(field);
    t.view.viewInsets = const FakeViewPadding(bottom: 338);
    await t.pumpAndSettle();
    expect(t.getRect(panel), firstFrame);
    expect(t.widget<TextField>(field).controller!.value, draft);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.byType(YoyoHome), findsOneWidget);
    expect(panel, findsNothing);
    expect(await result, draft.text);
  });
  testWidgets(
    'multiline sheet can scroll on a short display with a tall keyboard',
    (t) async {
      await start(t, small: true);
      final home = t.element(find.byType(YoyoHome));
      final result = home.ask('编辑群公告', limit: 1000, lines: 4);
      await t.pumpAndSettle();
      addTearDown(t.view.resetViewInsets);
      t.view.viewInsets = const FakeViewPadding(bottom: 330);
      await t.pumpAndSettle();
      final panel = find.byKey(const ValueKey('input-panel'));
      final field = find.descendant(
        of: panel,
        matching: find.byType(TextField),
      );
      await t.enterText(field, '周六\n上午集合');
      await t.pump();
      final confirm = find.descendant(
        of: panel,
        matching: find.widgetWithText(Primary, '确定'),
      );
      await t.ensureVisible(confirm);
      await t.pumpAndSettle();
      expect(t.getRect(confirm).bottom, lessThanOrEqualTo(238));
      await t.tap(confirm);
      await t.pumpAndSettle();
      expect(await result, '周六\n上午集合');
      expect(t.takeException(), isNull);
    },
  );
}
