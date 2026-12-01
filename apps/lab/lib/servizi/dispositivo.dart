import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';

/// Descrizione precisa del telefono, mandata al server quando si apre il
/// pannello admin: così in «Ultimi accessi al pannello» si vede quale
/// dispositivo è entrato (es. «iPhone 14 Pro Max · iOS 26.1») invece di
/// «Dispositivo sconosciuto» (1/12/2026).
class Dispositivo {
  static String? _cache;

  static const _iphone = {
    'iPhone14,2': 'iPhone 13 Pro', 'iPhone14,3': 'iPhone 13 Pro Max', 'iPhone14,4': 'iPhone 13 mini',
    'iPhone14,5': 'iPhone 13', 'iPhone14,6': 'iPhone SE (3ª gen.)', 'iPhone14,7': 'iPhone 14',
    'iPhone14,8': 'iPhone 14 Plus', 'iPhone15,2': 'iPhone 14 Pro', 'iPhone15,3': 'iPhone 14 Pro Max',
    'iPhone15,4': 'iPhone 15', 'iPhone15,5': 'iPhone 15 Plus', 'iPhone16,1': 'iPhone 15 Pro',
    'iPhone16,2': 'iPhone 15 Pro Max', 'iPhone17,1': 'iPhone 16 Pro', 'iPhone17,2': 'iPhone 16 Pro Max',
    'iPhone17,3': 'iPhone 16', 'iPhone17,4': 'iPhone 16 Plus', 'iPhone17,5': 'iPhone 16e',
  };

  /// Valore per l'intestazione HTTP (codificato: le intestazioni accettano solo ASCII).
  static Future<String> intestazione() async => Uri.encodeComponent(await descrizione());

  static Future<String> descrizione() async {
    if (_cache != null) return _cache!;
    String d;
    try {
      final info = DeviceInfoPlugin();
      if (Platform.isIOS) {
        final i = await info.iosInfo;
        final codice = i.utsname.machine;
        final nome = _iphone[codice] ?? (i.isPhysicalDevice ? codice : 'Simulatore');
        d = '$nome · ${i.systemName} ${i.systemVersion}';
      } else if (Platform.isAndroid) {
        final a = await info.androidInfo;
        final marca = a.manufacturer.isEmpty ? '' : '${a.manufacturer[0].toUpperCase()}${a.manufacturer.substring(1)} ';
        d = '$marca${a.model} · Android ${a.version.release}';
      } else {
        d = '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
      }
    } catch (_) {
      d = Platform.operatingSystem;
    }
    _cache = d.trim().length > 120 ? d.trim().substring(0, 120) : d.trim();
    return _cache!;
  }
}
