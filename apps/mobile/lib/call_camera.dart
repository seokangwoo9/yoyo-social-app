import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:permission_handler/permission_handler.dart';

import 'client.dart';

/// Owns the preview until LiveKit can publish the same camera track.
class CallCamera extends ChangeNotifier {
  CallCamera({
    required bool video,
    this.capture = lk.LocalVideoTrack.createCameraTrack,
    this.authorize = _authorize,
  }) : _enabled = video;

  final Future<lk.LocalVideoTrack> Function(lk.CameraCaptureOptions) capture;
  final Future<bool> Function() authorize;
  static Future<bool> _authorize() async =>
      !Platform.isAndroid || await Permission.camera.request().isGranted;

  bool _enabled;
  bool _closed = false;
  bool _front = true;
  bool _switching = false;
  lk.LocalVideoTrack? _track;
  lk.LocalParticipant? _publisher;
  String? _publication;
  Future<void>? _opening;

  lk.LocalVideoTrack? get preview =>
      _track?.isDisposed == false ? _track : null;
  bool get enabled => _enabled;
  bool get opening => _enabled && preview == null;
  bool get canFlip => preview != null && !_switching;

  Future<void> start() {
    if (_closed || !_enabled || preview != null) return Future.value();
    return _opening ??= _open().whenComplete(() => _opening = null);
  }

  Future<void> _open() async {
    try {
      if (!await authorize()) {
        throw const ClientError('请在系统设置中允许使用相机');
      }
      if (_closed || !_enabled) return;
      final track = await capture(
        lk.CameraCaptureOptions(
          cameraPosition: _front
              ? lk.CameraPosition.front
              : lk.CameraPosition.back,
        ),
      );
      if (_closed || !_enabled) {
        await track.dispose();
        return;
      }
      _track = track;
      notifyListeners();
    } catch (e) {
      if (_closed || !_enabled) return;
      _enabled = false;
      notifyListeners();
      if (e is ClientError) rethrow;
      throw const ClientError('相机未开启，请检查权限或相机占用情况');
    }
  }

  Future<void> publish(lk.LocalParticipant participant) async {
    final track = preview;
    if (_closed || track == null || _publisher == participant) return;
    _publisher = participant;
    try {
      final publication = await participant.publishVideoTrack(track);
      if (_closed || track != _track) {
        if (!participant.isDisposed) {
          await participant.removePublishedTrack(publication.sid);
        }
        return;
      }
      _publication = publication.sid;
    } catch (_) {
      if (_closed || track != _track) return;
      _publisher = null;
      throw const ClientError('视频发送失败，点击重试');
    }
  }

  Future<void> toggle() async {
    if (_closed || _switching) return;
    _enabled = !_enabled;
    if (_enabled) {
      notifyListeners();
      await start();
    } else {
      await _release();
    }
  }

  Future<void> flip() async {
    final track = preview;
    if (_closed || track == null || _switching) return;
    _switching = true;
    try {
      await track.setCameraPosition(
        _front ? lk.CameraPosition.back : lk.CameraPosition.front,
      );
      if (track == _track) _front = !_front;
    } finally {
      _switching = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> _release() async {
    final track = _track;
    final participant = _publisher;
    final sid = _publication;
    _track = null;
    _publisher = null;
    _publication = null;
    if (!_closed) notifyListeners();
    if (track == null) return;
    try {
      if (sid != null && participant != null && !participant.isDisposed) {
        await participant.removePublishedTrack(sid);
      }
    } finally {
      // A failed or unfinished publish leaves no publication to clean up.
      if (!track.isDisposed) await track.dispose();
    }
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(_release());
    super.dispose();
  }
}
