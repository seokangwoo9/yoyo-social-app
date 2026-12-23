import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:yoyo_mobile/call_camera.dart';
import 'package:yoyo_mobile/client.dart';

class _Track extends Fake implements lk.LocalVideoTrack {
  int releases = 0;

  @override
  bool get isDisposed => releases > 0;

  @override
  Future<bool> dispose() async => ++releases == 1;
}

class _Publication extends Fake
    implements lk.LocalTrackPublication<lk.LocalVideoTrack> {
  @override
  String get sid => 'front';
}

class _Participant extends Fake implements lk.LocalParticipant {
  final sent = <lk.LocalVideoTrack>[];
  final removed = <String>[];
  Completer<void>? pending;
  bool fail = false;

  @override
  bool get isDisposed => false;

  @override
  Future<lk.LocalTrackPublication<lk.LocalVideoTrack>> publishVideoTrack(
    lk.LocalVideoTrack track, {
    lk.VideoPublishOptions? publishOptions,
  }) async {
    sent.add(track);
    if (fail) throw StateError('network unavailable');
    if (pending != null) await pending!.future;
    return _Publication();
  }

  @override
  Future<void> removePublishedTrack(
    String trackSid, {
    bool notify = true,
  }) async {
    removed.add(trackSid);
  }
}

void main() {
  test(
    'video starts one front preview and publishes the same track exactly once',
    () async {
      final tracks = <_Track>[];
      final camera = CallCamera(
        video: true,
        authorize: () async => true,
        capture: (options) async {
          expect(options.cameraPosition, lk.CameraPosition.front);
          final track = _Track();
          tracks.add(track);
          return track;
        },
      );
      addTearDown(camera.dispose);
      expect(camera.opening, isTrue);
      await Future.wait([camera.start(), camera.start()]);
      expect(camera.opening, isFalse);
      expect(camera.preview, same(tracks.single));
      final participant = _Participant();
      await Future.wait([
        camera.publish(participant),
        camera.publish(participant),
      ]);
      expect(participant.sent, [tracks.single]);
      await camera.toggle();
      expect(camera.enabled, isFalse);
      expect(camera.preview, isNull);
      expect(participant.removed, ['front']);
      expect(tracks.single.releases, 1);
      await camera.start();
      await camera.publish(participant);
      expect(tracks.length, 1);
      expect(participant.sent.length, 1);
      await camera.toggle();
      await camera.publish(participant);
      expect(tracks.length, 2);
      expect(participant.sent.last, same(tracks.last));
    },
  );

  test('audio skips camera permission, capture and publication', () async {
    final camera = CallCamera(
      video: false,
      authorize: () async => fail('camera permission'),
      capture: (_) async => fail('camera capture'),
    );
    addTearDown(camera.dispose);
    final participant = _Participant();
    await camera.start();
    await camera.publish(participant);
    expect(camera.enabled, isFalse);
    expect(participant.sent, isEmpty);
  });

  test(
    'refusing camera access keeps video off until an explicit retry',
    () async {
      var grants = 0;
      final track = _Track();
      final camera = CallCamera(
        video: true,
        authorize: () async => ++grants > 1,
        capture: (_) async => track,
      );
      addTearDown(camera.dispose);
      await expectLater(camera.start(), throwsA(isA<ClientError>()));
      expect(camera.enabled, isFalse);
      await camera.start();
      expect(grants, 1);
      expect(camera.preview, isNull);
      await camera.toggle();
      expect(camera.preview, same(track));
    },
  );

  test(
    'hanging up during the permission request never opens the camera',
    () async {
      final gate = Completer<bool>();
      final camera = CallCamera(
        video: true,
        authorize: () => gate.future,
        capture: (_) async => fail('late camera start'),
      );
      final opened = camera.start();
      camera.dispose();
      gate.complete(true);
      await opened;
      expect(camera.preview, isNull);
    },
  );

  for (final hangUp in [true, false]) {
    test('late camera first frame is discarded when hangUp=$hangUp', () async {
      final started = Completer<void>(), capture = Completer<_Track>();
      final camera = CallCamera(
        video: true,
        authorize: () async => true,
        capture: (_) {
          started.complete();
          return capture.future;
        },
      );
      final opening = camera.start();
      await started.future;
      if (hangUp) {
        camera.dispose();
      } else {
        await camera.toggle();
        addTearDown(camera.dispose);
      }
      final track = _Track();
      capture.complete(track);
      await opening;
      expect(track.releases, 1);
      expect(camera.preview, isNull);
      final p = _Participant();
      await camera.publish(p);
      expect(p.sent, isEmpty);
    });
  }

  test(
    'manual off before connection survives the connection completing',
    () async {
      final track = _Track();
      final camera = CallCamera(
        video: true,
        authorize: () async => true,
        capture: (_) async => track,
      );
      addTearDown(camera.dispose);
      await camera.start();
      await camera.toggle();
      final participant = _Participant();
      await camera.publish(participant);
      expect(track.releases, 1);
      expect(participant.sent, isEmpty);
    },
  );

  test('failed publish retries without taking the camera twice', () async {
    final track = _Track(), p = _Participant()..fail = true;
    final camera = CallCamera(
      video: true,
      authorize: () async => true,
      capture: (_) async => track,
    );
    await camera.start();
    await expectLater(camera.publish(p), throwsA(isA<ClientError>()));
    expect(camera.preview, same(track));
    p.fail = false;
    await camera.publish(p);
    expect(p.sent, [track, track]);
    camera.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(p.removed, ['front']);
    expect(track.releases, 1);
  });

  test(
    'hanging up while publishing stops capture and removes any late publication',
    () async {
      final track = _Track(), p = _Participant()..pending = Completer<void>();
      final camera = CallCamera(
        video: true,
        authorize: () async => true,
        capture: (_) async => track,
      );
      await camera.start();
      final publishing = camera.publish(p);
      camera.dispose();
      expect(track.releases, 1);
      p.pending!.complete();
      await publishing;
      expect(p.removed, ['front']);
      expect(track.releases, 1);
    },
  );
}
