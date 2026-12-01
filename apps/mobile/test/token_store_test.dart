import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/discovery.dart';
import 'package:salon_mobile/connection/token_store.dart';

import 'fakes.dart';

const _withId = DaemonEndpoint(
  name: 'Living room',
  host: '192.168.1.42',
  port: 8000,
  id: 'abc',
);

void main() {
  late SecureTokenStore store;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    store = SecureTokenStore();
  });

  test('keeps the token by id and the last daemon with its address', () async {
    await store.write(_withId, 'secret');

    expect(await store.read(_withId), 'secret');
    final last = await store.last();
    expect(
      (last?.id, last?.name, last?.host, last?.port),
      ('abc', 'Living room', '192.168.1.42', 8000),
    );
  });

  test('a daemon without an id is keyed by host and port', () async {
    await store.write(salon, 'secret');
    expect(await store.read(salon), 'secret');
    expect((await store.last())?.id, isNull);
  });

  test('a token stored by address is found once the id is known', () async {
    const sameWithId = DaemonEndpoint(
      name: 'Living room',
      host: '192.168.1.10',
      port: 8000,
      id: 'abc',
    );
    await store.write(salon, 'secret');
    expect(await store.read(sameWithId), 'secret');
  });

  test('deleting the last daemon forgets it, another one does not', () async {
    await store.write(salon, 'one');
    await store.write(_withId, 'two');

    await store.delete(salon);
    expect(await store.read(salon), isNull);
    expect((await store.last())?.id, 'abc');

    await store.delete(_withId);
    expect(await store.read(_withId), isNull);
    expect(await store.last(), isNull);
  });
}
