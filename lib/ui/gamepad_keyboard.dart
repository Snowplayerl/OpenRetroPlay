import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/app_settings.dart';

/// Teclado na tela navegável por controle (setas + A), para buscar
/// jogos sem teclado físico — pensado para TV Box/controle.
/// Retorna o texto digitado, ou null se cancelar (B).
Future<String?> showGamepadKeyboard(BuildContext context, String initial) {
  return showDialog<String>(
    context: context,
    builder: (_) => _GamepadKeyboard(initial: initial),
  );
}

class _GamepadKeyboard extends StatefulWidget {
  final String initial;
  const _GamepadKeyboard({required this.initial});
  @override
  State<_GamepadKeyboard> createState() => _GamepadKeyboardState();
}

class _GamepadKeyboardState extends State<_GamepadKeyboard> {
  late String _text = widget.initial;

  static const _rows = [
    '1234567890',
    'QWERTYUIOP',
    'ASDFGHJKL',
    'ZXCVBNM',
  ];

  void _press(String key) {
    appSettings.click();
    setState(() {
      if (key == '⌫') {
        if (_text.isNotEmpty) _text = _text.substring(0, _text.length - 1);
      } else if (key == 'ESPAÇO') {
        _text += ' ';
      } else if (key == 'LIMPAR') {
        _text = '';
      } else {
        _text += key.toLowerCase();
      }
    });
  }

  Widget _key(String label, {double width = 52}) => Padding(
        padding: const EdgeInsets.all(3),
        child: SizedBox(
          width: width,
          height: 52,
          child: OutlinedButton(
            onPressed: () => _press(label),
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              side: const BorderSide(color: Colors.white24),
            ),
            child: Text(label, style: const TextStyle(fontSize: 16)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent &&
            (e.logicalKey == LogicalKeyboardKey.gameButtonB ||
                e.logicalKey == LogicalKeyboardKey.escape)) {
          Navigator.pop(context);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AlertDialog(
        title: const Text('Buscar jogos'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white24),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(_text.isEmpty ? 'Digite com o controle…' : _text,
                  style: TextStyle(
                      fontSize: 18,
                      color: _text.isEmpty ? Colors.white38 : null)),
            ),
            const SizedBox(height: 12),
            for (final row in _rows)
              Wrap(
                alignment: WrapAlignment.center,
                children: [for (final ch in row.split('')) _key(ch)],
              ),
            Wrap(alignment: WrapAlignment.center, children: [
              _key('ESPAÇO', width: 160),
              _key('⌫', width: 80),
              _key('LIMPAR', width: 110),
            ]),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar (B)'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _text.trim()),
            child: const Text('Buscar'),
          ),
        ],
      ),
    );
  }
}
