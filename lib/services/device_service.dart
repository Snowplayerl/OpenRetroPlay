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

  static Future<void> startAmbient() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('startAmbient');
    } catch (_) {}
  }

  static Future<void> stopAmbient() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('stopAmbient');
    } catch (_) {}
  }
}
