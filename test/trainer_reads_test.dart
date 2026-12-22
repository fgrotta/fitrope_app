import 'package:fitrope_app/api/authentication/get_users.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/counting_store.dart';

void main() {
  late CountingStore db;
  setUp(() async {
    db = CountingStore();
    for (final id in ['legacy', 'inactive', 'user', 'admin']) {
      await db.collection('users').doc(id).set({
        'uid': 'stale',
        'name': id,
        'role': switch (id) {
          'user' => 'User',
          'admin' => 'Admin',
          _ => 'Trainer'
        },
        if (id == 'inactive') 'isActive': false,
      });
    }
  });
  test('trainer-only lookup fetches only trainer documents, including legacy',
      () async {
    final results = await Future.wait(
        [getTrainers(firestore: db), getTrainers(firestore: db)]);
    expect(results.first.single.uid, 'legacy');
    expect(results.last, same(results.first));
    expect(db.documents, 2);
    expect(db.reads, ['users.role']);
    invalidateUsersCache();
    await getTrainers(firestore: db);
    expect(db.documents, 4);
  });
  test('full read is shared in either order and after completion', () async {
    for (final first in [true, false]) {
      invalidateUsersCache();
      db.reads.clear();
      await Future.wait([
        if (first) getTrainers(firestore: db),
        getUsers(firestore: db),
        if (!first) getTrainers(firestore: db)
      ]);
      expect((await getTrainers(firestore: db)).single.uid, 'legacy');
      expect(db.reads, ['users']);
    }
  });
  test('trainer-only lookup cannot populate the full list', () async {
    await getTrainers(firestore: db);
    expect(await getUsers(firestore: db), hasLength(4));
    expect(db.reads, ['users.role', 'users']);
  });
}
