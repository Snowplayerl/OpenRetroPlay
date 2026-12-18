import 'package:flutter/material.dart';
import '../data/systems.dart';
import '../services/retroarch_service.dart';

/// Nome amigável de cada núcleo, como aparece no RetroArch.
const coreDisplayNames = <String, String>{
  'fceumm': 'Nintendo - NES / Famicom (FCEUmm)',
  'snes9x': 'Nintendo - SNES / SFC (Snes9x - Current)',
  'gambatte': 'Nintendo - Game Boy / Color (Gambatte)',
  'mgba': 'Nintendo - Game Boy Advance (mGBA)',
  'melonds': 'Nintendo - DS (melonDS)',
  'mupen64plus_next': 'Nintendo - Nintendo 64 (Mupen64Plus-Next)',
  'genesis_plus_gx': 'Sega - MS/GG/MD/CD (Genesis Plus GX)',
  'pcsx_rearmed': 'Sony - PlayStation (PCSX ReARMed)',
  'ppsspp': 'Sony - PlayStation Portable (PPSSPP)',
  'fbneo': 'Arcade (FinalBurn Neo)',
  'picodrive': 'Sega - 32X (PicoDrive)',
  'mednafen_saturn': 'Sega - Saturn (Beetle Saturn)',
  'flycast': 'Sega - Dreamcast (Flycast)',
  'mednafen_pce_fast': 'NEC - PC Engine / TurboGrafx-16 (Beetle PCE Fast)',
  'stella': 'Atari - 2600 (Stella)',
  'prosystem': 'Atari - 7800 (ProSystem)',
  'mednafen_lynx': 'Atari - Lynx (Beetle Lynx)',
  'mednafen_wswan': 'Bandai - WonderSwan/Color (Beetle WonderSwan)',
  'mednafen_ngp': 'SNK - Neo Geo Pocket / Color (Beetle NeoPop)',
  'mednafen_vb': 'Nintendo - Virtual Boy (Beetle VB)',
  'gearcoleco': 'Coleco - ColecoVision (GearColeco)',
  'vecx': 'GCE - Vectrex (vecx)',
};

/// Guia simples: qual núcleo baixar para cada console e como.
/// O OpenRetroPlay não instala núcleos (a pasta do RetroArch é
/// privada no Android); quem baixa é a pessoa, dentro do RetroArch.
class CoresPage extends StatelessWidget {
  /// RetroArch instalado? (null = ainda verificando)
  final bool? retroarchInstalled;

  /// Ação do botão de instalar (quando falta o RetroArch).
  final VoidCallback? onInstall;

  const CoresPage({super.key, this.retroarchInstalled, this.onInstall});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Guia de núcleos')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'O OpenRetroPlay abre os jogos no RetroArch, e cada console '
            'precisa de um núcleo (o "motor" daquele console) baixado '
            'dentro do RetroArch. É grátis e leva um minuto:',
            style: TextStyle(fontSize: 15, height: 1.4),
          ),
          const SizedBox(height: 12),
          const _Step(1, 'Abra o RetroArch (botão abaixo).'),
          const _Step(2, 'Na tela inicial dele, toque em "Online Updater" (Atualizador online).'),
          const _Step(3, 'Toque em "Core Downloader" (Baixar núcleos).'),
          const _Step(4, 'Baixe os núcleos dos consoles que você vai jogar, da lista abaixo.'),
          const _Step(5, 'Volte aqui e toque no jogo. Pronto!'),
          const SizedBox(height: 16),
          if (retroarchInstalled == false) ...[
            const Text(
              'O RetroArch ainda não está instalado neste aparelho.',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: onInstall,
              icon: const Icon(Icons.download),
              label: const Text('Instalar o RetroArch'),
            ),
          ] else
            FilledButton.icon(
              onPressed: () async {
                final err = await RetroArchService.open();
                if (err != null && context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(err)));
                }
              },
              icon: const Icon(Icons.open_in_new),
              label: const Text('Abrir o RetroArch'),
            ),
          const SizedBox(height: 24),
          const Text('Núcleo de cada console',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final s in systems)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: Color(s.color),
                child: Text(
                  s.name.substring(0, 1),
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w800),
                ),
              ),
              title: Text(s.name),
              subtitle: Text(coreDisplayNames[s.core] ?? s.core),
            ),
          const SizedBox(height: 12),
          const Text(
            'Se um jogo não abrir, quase sempre é o núcleo daquele '
            'console que falta baixar no RetroArch.',
            style: TextStyle(color: Colors.white70, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final int n;
  final String text;
  const _Step(this.n, this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: const Color(0xFF35E0C2),
            child: Text('$n',
                style: const TextStyle(
                    color: Colors.black, fontWeight: FontWeight.w800, fontSize: 13)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 15, height: 1.35))),
        ]),
      );
}
