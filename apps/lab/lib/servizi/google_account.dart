import 'dart:convert';

import 'package:aehtra_core/aehtra_core.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Client ID web del progetto Firebase "AFFINITY" (affinity-b564f), dedicato
/// all'app Surrexi Lab: serve a "serverClientId" perché Google rilasci un
/// id-token verificabile dal nostro server (vedi /api/aehtra/account-google),
/// indipendentemente dal sistema di account del gioco.
const _kGoogleWebClientId =
    '35793393749-gqsv32q9mogrqhm95k3dq4bevmd6tei2.apps.googleusercontent.com';

/// Client ID iOS (lo stesso dentro CLIENT_ID in GoogleService-Info.plist).
/// Va passato esplicitamente qui: senza, su alcune versioni del plugin
/// google_sign_in la SDK nativa di Google non trova nessuna configurazione
/// attiva e l'app si chiude di colpo (crash nativo "No active configuration.
/// Make sure GIDClientID is set in Info.plist."), invece di restituire un
/// errore gestibile da Dart. Passandolo qui non serve affidarsi al
/// riconoscimento automatico di GoogleService-Info.plist.
const _kGoogleIosClientId =
    '35793393749-3e0tmmq2n3691sat0humlcq9pvpcm6ua.apps.googleusercontent.com';

/// "Accedi con Google", per ora solo su iOS (vedi nota sulla firma instabile
/// delle build Android in CI, che rende il SHA-1 di Google non affidabile).
/// Alla prima volta crea un account leggero lato server col nome preso dal
/// profilo Google; le volte dopo lo ritrova dallo stesso account Google.
Future<EsitoAccount> accediConGoogle(Server server) async {
  try {
    final google = GoogleSignIn(
      scopes: const ['email'],
      clientId: _kGoogleIosClientId,
      serverClientId: _kGoogleWebClientId,
    );
    final account = await google.signIn();
    if (account == null) {
      // L'utente ha annullato la scelta dell'account: non è un errore da mostrare.
      return const EsitoAccount(ok: false, errore: null);
    }
    final auth = await account.authentication;
    final idToken = auth.idToken;
    if (idToken == null) {
      return const EsitoAccount(ok: false, errore: 'Google non ha restituito un token valido.');
    }
    final r = await server.post('/api/aehtra/account-google', {'idToken': idToken});
    Map<String, dynamic> j;
    try {
      j = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      return EsitoAccount(ok: false, errore: 'Il server risponde con errore ${r.statusCode}.');
    }
    if (r.statusCode == 200 && j['ok'] == true) {
      return EsitoAccount(
        ok: true,
        nome: j['nome'] as String?,
        chiaveAdmin: j['chiaveAdmin'] as String?,
        sessione: j['sessione'] as String?,
      );
    }
    return EsitoAccount(ok: false, errore: (j['errore'] as String?) ?? 'Errore ${r.statusCode}.');
  } catch (_) {
    return const EsitoAccount(ok: false, errore: 'Accesso con Google non riuscito.');
  }
}
