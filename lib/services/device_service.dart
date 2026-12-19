import 'dart:io';
import 'package:flutter/services.dart';

/// Relógio/bateria e música ambiente de menu (som gerado pelo
/// próprio app, sem música de jogo nem de marca nenhuma).
class DeviceService {
  static const _channel = MethodChannel('openretroplay/native');

  /// Nível de bateria 0..100 e se está carregando; null se não der.
  static Future<(int, bool)?> battery() async {
    if (!Platform.isAndroid) return null;
    try {
      final m = await _channel.invokeMapMethod<String, dynamic>('battery');
      final level = (m?['level'] as num?)?.toInt();
      if (level == null || level < 0) return null;
      return (level.clamp(0, 100), m?['charging'] == true);
    } catch (_) {
      return null;
    }
  }

  /// Tem internet? (resolução de nome, sem baixar nada)
  static Future<bool> isOnline() async {
    try {
      final r = await InternetAddress.lookup('one.one.one.one')
          .timeout(const Duration(seconds: 4));
      return r.isNotEmpty && r.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Espaço livre no armazenamento (bytes), null se não der.
  static Future<int?> freeSpace() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<int>('freeSpace');
    } catch (_) {
      return null;
    }
  }

  static Future<void> startAmbient() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('startAmbient');
    } catch (_) {}
  }

  /// Som curto de navegação/toque gerado pelo próprio app.
  /// Não usa o som de clique do sistema: no Android ele depende
  /// da configuração "sons de toque" do aparelho e costuma ficar
  /// mudo. Aqui o tom sai pelo mesmo canal de mídia do som
  /// ambiente, que já funciona.
  static Future<void> playTone({bool confirm = false}) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('playTone', {'confirm': confirm});
    } catch (_) {}
  }

  /// Há controle (gamepad/joystick) conectado? null = não deu pra saber.
  static Future<bool?> hasGamepad() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<bool>('hasGamepad');
    } catch (_) {
      return null;
    }
  }

  /// Trava de tela: mantém a tela acesa (modo console).
  static Future<void> setKeepScreenOn(bool on) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('setKeepScreenOn', {'enabled': on});
    } catch (_) {}
  }

  static Future<void> stopAmbient() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('stopAmbient');
    } catch (_) {}
  }
}
