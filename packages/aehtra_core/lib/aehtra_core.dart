/// Il cervello di Aehtra, separato dalle schermate.
///
/// Le app (Lab oggi, Gioco domani) parlano solo con [Aehtra]: lei decide se
/// rispondere dalla memoria, con la propria rete o chiedendo al Maestro.
library aehtra_core;

export 'src/aehtra.dart';
export 'src/archivio.dart';
export 'src/contenuti.dart';
export 'src/memoria.dart';
export 'src/nlm.dart';
export 'src/server.dart';
