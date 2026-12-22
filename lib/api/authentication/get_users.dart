import "package:flutter/foundation.dart";
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fitrope_app/types/fitrope_user.dart';

import 'package:fitrope_app/utils/async_read_cache.dart';

// Separate instances also isolate emulator/test Firestore sources.
Expando<AsyncReadCache<List<FitropeUser>>> _usersCaches = Expando();
Expando<AsyncReadCache<List<FitropeUser>>> _trainerCaches = Expando();

Future<FitropeUser?> getUser(String uid, {FirebaseFirestore? firestore}) async {
  final db = firestore ?? FirebaseFirestore.instance;
  final usersCollection = db.collection('users');
  final snapshot = await usersCollection.doc(uid).get();
  final data = snapshot.data();
  if (data == null) {
    return null;
  }
  // 'uid' dall'id del documento: non tutti i documenti users lo hanno salvato
  // come campo (es. creati server-side).
  return FitropeUser.fromJson({...data, 'uid': snapshot.id});
}

Future<List<FitropeUser>> getUsers({
  FirebaseFirestore? firestore,
  DateTime Function()? clock,
}) async {
  final db = firestore ?? FirebaseFirestore.instance;
  final cache = _usersCaches[db] ??= AsyncReadCache(
    const Duration(minutes: 5),
    clock: clock,
  );
  return cache.read(() => _readUsers(db.collection('users')));
}

Future<List<FitropeUser>> _readUsers(Query<Map<String, dynamic>> query) async {
  final snapshot = await query.get();
  // Deserializzazione tramite FitropeUser.fromJson: una mappatura manuale qui
  // si dimenticherebbe (come e successo con activeSubscriptions/waitlistCourses/
  // preferenze notifiche) i campi aggiunti al modello. 'uid' e messo DOPO lo
  // spread per far vincere doc.id su un eventuale uid stantio nel documento.
  final usersList = snapshot.docs
      .map((doc) {
        try {
          return FitropeUser.fromJson({...doc.data(), 'uid': doc.id});
        } catch (e) {
          // getUsers carica TUTTI gli utenti: un documento malformato non deve
          // far fallire l'intera lista admin, si salta solo quello.
          debugPrint('Utente ${doc.id} non deserializzabile, saltato: $e');
          return null;
        }
      })
      .whereType<FitropeUser>()
      .toList();

  return usersList;
}

void invalidateUsersCache() {
  // Old requests can finish for their callers, but their cache is detached.
  _usersCaches = Expando();
  _trainerCaches = Expando();
}

Future<List<FitropeUser>> getTrainers({
  FirebaseFirestore? firestore,
  DateTime Function()? clock,
}) async {
  final db = firestore ?? FirebaseFirestore.instance;
  final cache = _trainerCaches[db] ??= AsyncReadCache(
    const Duration(minutes: 5),
    clock: clock,
  );
  return cache.read(() async {
    // La Home Admin chiede anche la lista completa nello stesso turno,
    // a volte subito dopo i trainer. Lasciamo partire quella lettura.
    await Future<void>.value();
    final users = await (_usersCaches[db]?.available ??
        _readUsers(db.collection('users').where('role', isEqualTo: 'Trainer')));
    // I profili legacy senza isActive sono attivi per default.
    return users
        .where((user) => user.role == 'Trainer' && user.isActive)
        .toList();
  });
}
