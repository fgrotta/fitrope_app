import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fitrope_app/types/fitrope_user.dart';
import 'package:fitrope_app/api/authentication/get_users.dart';
import 'package:fitrope_app/utils/async_read_cache.dart';
import 'package:fitrope_app/utils/refresh_manager.dart';
import 'package:fitrope_app/utils/subscription_expiry.dart';

Expando<AsyncReadCache<List<FitropeUser>>> _caches = Expando();

/// Derived in memory from getUsers, sharing its pending Firestore read.
Future<List<FitropeUser>> getUsersWithExpiringSubscriptions({
  FirebaseFirestore? firestore,
  DateTime Function()? clock,
}) async {
  try {
    final db = firestore ?? FirebaseFirestore.instance;
    final cache = _caches[db] ??= AsyncReadCache(
      const Duration(minutes: 5),
      clock: clock,
    );
    return await cache.read(() async {
      final users = await getUsers(firestore: db, clock: clock);
      return users
          .where((u) => hasSubscriptionExpiringInNext30Days(u,
              now: (clock ?? DateTime.now)()))
          .toList();
    });
  } catch (e) {
    debugPrint('Errore nel caricamento utenti con abbonamenti in scadenza: $e');
    return [];
  }
}

void invalidateUsersWithExpiringSubscriptionsCache({bool notify = true}) {
  _caches = Expando();
  if (notify) RefreshManager().notifyRefresh();
}

Future<int> getCountUsersWithExpiringSubscriptions({
  FirebaseFirestore? firestore,
  DateTime Function()? clock,
}) async =>
    (await getUsersWithExpiringSubscriptions(
      firestore: firestore,
      clock: clock,
    ))
        .length;
