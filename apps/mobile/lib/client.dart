import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'local_store.dart';

typedef Data = Map<String, dynamic>;
List<Data> rows(dynamic values) => (values as List? ?? const []).cast<Data>();
Data object(dynamic value) => value as Data? ?? const {};

extension Fields on Data {
  String s(String key, [String fallback = '']) =>
      this[key]?.toString() ?? fallback;
  int n(String key) => int.tryParse(s(key)) ?? 0;
  bool yes(String key) => this[key] == true;
  List<Data> list(String key) => rows(this[key]);
  Data item(String key) => object(this[key]);
}

String requestId() => base64UrlEncode(
  List<int>.generate(18, (_) => Random.secure().nextInt(256)),
);

class ClientError implements Exception {
  final String message;
  final int code;
  const ClientError(this.message, [this.code = 0]);
  @override
  String toString() => message;
}

class Client extends ChangeNotifier {
  Client({String? endpoint, http.Client? transport})
    : base = endpoint ?? _endpoint(),
      _http = transport ?? http.Client();
  final String base;
  final http.Client _http;
  final LocalMessageStore localStore = LocalMessageStore();
  static const storage = FlutterSecureStorage();
  static String _endpoint() {
    const custom = String.fromEnvironment('YOYO_API');
    if (custom.isNotEmpty || kReleaseMode) return custom;
    return Platform.isAndroid
        ? 'http://10.0.2.2:13000/api/v1'
        : 'http://127.0.0.1:13000/api/v1';
  }

  bool loading = true, offline = false, _disposed = false;
  String? failure, _token;
  Data data = {};
  Data content = {};
  Map<int, Data> artwork = {};
  Map<int, Data> _backgrounds = {};
  Map<String, Data> _references = {};
  Map<String, List<Data>> _published = {};
  String get _contentKey => 'yoyo.content.$base';
  String get contentRevision => content.s('revision');
  List<Data> options(String kind) => _published[kind] ?? const [];

  Data option(String kind, int id) => _references['$kind/$id'] ?? const {};
  String imageId(String reference) {
    if (reference == 'face/default') {
      return options('face').firstOrNull?.s('asset') ?? '';
    }
    final mapped = _references[reference];
    if (mapped != null) return mapped.s('asset');
    return RegExp(r'^[a-f0-9-]{36}$').hasMatch(reference) ? reference : '';
  }

  String assetUrl(String asset) => '$base/content/assets/$asset';
  String background(int id, {bool wall = false}) {
    final entry = _backgrounds[id];
    if (entry != null) return entry.s(wall ? 'wallAsset' : 'bannerAsset');
    return option(
      'cover',
      id,
    ).s('asset', options('cover').firstOrNull?.s('asset') ?? '');
  }

  void installContent(Data next) {
    final lookup = <String, Data>{};
    final live = <String, List<Data>>{};
    for (final row in next.list('items')) {
      final kind = row.s('kind');
      lookup['$kind/${row.n("id")}'] = row;
      if (row.s('code').isNotEmpty) lookup[row.s('code')] = row;
      if (row.s('status') == 'published') (live[kind] ??= []).add(row);
    }
    artwork = {for (final row in next.list('art')) row.n('id'): row};
    _backgrounds = {
      for (final row in artwork.values) row.n('backgroundId'): row,
    };
    _references = lookup;
    _published = live;
    content = next;
  }

  Future<void> _restoreContent() async {
    try {
      final cached = (await SharedPreferences.getInstance()).getString(
        _contentKey,
      );
      if (cached != null && !_disposed) {
        installContent(object(jsonDecode(cached)));
      }
    } catch (_) {
      /* Missing or stale cache is refreshed below. */
    }
  }

  Future<void>? _contentFetch;
  bool _contentQueued = false;

  Future<void> refreshContent() {
    if (_disposed) return Future.value();
    final active = _contentFetch;
    if (active != null) {
      // An edit may have committed after the current request took its snapshot.
      // Coalesce bursts, but always fetch once more after the latest signal.
      _contentQueued = true;
      return active;
    }
    return _contentFetch = _pullContent();
  }

  Future<void> _pullContent() async {
    try {
      do {
        _contentQueued = false;
        try {
          final next = await call('content');
          if (_disposed) return;
          if (next.s('revision').isEmpty ||
              next.s('revision') == contentRevision) {
            continue;
          }
          installContent(next);
          emit();
          await (await SharedPreferences.getInstance()).setString(
            _contentKey,
            jsonEncode(next),
          );
        } catch (_) {
          // Keep the last usable catalog. The next sync rechecks its revision.
        }
      } while (_contentQueued && !_disposed);
    } finally {
      _contentFetch = null;
    }
  }

  Data get me => data.item('me');
  String get id => me.s('id');
  bool get signedIn => id.isNotEmpty;
  bool get sandbox => data.yes('sandbox');
  bool get pointsEnabled => data.yes('pointsEnabled') || sandbox;
  Data get config => content.item('config');
  Data get settings => me.item('settings');
  List<Data> get conversations => data.list('conversations');
  Future<List<Data>> cachedMessages(String chat) =>
      localStore.readMessages(chat);
  Future<void> cacheMessages(String chat, List<Data> messages) =>
      localStore.saveMessages(chat, messages);
  Duration _serverOffset = Duration.zero;
  DateTime get serverNow => DateTime.now().add(_serverOffset);
  List<Data> get stories {
    final now = serverNow;
    return data
        .list('stories')
        .where(
          (item) => DateTime.tryParse(item.s('expires'))?.isAfter(now) ?? false,
        )
        .toList();
  }

  List<Data> get friends => data
      .list('users')
      .where((p) => p.yes('friend') && !p.yes('blocked'))
      .toList();
  List<Data> get officialAccounts => data.list('officialAccounts');
  List<Data> get groups =>
      conversations.where((t) => t.s('kind') == 'group').toList();
  List<Data> get requests => data
      .list('requests')
      .where((r) => r.s('recipient') == id && r.s('state') == 'pending')
      .toList();
  List<Data> get groupRequests => data
      .list('groupRequests')
      .where((r) => r.yes('actionable') && r.s('state') == 'pending')
      .toList();
  int get unread => conversations
      .where((t) => !t.yes('muted') && !t.yes('hidden'))
      .fold(0, (a, b) => a + b.n('unread'));
  bool get local =>
      kDebugMode &&
      (base.startsWith('http://10.0.2.2:') ||
          base.startsWith('http://127.0.0.1:'));
  String get sessionKey =>
      'yoyo.${Uri.parse(base).host}.${Uri.parse(base).port}.session';
  String get accountKey => '$sessionKey.account';
  String get signOutKey => '$sessionKey.signedOut';
  final Map<String, String> drafts = {};
  final _events = StreamController<Data>.broadcast();
  Stream<Data> get events => _events.stream;
  Data thread(String chat) => find('conversations', chat);
  void typing(String chat) {
    if (settings['typing'] == false || _socket?.readyState != WebSocket.open) {
      return;
    }
    _socket?.add(jsonEncode({'type': 'typing', 'chat': chat}));
  }

  Future<void> saveDraft(String chat, String value) async {
    if (!signedIn) return;
    if (value.trim().isEmpty) {
      drafts.remove(chat);
    } else {
      drafts[chat] = value;
    }
    await storage.write(
      key: '$sessionKey.$id.drafts',
      value: jsonEncode(drafts),
    );
    emit();
  }

  Future<File> download(Data attachment) async {
    final key = attachment.s('id');
    final safeName = attachment
        .s('name', '文件')
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    if (!RegExp(r'^[a-f0-9-]{36}$').hasMatch(key) ||
        safeName == '.' ||
        safeName == '..' ||
        safeName.isEmpty) {
      throw const ClientError('文件不可用');
    }
    final res = await _http
        .get(Uri.parse(fileUrl(key)), headers: headers)
        .timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) throw const ClientError('文件已过期或无权下载');
    final dir = Directory(
      '${(await getTemporaryDirectory()).path}/yoyo/$id/$key',
    );
    await dir.create(recursive: true);
    return File('${dir.path}/$safeName').writeAsBytes(res.bodyBytes);
  }

  Future<Data> preference(Data patch) => run('profile', {'settings': patch});
  Future<String> dialog(String peer) async {
    final result = await run('dialogs/${Uri.encodeComponent(peer)}');
    return result.s('id');
  }

  bool can(String key) => data.item('flags').yes(key);
  Data user(String userId) => id == userId
      ? me
      : (find('users', userId).isNotEmpty
            ? find('users', userId)
            : find('officialAccounts', userId));
  bool isOfficialChat(Data t) =>
      t.s('kind') == 'direct' &&
      (t.yes('official') || user(t.s('peerId')).yes('official'));
  Data find(String key, String id) =>
      data.list(key).where((r) => r.s('id') == id).firstOrNull ?? {};
  Map<String, String> get headers => {
    if (_token != null) 'Authorization': 'Bearer $_token',
  };
  String fileUrl(String key) => '$base/media/$key';
  String officialImageUrl(String key) => '$base/official/images/$key';
  WebSocket? _socket;
  Timer? _retry, _fallback, _debounce;
  int _generation = 0, _serial = 0;
  Future<void>? _fetching;
  bool _queued = false;
  void emit() {
    if (!_disposed) notifyListeners();
  }

  Future<http.Response> _request(Uri uri, Data? body) async {
    if (body != null) {
      return _http.post(
        uri,
        headers: {...headers, 'content-type': 'application/json'},
        body: jsonEncode(body),
      );
    }
    final current = headers;
    try {
      return await _http.get(uri, headers: current);
    } on http.ClientException {
      // Idle keep-alive connections can close just before the next read.
      if (_disposed) rethrow;
      return _http.get(uri, headers: current);
    }
  }

  Future<Data> call(String path, [Data? body]) async {
    if (base.isEmpty || (kReleaseMode && !base.startsWith('https://'))) {
      throw const ClientError('请配置 HTTPS 服务地址');
    }
    final uri = Uri.parse('$base/$path');
    try {
      final response = await _request(
        uri,
        body,
      ).timeout(const Duration(seconds: 10));
      final result = object(jsonDecode(utf8.decode(response.bodyBytes)));
      if (response.statusCode >= 400) {
        throw ClientError(
          response.statusCode >= 500 && response.statusCode != 503
              ? '服务暂时不可用，请稍后重试'
              : result.s('message', '操作失败，请重试'),
          response.statusCode,
        );
      }
      return result;
    } on ClientError {
      rethrow;
    } on TimeoutException {
      throw const ClientError('请求超时，请检查网络');
    } catch (_) {
      throw const ClientError('无法连接 YOYO 服务，请稍后重试');
    }
  }

  Future<String> upload(File file, String kind) async {
    if (await file.length() > 20 * 1024 * 1024) {
      throw const ClientError('文件不能超过 20 MB');
    }
    try {
      final req = http.MultipartRequest('POST', Uri.parse('$base/media/$kind'));
      req.headers.addAll(headers);
      req.files.add(await http.MultipartFile.fromPath('file', file.path));
      final res = await http.Response.fromStream(
        await _http.send(req).timeout(const Duration(seconds: 45)),
      );
      final payload = object(jsonDecode(utf8.decode(res.bodyBytes)));
      if (res.statusCode != 201) {
        throw ClientError(payload.s('message', '上传失败'));
      }
      return payload.s('id');
    } on ClientError {
      rethrow;
    } catch (_) {
      throw const ClientError('上传失败，请检查网络');
    }
  }

  Future<void> start() async {
    failure = null;
    loading = true;
    emit();
    try {
      await _restoreContent();
      _token = await storage.read(key: sessionKey);
      final account = await storage.read(key: accountKey);
      if (account != null && account.isNotEmpty) {
        await localStore.open(account, base, storage);
        final cached = await localStore.readSnapshot();
        if (cached != null) {
          data = cached;
          emit();
        }
      }
      if (_token == null &&
          local &&
          await storage.read(key: signOutKey) == null) {
        await authenticate('sandbox', {});
      } else if (_token != null) {
        await localStore.open(id, base, storage);
        await refresh();
        if (signedIn) {
          await _loadDrafts();
          _connect();
        }
      } else {
        unawaited(refreshContent());
      }
    } catch (e) {
      failure = e.toString();
    } finally {
      loading = false;
      emit();
    }
  }

  Future<void> _loadDrafts() async {
    drafts.clear();
    try {
      final stored = await storage.read(key: '$sessionKey.$id.drafts');
      if (stored != null) {
        drafts.addAll(Map<String, String>.from(jsonDecode(stored) as Map));
      }
    } catch (_) {
      drafts.clear();
    }
  }

  Future<void> authenticate(String method, Data credentials) async {
    final res = await call('auth/$method', {
      ...credentials,
      'device': Platform.isIOS
          ? 'iPhone'
          : Platform.isAndroid
          ? 'Android'
          : Platform.operatingSystem,
    });
    if (_disposed) return;
    _disconnect();
    data = {};
    _token = res.s('token');
    await storage.write(key: sessionKey, value: _token);
    final account = res.item('user').s('id');
    if (account.isNotEmpty) {
      await storage.write(key: accountKey, value: account);
    }
    await storage.delete(key: signOutKey);
    await localStore.open(account, base, storage);
    await refresh();
    if (!signedIn) throw ClientError(failure ?? '请重新登录');
    await _loadDrafts();
    _connect();
  }

  Future<void> signOut({bool expired = false}) async {
    if (!expired && _token != null) await call('auth/logout', {});
    _disconnect();
    await localStore.close(deleteData: true, storage: storage);
    data = {};
    drafts.clear();
    _token = null;
    failure = expired ? '登录已过期，请重新登录' : null;
    offline = false;
    await storage.delete(key: sessionKey);
    await storage.delete(key: accountKey);
    await storage.write(key: signOutKey, value: 'true');
    emit();
  }

  Future<Data> run(String path, [Data body = const {}]) async {
    final generation = _generation;
    final result = await call(path, body);
    if (generation == _generation) await refresh();
    return result;
  }

  Future<void> refresh() {
    if (_token == null || _disposed) return Future.value();
    if (_fetching != null) {
      _queued = true;
      return _fetching!;
    }
    final serial = ++_serial;
    return _fetching = _pull(_generation).whenComplete(() {
      if (serial == _serial) _fetching = null;
    });
  }

  Future<void> _pull(int generation) async {
    do {
      _queued = false;
      try {
        final snapshot = await call('sync');
        if (_disposed || generation != _generation) return;
        if (snapshot.s('contentRevision') != contentRevision) {
          await (_contentFetch ?? refreshContent());
          if (_disposed || generation != _generation) return;
        }
        // Older installs may already have a valid token but no account key
        // from the local-cache migration. Resolve it from the first online
        // sync, then persist the snapshot in the account-isolated database.
        final account = snapshot.item('me').s('id');
        if (account.isNotEmpty && !localStore.isOpen) {
          await storage.write(key: accountKey, value: account);
          await localStore.open(account, base, storage);
        }
        data = snapshot;
        unawaited(localStore.saveSnapshot(snapshot));
        unawaited(localStore.saveConversations(data.list('conversations')));
        final serverTime = DateTime.tryParse(snapshot.s('serverTime'));
        if (serverTime != null) {
          _serverOffset = serverTime.difference(DateTime.now());
        }
        offline = false;
        failure = null;
      } on ClientError catch (e) {
        if (generation != _generation) return;
        if (e.code == 401) {
          await signOut(expired: true);
          return;
        }
        failure = e.message;
        offline = true;
      }
      emit();
    } while (_queued && generation == _generation);
  }

  void _disconnect() {
    ++_generation;
    ++_serial;
    _fetching = null;
    _queued = false;
    _retry?.cancel();
    _fallback?.cancel();
    _fallback = null;
    _debounce?.cancel();
    _debounce = null;
    unawaited(_socket?.close());
    _socket = null;
  }

  void _connect() async {
    final generation = _generation;
    if (_disposed || _token == null) return;
    _fallback ??= Timer.periodic(const Duration(seconds: 18), (_) => refresh());
    void lost() {
      if (_disposed || generation != _generation) return;
      _socket = null;
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 4), _connect);
    }

    try {
      final socket = await WebSocket.connect(
        '${base.replaceFirst('http', 'ws')}/events',
        headers: headers,
      ).timeout(const Duration(seconds: 6));
      if (_disposed || generation != _generation) {
        await socket.close();
        return;
      }
      _socket = socket;
      socket.pingInterval = const Duration(seconds: 15);
      socket.listen(
        (raw) {
          if (generation != _generation || _disposed) return;
          if (raw is String) {
            try {
              final event = object(jsonDecode(raw));
              _events.add(event);
              if (['typing', 'connected'].contains(event.s('type'))) {
                return;
              }
              if (event.s('type') == 'content') {
                // Redraw immediately, even when account sync is busy. Other
                // content edits (e.g. official accounts) also need normal sync.
                unawaited(refreshContent());
                if (event.s('id') == 'decorations') return;
              }
            } catch (_) {
              return;
            }
          }
          _debounce ??= Timer(const Duration(milliseconds: 100), () {
            _debounce = null;
            refresh();
          });
        },
        onError: (_) => lost(),
        onDone: lost,
        cancelOnError: true,
      );
      unawaited(refresh());
    } catch (_) {
      lost();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _disconnect();
    _events.close();
    _http.close();
    super.dispose();
  }
}
