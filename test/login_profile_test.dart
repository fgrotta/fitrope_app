import 'package:fitrope_app/authentication/login.dart';
import 'package:fitrope_app/types/fitrope_user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  int grants = 0, reloads = 0, preloads = 0;
  setUp(() {
    grants = reloads = preloads = 0;
  });
  Future<FitropeUser> login(Map<String, dynamic> fields, {bool fail = false}) {
    final initial = {
      'uid': 'u',
      'name': 'Initial',
      'email': 'u@example.org',
      ...fields
    };
    return prepareLoginProfile('u', initial, grant: () async {
      grants++;
      if (fail) throw StateError('offline');
    }, reload: (uid) async {
      expect(uid, 'u');
      reloads++;
      return {...initial, 'name': 'Refreshed'};
    }, preload: () async {
      preloads++;
      return [];
    });
  }

  for (final pending in [null, false, true]) {
    test('only retry a pending signup ($pending)', () async {
      final profile =
          await login({if (pending != null) 'signupTrialRequested': pending});
      expect([grants, reloads], pending == true ? [1, 1] : [0, 0]);
      expect(profile.name, pending == true ? 'Refreshed' : 'Initial');
    });
  }
  test('failure keeps initial profile', () async {
    expect((await login({'signupTrialRequested': true}, fail: true)).name,
        'Initial');
    expect([grants, reloads], [1, 0]);
  });
  test('inactive account never triggers trial or preload', () async {
    expect(
        (await login({'signupTrialRequested': true, 'isActive': false}))
            .isActive,
        isFalse);
    expect([grants, reloads, preloads], [0, 0, 0]);
  });
  for (final role in ['User', 'Trainer', 'Admin']) {
    test('full preload for Admin only ($role)', () async {
      await login({'role': role});
      expect(preloads, role == 'Admin' ? 1 : 0);
    });
  }
}
