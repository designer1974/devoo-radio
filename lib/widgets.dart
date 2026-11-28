import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;

import 'ads.dart';
import 'models.dart';
import 'player.dart';
import 'recording.dart';
import 'schedule.dart';
import 'striped.dart';
import 'store.dart';
import 'i18n.dart';
import 'paywall.dart';
import 'pro.dart';
import 'update.dart';

/// Navigazione condivisa: scheda attiva e stazione da mostrare sulla mappa.
final tabIndex = ValueNotifier<int>(0);
final mapFocus = ValueNotifier<Station?>(null);

void showOnMap(BuildContext context, Station s) {
  if (!s.hasGeo) return;
  Navigator.of(context).popUntil((r) => r.isFirst);
  tabIndex.value = 0;
  mapFocus.value = null;
  mapFocus.value = s;
}

const accent = Color(0xFF3BE37F);

class StationLogo extends StatelessWidget {
  const StationLogo(this.station, {super.key, this.size = 46});
  final Station station;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: size,
      height: size,
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Text(station.flag, style: TextStyle(fontSize: size * 0.45)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.22),
      child: !station.hasLogo
          ? fallback
          : Image.network(
              station.favicon,
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * 3).round(),
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => fallback,
              loadingBuilder: (_, child, p) => p == null ? child : fallback,
            ),
    );
  }
}

/// Barre animate "in onda".
class LiveBars extends StatefulWidget {
  const LiveBars({super.key, this.color = accent});
  final Color color;
  @override
  State<LiveBars> createState() => _LiveBarsState();
}

class _LiveBarsState extends State<LiveBars> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = _c.value;
        double h(double phase) => 6 + 12 * (0.5 + 0.5 * (1 - ((t + phase) % 1 * 2 - 1).abs()));
        return SizedBox(
          width: 20,
          height: 20,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final ph in [0.0, 0.35, 0.7])
                Container(width: 4, height: h(ph), color: widget.color),
            ],
          ),
        );
      },
    );
  }
}

class StationTile extends StatelessWidget {
  const StationTile(this.station, {super.key, this.showPlace = true});
  final Station station;
  final bool showPlace;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([RadioPlayer.i, Library.i, RecController.i]),
      builder: (context, _) {
        final p = RadioPlayer.i;
        final active = p.isCurrent(station);
        final fav = Library.i.isFavorite(station);
        final sub = [
          if (showPlace) '${station.flag} ${station.place}',
          if (station.quality.isNotEmpty) station.quality,
          if (!showPlace && station.tagList.isNotEmpty) station.tagList.join(', '),
        ].join(' · ');
        return ListTile(
          leading: StationLogo(station),
          title: Text(station.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: active ? accent : null)),
          subtitle: RecController.i.isRecording(station)
              ? Text(
                  RecController.i.anySaving
                      ? 'Salvataggio…'
                      : '● REC ${fmtDur(RecController.i.elapsed)} · ${fmtSize(RecController.i.recBytes)}',
                  maxLines: 1,
                  style: const TextStyle(color: recRed, fontWeight: FontWeight.w700))
              : (RecController.i.isPending(station)
                  ? const Text('Avvio registrazione…', style: TextStyle(color: recRed))
                  : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (active && p.isBuffering)
                const SizedBox(
                    width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              else if (active && p.isPlaying)
                const LiveBars(),
              _TileRec(station),
              IconButton(
                tooltip: fav ? 'Togli dai preferiti' : 'Aggiungi ai preferiti',
                icon: Icon(fav ? Icons.favorite : Icons.favorite_border,
                    color: fav ? Colors.pinkAccent : null),
                onPressed: () => Library.i.toggleFavorite(station),
              ),
              SizedBox(
                width: 28,
                child: PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  tooltip: 'Altro',
                  onSelected: (v) {
                    if (v == 'sched') openScheduleEditor(context, station: station);
                    if (v == 'map') showOnMap(context, station);
                  },
                  itemBuilder: (_) => [
                    if (recAllowed)
                      const PopupMenuItem(
                          value: 'sched',
                          child: ListTile(
                              leading: Icon(Icons.alarm_add, color: recRed),
                              title: Text('Programma registrazione'))),
                    if (station.hasGeo)
                      const PopupMenuItem(
                          value: 'map',
                          child: ListTile(leading: Icon(Icons.public), title: Text('Mostra sulla mappa'))),
                  ],
                ),
              ),
            ],
          ),
          onTap: () => active && p.isPlaying ? openPlayer(context) : p.play(station),
          onLongPress: recAllowed ? () => openScheduleEditor(context, station: station) : null,
        );
      },
    );
  }
}

/// Elenco di stazioni in un foglio che sale dal basso.
Future<void> showStationsSheet(BuildContext context,
    {required String title,
    required String subtitle,
    required List<Station> stations,
    void Function(BuildContext)? action,
    String actionLabel = ''}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: stations.length > 4 ? 0.55 : 0.4,
      minChildSize: 0.25,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          ListTile(
            title: Text(title,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            subtitle: Text(subtitle),
          ),
          if (action != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.flag),
                  label: Text(actionLabel),
                  onPressed: () => action(context),
                ),
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              controller: scroll,
              itemCount: stations.length,
              itemBuilder: (_, i) => StationTile(stations[i], showPlace: false),
            ),
          ),
        ],
      ),
    ),
  );
}

void openPlayer(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const PlayerSheet(),
  );
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([RadioPlayer.i, RecController.i]),
      builder: (context, _) {
        final p = RadioPlayer.i;
        final s = p.current;
        if (s == null) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        return Material(
          color: scheme.surfaceContainerHigh,
          child: InkWell(
            onTap: () => openPlayer(context),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(
                children: [
                  StationLogo(s, size: 42),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${s.flag}  ${s.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (RecController.i.isRecording(s))
                          Text(
                            RecController.i.anySaving
                                ? 'Salvataggio…'
                                : '● REC ${fmtDur(RecController.i.elapsed)} · ${fmtSize(RecController.i.recBytes)}',
                            maxLines: 1,
                            style: const TextStyle(color: recRed, fontWeight: FontWeight.w700, fontSize: 13),
                          )
                        else
                        Text(
                          p.isBuffering
                              ? 'Collegamento…'
                              : (p.isPlaying ? (p.nowPlaying ?? s.place) : 'In pausa'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  if (p.isPlaying && !p.isBuffering) const LiveBars(),
                  const RecButton(),
                  IconButton(
                    iconSize: 34,
                    icon: p.isBuffering
                        ? const SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(strokeWidth: 2.5))
                        : Icon(p.isPlaying ? Icons.stop_circle : Icons.play_circle_fill,
                            color: accent),
                    onPressed: p.toggle,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class PlayerSheet extends StatelessWidget {
  const PlayerSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([RadioPlayer.i, Library.i, RecController.i]),
      builder: (context, _) {
        final p = RadioPlayer.i;
        final s = p.current;
        if (s == null) return const SizedBox(height: 120);
        final scheme = Theme.of(context).colorScheme;
        final fav = Library.i.isFavorite(s);
        final sleep = p.sleepAt;
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              StationLogo(s, size: 150),
              const SizedBox(height: 18),
              Text(s.name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('${s.flag}  ${s.place}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant)),
              if (s.quality.isNotEmpty || s.tagList.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text([s.quality, s.tagList.join(', ')].where((x) => x.isNotEmpty).join(' · '),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
              ],
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    if (p.isPlaying && !p.isBuffering)
                      const LiveBars()
                    else
                      Icon(Icons.radio, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        p.isBuffering
                            ? 'Collegamento alla radio…'
                            : !p.isPlaying
                                ? 'Fermo'
                                : (p.nowPlaying ?? 'In diretta'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    iconSize: 30,
                    tooltip: 'Preferito',
                    icon: Icon(fav ? Icons.favorite : Icons.favorite_border,
                        color: fav ? Colors.pinkAccent : null),
                    onPressed: () => Library.i.toggleFavorite(s),
                  ),
                  IconButton.filled(
                    iconSize: 44,
                    style: IconButton.styleFrom(
                        backgroundColor: accent, foregroundColor: Colors.black),
                    icon: p.isBuffering
                        ? const SizedBox(
                            width: 40,
                            height: 40,
                            child: Padding(
                              padding: EdgeInsets.all(8),
                              child: CircularProgressIndicator(
                                  strokeWidth: 3, color: Colors.black),
                            ))
                        : Icon(p.isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded),
                    onPressed: p.toggle,
                  ),
                  PopupMenuButton<int>(
                    tooltip: 'Spegnimento automatico',
                    icon: Icon(Icons.bedtime_outlined,
                        size: 30, color: sleep != null ? accent : null),
                    onSelected: (m) => p.setSleep(m == 0 ? null : Duration(minutes: m)),
                    itemBuilder: (_) => [
                      for (final m in [15, 30, 45, 60, 90, 120])
                        PopupMenuItem(value: m, child: Text('Spegni tra $m minuti')),
                      if (sleep != null)
                        const PopupMenuItem(value: 0, child: Text('Annulla spegnimento')),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const BigRecButton(),
              if (sleep != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Si spegne alle ${sleep.hour.toString().padLeft(2, '0')}:${sleep.minute.toString().padLeft(2, '0')}',
                    style: const TextStyle(color: accent),
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  if (recAllowed)
                    TextButton.icon(
                      icon: const Icon(Icons.alarm_add),
                      label: const Text('Programma'),
                      onPressed: () {
                        final nav = Navigator.of(context);
                        final root = nav.context;
                        nav.pop();
                        openScheduleEditor(root, station: s);
                      },
                    ),
                  if (s.hasGeo)
                    TextButton.icon(
                      icon: const Icon(Icons.public),
                      label: const Text('Mostra sulla mappa'),
                      onPressed: () => showOnMap(context, s),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}


const recRed = Color(0xFFFF4D4D);

/// Pulsante rotondo ● nel mini player: avvia / ferma la registrazione.
class RecButton extends StatelessWidget {
  const RecButton({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([RecController.i, RadioPlayer.i]), builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    if (!recAllowed) return const SizedBox.shrink();
    final rec = RecController.i;
    final p = RadioPlayer.i;
    if (rec.anySaving) {
      return const Padding(
        padding: EdgeInsets.all(10),
        child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: recRed)),
      );
    }
    return IconButton(
      tooltip: rec.anyRecording ? 'Ferma e salva' : 'Registra',
      iconSize: 30,
      icon: Icon(rec.anyRecording ? Icons.stop_circle_outlined : Icons.fiber_manual_record,
          color: recRed),
      onPressed: rec.anyRecording
          ? rec.stopAny
          : (p.isPlaying && !p.isBuffering ? rec.start : null),
    );
  }
}

/// Pulsante grande nel lettore.
class BigRecButton extends StatelessWidget {
  const BigRecButton({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([RecController.i, RadioPlayer.i]), builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    if (!recAllowed) return const SizedBox.shrink();
    final rec = RecController.i;
    final p = RadioPlayer.i;
    if (rec.busy) return const RecBanner();
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: recRed,
          side: const BorderSide(color: recRed),
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
        icon: const Icon(Icons.fiber_manual_record),
        label: const Text('Registra questa radio', style: TextStyle(fontWeight: FontWeight.w700)),
        onPressed: p.isPlaying && !p.isBuffering
            ? rec.start
            : (p.current != null ? () => rec.recordStation(p.current!) : null),
      ),
    );
  }
}

/// Striscia rossa: REC, tempo, dimensione, Ferma.
class RecBanner extends StatefulWidget {
  const RecBanner({super.key});
  @override
  State<RecBanner> createState() => _RecBannerState();
}

class _RecBannerState extends State<RecBanner> with SingleTickerProviderStateMixin {
  DateTime? _saveStart;
  late final AnimationController _blink =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..repeat(reverse: true);

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: RecController.i,
      builder: (context, _) {
        final rec = RecController.i;
        if (!rec.busy) {
          _saveStart = null;
          return const SizedBox.shrink();
        }
        final saving = rec.saving ?? (rec.extStopping || rec.extSaving ? 0.0 : null);
        if (saving == null) _saveStart = null;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          padding: saving != null ? const EdgeInsets.fromLTRB(12, 7, 8, 7) : const EdgeInsets.fromLTRB(14, 8, 6, 8),
          decoration: BoxDecoration(
            color: recRed.withValues(alpha: 0.16),
            border: Border.all(color: recRed.withValues(alpha: 0.6)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: saving != null
              ? AnimatedBuilder(
                  animation: _blink,
                  builder: (_, __) {
                    // il salvataggio dura pochi secondi: avanzamento stimato, 100% quando il file è pronto
                    _saveStart ??= DateTime.now();
                    final t = DateTime.now().difference(_saveStart!).inMilliseconds / 1000.0;
                    final est = 0.96 * (1 - math.exp(-t / 2.2));
                    final v = saving > 0 ? math.max(saving, est) : est;
                    return Row(
                      children: [
                        const Icon(Icons.check_circle_outline, color: accent, size: 18),
                        const SizedBox(width: 8),
                        Text('Salvataggio ${(v * 100).round()}%',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 13, fontFeatures: [FontFeature.tabularFigures()])),
                        const SizedBox(width: 12),
                        Expanded(child: StripedBar(value: v, height: 5)),
                        const SizedBox(width: 8),
                      ],
                    );
                  },
                )
              : Row(
                  children: [
                    FadeTransition(
                      opacity: _blink,
                      child: const Icon(Icons.fiber_manual_record, color: recRed, size: 18),
                    ),
                    const SizedBox(width: 8),
                    Text('${rec.external ? '⏰ ' : ''}REC ${fmtDur(rec.elapsed)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                            fontFeatures: [FontFeature.tabularFigures()])),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        rec.external && rec.extEnd != null
                            ? '${rec.recName} · fino alle ${two(rec.extEnd!.hour)}:${two(rec.extEnd!.minute)} · ${fmtSize(rec.recBytes)}'
                            : '${fmtSize(rec.recBytes)} · ${rec.recName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                      ),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: recRed),
                      icon: const Icon(Icons.stop),
                      label: const Text('Ferma e salva'),
                      onPressed: rec.stopAny,
                    ),
                  ],
                ),
        );
      },
    );
  }
}


/// ● accanto al ❤️: grigio = radio spenta, rosso = pronto, ■ = sta registrando.
class _TileRec extends StatelessWidget {
  const _TileRec(this.station);
  final Station station;

  @override
  Widget build(BuildContext context) {
    final rec = RecController.i;
    final p = RadioPlayer.i;
    if (rec.isRecording(station)) {
      if (rec.anySaving) {
        return const Padding(
          padding: EdgeInsets.all(12),
          child: SizedBox(
              width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: recRed)),
        );
      }
      return IconButton(
        tooltip: 'Ferma e salva',
        icon: const Icon(Icons.stop_circle, color: recRed),
        onPressed: rec.stopAny,
      );
    }
    if (rec.isPending(station)) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(
            width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: recRed)),
      );
    }
    final ready = p.isCurrent(station) && p.isPlaying;
    return IconButton(
      tooltip: 'Registra',
      icon: Icon(Icons.fiber_manual_record,
          color: ready ? recRed : Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.6)),
      onPressed: rec.busy ? null : () => rec.recordStation(station),
    );
  }
}


/// In basso in ogni pagina: striscia REC + mini player.
class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key});

  @override
  Widget build(BuildContext context) => const Column(
        mainAxisSize: MainAxisSize.min,
        children: [AdBanner(), RecBanner(), MiniPlayer()],
      );
}


/// Scelta della lingua: bandiera della lingua attuale, menu con tutte le lingue.
class LangButton extends StatelessWidget {
  const LangButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Lang.i,
      builder: (context, _) => PopupMenuButton<String>(
        tooltip: tr('Lingua'),
        onSelected: (v) {
          if (v == '_pro') {
            openPaywall(context);
          } else if (v == '_upd') {
            checkForUpdateNow(context);
          } else if (!v.startsWith('_')) {
            Lang.i.set(v);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: '_pro',
            child: Row(children: [
              Icon(Pro.i.isPro ? Icons.verified : Icons.workspace_premium, color: accent),
              const SizedBox(width: 12),
              Flexible(child: Text(Pro.i.isPro ? 'Devoo Radio Pro' : 'Passa a Pro')),
            ]),
          ),
          if (Pro.i.isProPackage || appDist == 'site')
            const PopupMenuItem(
              value: '_upd',
              child: Row(children: [Icon(Icons.system_update), SizedBox(width: 12), Text('Cerca aggiornamenti')]),
            ),
          PopupMenuItem(
            value: '_ver',
            enabled: false,
            child: Text('${Pro.i.appName} · ${appBuild > 0 ? 'build $appBuild' : 'sviluppo'}',
                style: const TextStyle(fontSize: 13)),
          ),
          const PopupMenuDivider(),
          for (final (code, flag, name) in Lang.all)
            PopupMenuItem(
              value: code,
              child: Row(children: [
                Text(flag, style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 12),
                Text(name, style: TextStyle(fontWeight: code == Lang.i.code ? FontWeight.w800 : FontWeight.w400)),
                if (code == Lang.i.code) ...[const Spacer(), const Icon(Icons.check, color: accent, size: 18)],
              ]),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Text(Lang.i.flag, style: const TextStyle(fontSize: 24)),
        ),
      ),
    );
  }
}
