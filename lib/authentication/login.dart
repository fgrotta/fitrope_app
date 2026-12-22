// ignore_for_file: avoid_print
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:fitrope_app/api/get_user_data.dart';
import 'package:fitrope_app/api/authentication/get_users.dart';
import 'package:fitrope_app/state/actions.dart';
import 'package:fitrope_app/state/simulation_session.dart';
import 'package:fitrope_app/state/store.dart';
import 'package:fitrope_app/types/fitrope_user.dart';
import 'package:fitrope_app/services/onesignal_service.dart';
import 'package:fitrope_app/services/notification_service.dart';
import 'package:fitrope_app/api/subscriptions/signup_trial.dart';

class SignInResponse {
  final FitropeUser? user;
  final String error;
  final bool emailNotVerified;

  SignInResponse({
    this.user,
    required this.error,
    this.emailNotVerified = false,
  });
}

Future<SignInResponse> signInWithEmailPassword(
    String email, String password) async {
  // PRIMA di StartLoadingAction, o il Loader resterebbe acceso per sempre.
  SimulationSession.assertNotSimulating('signInWithEmailPassword');
  store.dispatch(StartLoadingAction());
  try {
    UserCredential userCredential =
        await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email,
      password: password,
    );

    User? user = userCredential.user;

    if (user != null) {
      if (!user.emailVerified) {
        store.dispatch(FinishLoadingAction());
        print('Email non verificata.');
        return SignInResponse(
            error:
                "Email non verificata. Controlla la tua casella di posta per il link di verifica.",
            emailNotVerified: true);
      }

      print("User signed in: ${user.email}");

      String uid = user.uid;
      Map<String, dynamic>? userData = await getUserData(uid);

      store.dispatch(FinishLoadingAction());

      if (userData != null) {
        final fitropeUser = await prepareLoginProfile(uid, userData);
        // Controlla se l'utente è attivo
        if (!fitropeUser.isActive) {
          // Disconnetti l'utente da Firebase Auth
          await FirebaseAuth.instance.signOut();
          return SignInResponse(
              error:
                  "Il tuo account è stato disattivato. Contatta l'amministratore per maggiori informazioni.");
        }

        print(
            '🔔 [Login] Registrazione utente su OneSignal — uid: ${fitropeUser.uid}, email: ${fitropeUser.email}');
        // Client SDK (per push future): identifica l'utente se abbiamo un permesso push
        OneSignalService.login(fitropeUser.uid);
        if (fitropeUser.email.isNotEmpty) {
          OneSignalService.addEmail(fitropeUser.email);
        }
        unawaited(OneSignalService.syncPushPreference(
            fitropeUser.pushNotificationsEnabled));
        // Server-side: garantisce che l'utente esista su OneSignal con la sua email,
        // indipendentemente dal permesso push del browser. Fire-and-forget.
        if (fitropeUser.email.isNotEmpty) {
          unawaited(ensureOneSignalUser(fitropeUser.uid, fitropeUser.email));
        }

        return SignInResponse(user: fitropeUser, error: "");
      }

      return SignInResponse(error: "Email o password sbagliati");
    }
  } on FirebaseAuthException catch (e) {
    if (e.code == 'user-not-found') {
      print('No user found for that email.');
    } else if (e.code == 'wrong-password') {
      print('Wrong password provided.');
    } else {
      print(e.message);
    }
  } catch (e) {
    print(e);
  }

  store.dispatch(FinishLoadingAction());
  return SignInResponse(error: "Email o password sbagliati");
}

Future<FitropeUser> prepareLoginProfile(
  String uid,
  Map<String, dynamic> userData, {
  Future<void> Function() grant = grantSignupTrial,
  Future<Map<String, dynamic>?> Function(String) reload = getUserData,
  Future<List<FitropeUser>> Function() preload = getUsers,
}) async {
  SimulationSession.assertNotSimulating('prepareLoginProfile');
  var fitropeUser = FitropeUser.fromJson(userData);
  if (!fitropeUser.isActive) return fitropeUser;
  // Il marker è scritto alla registrazione. Solo una prova ancora
  // pendente richiede la callable e il profilo aggiornato.
  if (userData['signupTrialRequested'] == true) {
    try {
      await grant();
      final refreshed = await reload(uid);
      if (refreshed != null) fitropeUser = FitropeUser.fromJson(refreshed);
    } catch (error) {
      print('Retry prova signup fallito: $error');
    }
  }

  if (fitropeUser.role == 'Admin') {
    unawaited(preload().catchError((error) {
      print('Background cache population failed: $error');
      return <FitropeUser>[];
    }));
  }
  return fitropeUser;
}
