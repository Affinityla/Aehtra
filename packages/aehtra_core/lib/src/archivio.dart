/// Dove Surrexi salva i suoi dati (chiave → valore).
///
/// Il cervello non sa se sotto c'è il telefono, un file o un test:
/// l'app gli passa l'archivio giusto.
abstract class Archivio {
  String? leggi(String chiave);
  int? leggiInt(String chiave);
  Future<void> scrivi(String chiave, String valore);
  Future<void> scriviInt(String chiave, int valore);
}

/// Archivio in memoria, per i test e per le prove.
class ArchivioInMemoria implements Archivio {
  final _dati = <String, Object>{};

  @override
  String? leggi(String chiave) => _dati[chiave] as String?;

  @override
  int? leggiInt(String chiave) => _dati[chiave] as int?;

  @override
  Future<void> scrivi(String chiave, String valore) async => _dati[chiave] = valore;

  @override
  Future<void> scriviInt(String chiave, int valore) async => _dati[chiave] = valore;
}
