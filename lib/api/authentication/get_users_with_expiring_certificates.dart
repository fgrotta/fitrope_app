import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fitrope_app/types/fitrope_user.dart';
import 'package:fitrope_app/api/authentication/get_users.dart';
import 'package:fitrope_app/utils/async_read_cache.dart';
import 'package:fitrope_app/utils/refresh_manager.dart';
import 'package:fitrope_app/utils/certificate_alerts.dart';

Expando<AsyncReadCache<List<FitropeUser>>> _caches = Expando();

/// Derived in memory from getUsers, sharing its pending Firestore read.
Future<List<FitropeUser>> getUsersWithExpiringCertificates({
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
      return usersNeedingCertificateAttention(users,
          now: (clock ?? DateTime.now)());
    });
  } catch (e) {
    debugPrint('Errore nel caricamento utenti con certificati in scadenza: $e');
    return [];
  }
}

void invalidateUsersWithExpiringCertificatesCache({bool notify = true}) {
  _caches = Expando();
  if (notify) RefreshManager().notifyRefresh();
}
