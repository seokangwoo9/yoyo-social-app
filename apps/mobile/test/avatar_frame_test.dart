import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yoyo_mobile/ui.dart';

class _PendingCatalog extends Client {
  final pending = <Completer<Data>>[];
  final followUp = Completer<void>();

  @override
  Future<Data> call(String path, [Data? body]) {
    expect(path, 'content');
    final request = Completer<Data>();
    pending.add(request);
    if (pending.length == 2) followUp.complete();
    return request.future;
  }
}

void main() {
  test(
    'edits during a refresh fetch the final revision and cache it',
    () async {
      SharedPreferences.setMockInitialValues({});
      final api = _PendingCatalog();
      addTearDown(api.dispose);
      final seen = <String>[];
      api.addListener(() => seen.add(api.contentRevision));
      final running = api.refreshContent();
      final second = api.refreshContent();
      final third = api.refreshContent();
      expect(api.pending, hasLength(1));
      api.pending.first.complete({'revision': '54'});
      await api.followUp.future.timeout(const Duration(seconds: 3));
      expect(api.pending, hasLength(2));
      api.pending.last.complete({'revision': '56'});
      await Future.wait([running, second, third]);
      expect(seen, ['54', '56']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('yoyo.content.${api.base}'), '{"revision":"56"}');
      final retry = api.refreshContent();
      api.pending.last.completeError(const ClientError('offline'));
      await retry;
      expect(api.contentRevision, '56');
      expect(seen, ['54', '56']);
    },
  );

  test(
    'frame metadata keeps a fixed avatar and supports frame calibration',
    () {
      final metadata = AvatarFrameMetadata.fromStyle({
        'frame': {
          'frameId': 'aurora-01',
          'backgroundAsset': '11111111-1111-1111-1111-111111111111',
          'foregroundAsset': '22222222-2222-2222-2222-222222222222',
          'canvasWidth': 512,
          'canvasHeight': 512,
          'renderVersion': 2,
          'frameScale': 1.18,
          'frameOffsetX': -12,
          'frameOffsetY': 18,
          'avatarShape': 'circle',
          'animationType': 'animated',
        },
      });

      expect(metadata.frameId, 'aurora-01');
      expect(metadata.hasLayers, isTrue);
      expect(metadata.canvasWidth, 512);
      expect(metadata.renderVersion, 2);
      expect(metadata.frameScale, 1.18);
      expect(metadata.frameOffsetY, 18);
      expect(AvatarFrameMetadata.canonicalAvatarSize, 320);
      expect(metadata.animationType, 'animated');
    },
  );

  testWidgets('single-image frame uses the fixed avatar geometry', (
    tester,
  ) async {
    final metadata = AvatarFrameMetadata.fromStyle({
      'frame': {'frameScale': 1.35, 'frameOffsetX': 24, 'frameOffsetY': -16},
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AvatarFrameWidget(
            avatar: const ColoredBox(color: Colors.blue),
            metadata: metadata,
            frameAsset: 'frame.png',
            size: 120,
          ),
        ),
      ),
    );

    expect(metadata.hasLayers, isFalse);
    expect(metadata.frameScale, 1.35);
    expect(find.byKey(const ValueKey('avatar-frame-fg-')), findsOneWidget);
    expect(find.byKey(const ValueKey('avatar-frame-bg-')), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('avatar-frame-avatar-'))).width,
      closeTo(120, .001),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('avatar-frame-fg-'))).width,
      closeTo(192, .001),
    );
  });

  testWidgets('layered frame renders background, avatar and foreground', (
    tester,
  ) async {
    const metadata = AvatarFrameMetadata(
      frameId: 'test-frame',
      backgroundAsset: '11111111-1111-1111-1111-111111111111',
      foregroundAsset: '22222222-2222-2222-2222-222222222222',
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AvatarFrameWidget(
            avatar: ColoredBox(color: Colors.blue),
            metadata: metadata,
            size: 120,
          ),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('avatar-frame-bg-test-frame')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('avatar-frame-fg-test-frame')),
      findsOneWidget,
    );
  });
}
