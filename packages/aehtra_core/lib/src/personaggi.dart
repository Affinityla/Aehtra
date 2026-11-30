/// Un personaggio che Aehtra, da regista invisibile, può far parlare quando
/// serve (vedi claude/aehtra-regista-personaggi.md): lei resta sempre lei,
/// loro sono voci diverse che usa per i commenti di gioco.
class Personaggio {
  final String id;
  final String nome;
  final String tono;
  const Personaggio({required this.id, required this.nome, required this.tono});
}

/// I personaggi che Aehtra conosce oggi. NYX ed ECHO non hanno ancora un
/// tono definito: nasceranno sotto di lei più avanti.
const personaggi = <Personaggio>[
  Personaggio(id: 'nova', nome: 'NOVA', tono: 'calda e incoraggiante, come un\'amica che fa il tifo'),
  Personaggio(id: 'atlas', nome: 'ATLAS', tono: 'analitica e precisa, ragiona a voce alta su numeri e logica'),
  Personaggio(id: 'loki', nome: 'LOKI', tono: 'ironica e pungente, le piace stuzzicare ma non è mai cattiva'),
];

/// Cerca un personaggio per id (es. "nova"); null se non esiste.
Personaggio? personaggioPerId(String id) {
  for (final p in personaggi) {
    if (p.id == id) return p;
  }
  return null;
}
