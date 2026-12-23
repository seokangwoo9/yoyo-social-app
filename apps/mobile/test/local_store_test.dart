import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yoyo_mobile/local_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('local store isolates chats and preserves pending messages', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = LocalMessageStore();
    await store.open(
      'account-a',
      'http://127.0.0.1:13000/api/v1',
      const FlutterSecureStorage(),
    );
    await store.saveMessages('chat-a', [
      {'id': 'm1', 'seq': 1, 'body': 'hello'},
    ]);
    await store.saveMessages('chat-b', [
      {'id': 'm2', 'seq': 1, 'body': 'other'},
    ]);
    await store.savePending('chat-a', {
      'id': 'local-1',
      'clientId': 'local-1',
      'body': 'offline',
      'localFile': File('/tmp/voice-note.m4a'),
      'local': true,
    });

    expect((await store.readMessages('chat-a')).map((m) => m['body']), [
      'hello',
    ]);
    expect((await store.readMessages('chat-b')).map((m) => m['body']), [
      'other',
    ]);
    expect((await store.readPending('chat-a')).single['body'], 'offline');
    expect(
      (await store.readPending('chat-a')).single['localFile'],
      isA<File>(),
    );
    await store.removePending('local-1');
    expect(await store.readPending('chat-a'), isEmpty);
    await store.close();
  });

  test('snapshot and conversation cache round-trip', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = LocalMessageStore();
    await store.open(
      'account-b',
      'http://127.0.0.1:13000/api/v1',
      const FlutterSecureStorage(),
    );
    await store.saveSnapshot({
      'me': {'id': 'account-b'},
      'conversations': [],
    });
    await store.saveConversations([
      {'id': 'chat-b', 'title': '测试'},
    ]);
    final snapshot = await store.readSnapshot();
    expect((snapshot!['me'] as Map)['id'], 'account-b');
    expect((await store.readConversations()).single['title'], '测试');
    await store.close(deleteData: true, storage: const FlutterSecureStorage());
  });

  test(
    'archive exports messages and imports them into another account store',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final source = LocalMessageStore();
      await source.open(
        'account-source',
        'http://127.0.0.1:13000/api/v1',
        const FlutterSecureStorage(),
      );
      await source.saveConversations([
        {'id': 'chat-source', 'title': 'Archive'},
      ]);
      await source.saveMessages('chat-source', [
        {'id': 'm1', 'seq': 1, 'createdAt': DateTime.now().toIso8601String()},
      ]);
      final archive = await source.exportArchive();
      expect(archive['format'], 'yoyo-local-archive-v1');
      final target = LocalMessageStore();
      await target.open(
        'account-target',
        'http://127.0.0.1:13000/api/v1',
        const FlutterSecureStorage(),
      );
      await target.importArchive(archive);
      expect((await target.readMessages('chat-source')).single['id'], 'm1');
      await source.close();
      await target.close(
        deleteData: true,
        storage: const FlutterSecureStorage(),
      );
    },
  );
}
