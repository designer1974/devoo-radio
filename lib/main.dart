import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'favorites_page.dart';
import 'map_page.dart';
import 'player.dart';
import 'recorder.dart';
import 'recording.dart';
import 'recordings_page.dart';
import 'schedule.dart';
import 'search_page.dart';
import 'ads.dart';
import 'paywall.dart';
import 'ping.dart';
import 'pro.dart';
import 'store.dart';
import 'update.dart';
import 'widgets.dart';
import 'i18n.dart';
import 'diag.dart';
import 'rec_notice.dart';

void main() {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // Un errore in un widget non deve mai chiudere l'app
    FlutterError.onError = (d) {
      FlutterError.presentError(d);
      Diag.log(d.exception, d.stack);
    };
    ErrorWidget.builder = (_) => const SizedBox.shrink();
    await _safe(Diag.init);
    try {
      await JustAudioBackground.init(
        androidNotificationChannelId: 'com.designer1974.devoo_radio.audio',
        androidNotificationChannelName: 'Devoo Radio',
        androidNotificationOngoing: true,
      );
    } catch (e) {
      debugPrint('Audio in background non disponibile: $e');
    }
    // ogni passo ha un limite di tempo: l'app deve aprirsi comunque
    await _safe(Lang.i.init);
    await _safe(Pro.i.init);
    await _safe(Library.i.init);
    await _safe(RecSettings.i.load);
    runApp(const DevooRadioApp());
    unawaited(StationStore.i.init());
    unawaited(initAds());
    unawaited(RecController.i.recoverInterrupted());
    if (appDist == 'site') Ping.start(); // collegamento giornaliero con devoo.it (licenze)
  }, (error, stack) => Diag.log(error, stack));
}

Future<void> _safe(Future<void> Function() f) async {
  try {
    await f().timeout(const Duration(seconds: 4));
  } catch (e, s) {
    Diag.log(e, s);
  }
}

class DevooRadioApp extends StatelessWidget {
  const DevooRadioApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
      surface: const Color(0xFF10151B),
    );
    return ListenableBuilder(
      listenable: Lang.i,
      builder: (context, _) => MaterialApp(
      navigatorKey: appNavigatorKey,
      title: Pro.i.appName,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF0B0F14),
        focusColor: accent.withValues(alpha: 0.28), // si vede bene col telecomando della TV
      ),
      theme: ThemeData(colorScheme: scheme, useMaterial3: true),
      home: const HomeShell(),
      // lingue: anche l'arabo, scritto da destra a sinistra
      locale: Locale(Lang.i.code),
      supportedLocales: [for (final c in Lang.codes) Locale(c)],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  StreamSubscription<String>? _errors;
  StreamSubscription<String>? _recMsgs;
  StreamSubscription<void>? _recLimit;
  // tornando nell'app: aggiorna registrazioni e programmi (possono essere finiti ad app chiusa)
  late final AppLifecycleListener _life = AppLifecycleListener(onResume: () {
    Recordings.i.reload();
    Schedules.i.reload();
  });

  @override
  void initState() {
    super.initState();
    _recMsgs = RecController.i.messages.listen(_snack);
    _recLimit = RecController.i.limitReached.listen((_) => _limitPopup());
    _life.hashCode; // avvia l'ascolto
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Diag.showIfAny(context);
    });
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (mounted && (Pro.i.isProPackage || appDist == 'site')) checkForUpdate(context); // versione GitHub e APK del sito (non gli store)
    });
    Schedules.i.reload();
    _errors = RadioPlayer.i.errors.listen((msg) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
    });
  }

  /// Fine dei 15 minuti gratis: la registrazione è salvata, chi vuole di più passa a Pro.
  Future<void> _limitPopup() async {
    final ctx = appNavigatorKey.currentContext;
    if (ctx == null) return;
    final go = await showDialog<bool>(
      context: ctx,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: Color(0xFF22C55E)),
        title: Text(tr('Registrazione salvata')),
        content: Text(tr('Nella versione gratuita ogni registrazione dura al massimo 15 minuti. '
            'La trovi in Registrate. Per registrare di più passa a Pro.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Chiudi'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Passa a Pro'))),
        ],
      ),
    );
    final ctx2 = appNavigatorKey.currentContext;
    if (go == true && ctx2 != null && ctx2.mounted) await openPaywall(ctx2);
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
  }

  @override
  void dispose() {
    _life.dispose();
    _recMsgs?.cancel();
    _recLimit?.cancel();
    _errors?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: tabIndex,
      builder: (context, tab, _) => Scaffold(
        body: IndexedStack(
          index: tab,
          children: [
            const MapPage(),
            const SearchPage(),
            const FavoritesPage(),
            if (recAllowed) const RecordingsPage(),
          ],
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AdBanner(),
            const RecBanner(),
            const MiniPlayer(),
            NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => tabIndex.value = i,
              destinations: [
                NavigationDestination(
                    icon: Icon(Icons.public_outlined), selectedIcon: Icon(Icons.public), label: tr('Mappa')),
                NavigationDestination(icon: Icon(Icons.search), label: tr('Cerca')),
                NavigationDestination(
                    icon: Icon(Icons.favorite_border),
                    selectedIcon: Icon(Icons.favorite),
                    label: tr('Preferiti')),
                if (recAllowed)
                  NavigationDestination(
                      icon: Icon(Icons.mic_none), selectedIcon: Icon(Icons.mic), label: tr('Registrate')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
