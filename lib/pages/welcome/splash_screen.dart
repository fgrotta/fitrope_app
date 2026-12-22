import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fitrope_app/layout/breakpoints.dart';
import 'package:fitrope_app/router.dart';
import 'package:firebase_auth/firebase_auth.dart';
// Stesso chunk deferred dell'area protetta usato dal router: pre-caricarlo qui
// (durante lo splash) evita il loader alla navigazione post-login. L'import è
// usato solo per `loadLibrary()` (nessun simbolo referenziato) → l'analyzer lo
// vede come "unused", ma è intenzionale.
// ignore: unused_import
import 'package:fitrope_app/pages/protected/protected.dart'
    deferred as protected;

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.sessionVerified});

  final Future<bool?> Function()? sessionVerified;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    // Avvia il download del chunk dell'area protetta in parallelo allo splash
    // (fire-and-forget): se l'utente è loggato, alla navigazione sarà già pronto.
    unawaited(protected.loadLibrary());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _navigateToNextScreen();
    });
  }

  Future<void> _navigateToNextScreen() async {
    final session = widget.sessionVerified?.call() ??
        FirebaseAuth.instance
            .authStateChanges()
            .first
            .then((user) => user?.emailVerified);
    final (verified, _) = await (
      session.catchError((Object error) {
        debugPrint('Errore durante il ripristino della sessione: $error');
        return false;
      }),
      Future<void>.delayed(const Duration(milliseconds: 500)),
    ).wait;
    if (!mounted) return;
    Navigator.pushReplacementNamed(
      context,
      verified == true ? PROTECTED_ROUTE : WELCOME_ROUTE,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Padding(
        padding: EdgeInsets.symmetric(
          horizontal:
              isDesktop(context) ? MediaQuery.of(context).size.width * 0.25 : 0,
        ),
        child: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image(
                image: AssetImage('assets/new_logo.png'),
                width: 200,
                height: 200,
              ),
              SizedBox(height: 30),
              CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
