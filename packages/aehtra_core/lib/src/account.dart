import 'dart:convert';
import 'server.dart';

/// Esito di una registrazione o di un accesso (vedi [registratiOAccedi]).
class EsitoAccount {
  final bool ok;
  final String? nome;
  final String? errore;
  /// Presente solo per chi accede con l'account Google di Andrei (vedi
  /// accediConGoogle nell'app Lab): sblocca il pannello admin.
  final String? chiaveAdmin;
  /// La sessione che fa da "lasciapassare" per far accendere il pod da una
  /// chat (vedi Modello.sessione): da salvare con Modello.impostaSessione.
  final String? sessione;
  const EsitoAccount({required this.ok, this.nome, this.errore, this.chiaveAdmin, this.sessione});
}

/// Registra un nome nuovo, o verifica la password di uno già registrato.
///
/// Facoltativo: chi non chiama mai questa funzione resta semplicemente
/// anonimo per Aehtra (vedi [Modello.chiedi]). Non è un vero sistema di
/// permessi, solo un modo perché Aehtra impari un nome senza che un altro
/// telefono possa rubarlo scrivendo lo stesso nome.
Future<EsitoAccount> registratiOAccedi(
  Server server, {
  required String azione,
  required String nome,
  required String password,
}) async {
  try {
    final r = await server.post('/api/aehtra/account', {'azione': azione, 'nome': nome, 'password': password});
    Map<String, dynamic> j;
    try {
      j = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      return EsitoAccount(ok: false, errore: 'Il server risponde con errore ${r.statusCode}.');
    }
    if (r.statusCode == 200 && j['ok'] == true) {
      return EsitoAccount(ok: true, nome: j['nome'] as String?, sessione: j['sessione'] as String?);
    }
    return EsitoAccount(ok: false, errore: (j['errore'] as String?) ?? 'Errore ${r.statusCode}.');
  } catch (_) {
    return const EsitoAccount(ok: false, errore: 'Connessione non riuscita.');
  }
}
