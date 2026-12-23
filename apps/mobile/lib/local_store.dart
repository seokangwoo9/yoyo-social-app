import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart';

typedef LocalData = Map<String, dynamic>;

/// Local-first cache. Message payloads are encrypted before they enter SQLite.
/// A full SQLCipher migration can replace this adapter without changing callers.
class LocalMessageStore {
  Database? _db;
  SecretKey? _key;
  String? _accountId;
  String? _namespace;
  String? _keyName;
  String? _dbPath;
  final Map<String, List<LocalData>> _memoryMessages = {};
  final Map<String, LocalData> _memoryChats = {};
  final Map<String, LocalData> _memoryOutbox = {};
  LocalData? _memorySnapshot;
  bool get isOpen => _namespace != null;
  bool get usesDisk => _db != null;

  static final _cipher = AesGcm.with256bits();

  dynamic _jsonSafe(dynamic value) {
    if (value is File) return value.path;
    if (value is DateTime) return value.toIso8601String();
    if (value is Map) {
      return {
        for (final entry in value.entries)
          entry.key.toString(): _jsonSafe(entry.value),
      };
    }
    if (value is Iterable) return value.map(_jsonSafe).toList();
    if (value == null || value is String || value is num || value is bool) {
      return value;
    }
    return value.toString();
  }

  LocalData _persistable(LocalData data) {
    final safe = Map<String, dynamic>.from(_jsonSafe(data) as Map);
    final file = data['localFile'];
    if (file is File || file is String) {
      safe.remove('localFile');
      if (file.toString().isNotEmpty) safe['localPath'] = file.toString();
    }
    return safe;
  }

  Future<void> open(
    String accountId,
    String endpoint,
    FlutterSecureStorage storage,
  ) async {
    if (accountId.isEmpty) return;
    await close();
    _accountId = accountId;
    final safe = base64Url
        .encode(utf8.encode('$endpoint|$accountId'))
        .replaceAll('=', '');
    _namespace = safe;
    final keyName = 'yoyo.local-db.$safe.key';
    _keyName = keyName;
    var encoded = await storage.read(key: keyName);
    if (encoded == null || encoded.isEmpty) {
      final random = List<int>.generate(
        32,
        (_) => Random.secure().nextInt(256),
      );
      encoded = base64UrlEncode(random);
      await storage.write(key: keyName, value: encoded);
    }
    _key = SecretKey(base64Url.decode(encoded));

    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
      final root = await getDatabasesPath();
      _dbPath = '$root/yoyo_$safe.db';
      _db = await openDatabase(
        _dbPath!,
        onCreate: (db, _) async {
          await db.execute('''
            create table messages(
              chat text not null,
              server_id text not null,
              seq integer not null default 0,
              created_at integer not null default 0,
              official integer not null default 0,
              payload text not null,
              primary key(chat, server_id)
            )''');
          await db.execute(
            'create unique index messages_chat_seq on messages(chat, seq) where seq > 0',
          );
          await db.execute('''
            create table conversations(
              chat text primary key,
              payload text not null
            )''');
          await db.execute('''
            create table outbox(
              client_id text primary key,
              chat text not null,
              payload text not null,
              created_at integer not null
            )''');
          await db.execute('''
            create table metadata(
              key text primary key,
              payload text not null
            )''');
        },
        onUpgrade: (db, oldVersion, _) async {
          if (oldVersion < 2) {
            await db.execute(
              'alter table messages add column created_at integer not null default 0',
            );
          }
          if (oldVersion < 3) {
            await db.execute(
              'alter table messages add column official integer not null default 0',
            );
          }
        },
        version: 3,
      );
    }
  }

  Future<String> _seal(LocalData data, String aad) async {
    final key = _key;
    final safe = _persistable(data);
    if (key == null) return jsonEncode(safe);
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(safe)),
      secretKey: key,
      aad: utf8.encode(aad),
    );
    return base64UrlEncode([...box.nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  Future<LocalData> _open(String value, String aad) async {
    final key = _key;
    if (key == null) return jsonDecode(value) as LocalData;
    final bytes = base64Url.decode(value);
    final nonce = bytes.sublist(0, 12);
    final mac = Mac(bytes.sublist(bytes.length - 16));
    final cipherText = bytes.sublist(12, bytes.length - 16);
    final plain = await _cipher.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: mac),
      secretKey: key,
      aad: utf8.encode(aad),
    );
    return jsonDecode(utf8.decode(plain)) as LocalData;
  }

  Future<void> saveConversations(List<LocalData> chats) async {
    if (!isOpen) return;
    if (_db == null) {
      for (final chat in chats) {
        final id = chat['id']?.toString() ?? '';
        if (id.isNotEmpty) _memoryChats[id] = Map<String, dynamic>.from(chat);
      }
      return;
    }
    final batch = _db!.batch();
    for (final chat in chats) {
      final id = chat['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      batch.insert('conversations', {
        'chat': id,
        'payload': await _seal(chat, 'conversation:$id'),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<void> saveSnapshot(LocalData snapshot) async {
    if (!isOpen) return;
    if (_db == null) {
      _memorySnapshot = Map<String, dynamic>.from(snapshot);
      return;
    }
    await _db!.insert('metadata', {
      'key': 'sync',
      'payload': await _seal(snapshot, 'metadata:sync'),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<LocalData?> readSnapshot() async {
    if (!isOpen) return null;
    if (_db == null) {
      return _memorySnapshot == null
          ? null
          : Map<String, dynamic>.from(_memorySnapshot!);
    }
    final rows = await _db!.query(
      'metadata',
      where: 'key = ?',
      whereArgs: ['sync'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _open(rows.first['payload']! as String, 'metadata:sync');
  }

  Future<List<LocalData>> readConversations() async {
    if (!isOpen) return [];
    if (_db == null) return _memoryChats.values.toList();
    final rows = await _db!.query('conversations');
    return [
      for (final row in rows)
        await _open(row['payload']! as String, 'conversation:${row['chat']}'),
    ];
  }

  Future<void> saveMessages(String chat, List<LocalData> messages) async {
    if (!isOpen || chat.isEmpty || messages.isEmpty) return;
    if (_db == null) {
      final current = _memoryMessages[chat] ?? <LocalData>[];
      for (final message in messages) {
        final id = message['id']?.toString() ?? message['clientId']?.toString();
        if (id == null || id.isEmpty) continue;
        current.removeWhere((v) => v['id']?.toString() == id);
        current.add(_persistable(message));
      }
      current.sort(
        (a, b) => (a['seq'] as int? ?? 0).compareTo(b['seq'] as int? ?? 0),
      );
      _memoryMessages[chat] = _recentMessages(current);
      return;
    }
    final batch = _db!.batch();
    for (final message in messages) {
      final id = message['id']?.toString() ?? message['clientId']?.toString();
      if (id == null || id.isEmpty) continue;
      batch.insert('messages', {
        'chat': chat,
        'server_id': id,
        'seq': int.tryParse(message['seq']?.toString() ?? '') ?? 0,
        'created_at': _createdAt(message),
        'official': _isOfficial(message) ? 1 : 0,
        'payload': await _seal(message, 'message:$chat:$id'),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
    await _db!.delete(
      'messages',
      where: 'seq > 0 and official = 0 and created_at > 0 and created_at < ?',
      whereArgs: [_cutoffMillis],
    );
  }

  int get _cutoffMillis =>
      DateTime.now().subtract(const Duration(days: 90)).millisecondsSinceEpoch;

  int _createdAt(LocalData message) {
    final value = message['createdAt'];
    if (value is DateTime) return value.millisecondsSinceEpoch;
    return DateTime.tryParse(value?.toString() ?? '')?.millisecondsSinceEpoch ??
        0;
  }

  bool _isOfficial(LocalData message) {
    final extra = message['extra'];
    return extra is Map && extra['official'] == true;
  }

  List<LocalData> _recentMessages(List<LocalData> messages) {
    final cutoff = _cutoffMillis;
    return messages.where((message) {
      if ((message['seq'] as int? ?? 0) <= 0) return true;
      if (_isOfficial(message)) return true;
      final created = _createdAt(message);
      return created == 0 || created >= cutoff;
    }).toList();
  }

  Future<List<LocalData>> readMessages(String chat) async {
    if (!isOpen || chat.isEmpty) return [];
    if (_db == null) return List<LocalData>.from(_memoryMessages[chat] ?? []);
    final rows = await _db!.query(
      'messages',
      where: 'chat = ?',
      whereArgs: [chat],
      orderBy: 'seq ASC',
    );
    return [
      for (final row in rows)
        await _open(
          row['payload']! as String,
          'message:$chat:${row['server_id']}',
        ),
    ];
  }

  Future<void> clearMessages(String chat) async {
    _memoryMessages.remove(chat);
    if (_db != null) {
      await _db!.delete('messages', where: 'chat = ?', whereArgs: [chat]);
    }
  }

  Future<void> savePending(String chat, LocalData message) async {
    if (!isOpen) return;
    final clientId =
        message['clientId']?.toString() ?? message['id']?.toString();
    if (clientId == null || clientId.isEmpty) return;
    if (_db == null) {
      _memoryOutbox[clientId] = {..._persistable(message), 'chat': chat};
      return;
    }
    await _db!.insert('outbox', {
      'client_id': clientId,
      'chat': chat,
      'payload': await _seal(message, 'outbox:$clientId'),
      'created_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<LocalData>> readPending(String chat) async {
    if (!isOpen) return [];
    if (_db == null) {
      return _memoryOutbox.values
          .where((v) => v['chat'] == chat)
          .map(
            (v) => _restorePending(
              Map<String, dynamic>.from(v)..remove('chat'),
              chat,
            ),
          )
          .toList();
    }
    final rows = await _db!.query(
      'outbox',
      where: 'chat = ?',
      whereArgs: [chat],
      orderBy: 'created_at ASC',
    );
    return [
      for (final row in rows)
        _restorePending(
          await _open(row['payload']! as String, 'outbox:${row['client_id']}'),
          row['chat'] as String,
        ),
    ];
  }

  LocalData _restorePending(LocalData payload, String chat) {
    final path = payload['localPath']?.toString() ?? '';
    return {
      ...payload,
      if (path.isNotEmpty) 'localFile': File(path),
      'chat': chat,
    };
  }

  Future<void> removePending(String clientId) async {
    _memoryOutbox.remove(clientId);
    if (_db != null) {
      await _db!.delete(
        'outbox',
        where: 'client_id = ?',
        whereArgs: [clientId],
      );
      await _db!.delete(
        'messages',
        where: 'server_id = ?',
        whereArgs: [clientId],
      );
    }
    for (final list in _memoryMessages.values) {
      list.removeWhere((v) => v['id']?.toString() == clientId);
    }
  }

  /// Creates a portable, decrypted archive for the account owner. The caller
  /// should share the resulting file through the platform share sheet and
  /// delete its temporary copy after the sheet closes.
  Future<LocalData> exportArchive() async {
    if (!isOpen) throw StateError('Local message store is not open');
    final chats = await readConversations();
    final chatIds = <String>{
      ...chats.map((chat) => chat['id']?.toString() ?? ''),
    }..remove('');
    if (_db == null) {
      chatIds.addAll(_memoryMessages.keys);
    } else {
      final rows = await _db!.rawQuery('select distinct chat from messages');
      chatIds.addAll(rows.map((row) => row['chat']?.toString() ?? ''));
    }
    final messages = <String, List<LocalData>>{};
    for (final chat in chatIds) {
      messages[chat] = await readMessages(chat);
    }
    final pending = <LocalData>[];
    if (_db == null) {
      for (final chat in _memoryOutbox.values) {
        pending.add(_persistable(chat));
      }
    } else {
      final rows = await _db!.query('outbox', orderBy: 'created_at ASC');
      for (final row in rows) {
        pending.add(
          _persistable({
            ...await _open(
              row['payload']! as String,
              'outbox:${row['client_id']}',
            ),
            'chat': row['chat'],
          }),
        );
      }
    }
    return {
      'format': 'yoyo-local-archive-v1',
      'account': _accountId ?? '',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'snapshot': _persistable((await readSnapshot()) ?? const {}),
      'conversations': chats.map(_persistable).toList(),
      'messages': {
        for (final entry in messages.entries)
          entry.key: entry.value.map(_persistable).toList(),
      },
      'pending': pending,
    };
  }

  Future<void> importArchive(LocalData archive) async {
    if (!isOpen || archive['format'] != 'yoyo-local-archive-v1') {
      throw const FormatException('Invalid YOYO local archive');
    }
    final snapshot = archive['snapshot'];
    if (snapshot is Map) {
      await saveSnapshot(Map<String, dynamic>.from(snapshot));
    }
    final conversations = archive['conversations'];
    if (conversations is List) {
      await saveConversations(
        conversations.whereType<Map>().map(Map<String, dynamic>.from).toList(),
      );
    }
    final messages = archive['messages'];
    if (messages is Map) {
      for (final entry in messages.entries) {
        final chat = entry.key.toString();
        final rows = entry.value;
        if (rows is List) {
          await saveMessages(
            chat,
            rows.whereType<Map>().map(Map<String, dynamic>.from).toList(),
          );
        }
      }
    }
    final pending = archive['pending'];
    if (pending is List) {
      for (final item in pending.whereType<Map>()) {
        final message = Map<String, dynamic>.from(item);
        final chat = message.remove('chat')?.toString() ?? '';
        if (chat.isNotEmpty) await savePending(chat, message);
      }
    }
  }

  Future<void> close({
    bool deleteData = false,
    FlutterSecureStorage? storage,
  }) async {
    await _db?.close();
    if (deleteData) {
      if (_dbPath != null) await deleteDatabase(_dbPath!);
      if (storage != null && _keyName != null) {
        await storage.delete(key: _keyName!);
      }
    }
    _db = null;
    _key = null;
    _accountId = null;
    _namespace = null;
    _keyName = null;
    _dbPath = null;
    _memoryMessages.clear();
    _memoryChats.clear();
    _memoryOutbox.clear();
    _memorySnapshot = null;
  }
}
