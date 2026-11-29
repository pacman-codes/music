import 'dart:async';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'audius.dart';
import 'player.dart';

/// Deliberately foreground-only: no offline files, journal, or local track IDs.
class AudiusPage extends StatefulWidget {
  final LainPlayer localPlayer;
  const AudiusPage({super.key, required this.localPlayer});
  @override State<AudiusPage> createState() => _AudiusPageState();
}

class _AudiusPageState extends State<AudiusPage> with WidgetsBindingObserver {
  final discovery = AudiusDiscovery();
  final audio = AudioPlayer();
  late final StreamSubscription<bool> localPlaying;
  String genre = AudiusDiscovery.genres.first;
  List<AudiusTrack> rows = [];
  AudiusTrack? selected;
  bool loading = false, preparing = false, foreground = true;
  String? error;
  int generation = 0, playbackGeneration = 0;

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    localPlaying = widget.localPlayer.engine.playingStream.listen((playing) {
      if (playing && mounted) unawaited(stop());
    });
    unawaited(load());
  }

  @override void dispose() {
    generation++; playbackGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(localPlaying.cancel());
    discovery.close();
    unawaited(audio.dispose());
    super.dispose();
  }

  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) unawaited(stop());
  }

  Future<void> load() async {
    final g = ++generation;
    final requested = genre;
    setState(() {loading = true; error = null; rows = [];});
    try {
      final result = await discovery.trending(requested);
      if (mounted && g == generation) setState(() => rows = result);
    } catch (_) {
      if (mounted && g == generation) setState(() => error = 'Каталог Audius недоступен. Повтори позже.');
    } finally {
      if (mounted && g == generation) setState(() => loading = false);
    }
  }

  Future<void> stop() async {
    playbackGeneration++;
    if (mounted) setState(() {selected = null; preparing = false;});
    try {await audio.stop();} catch (_) {}
  }

  Future<void> play(AudiusTrack track) async {
    if (!foreground || preparing) return;
    final g = ++playbackGeneration;
    setState(() {preparing = true; selected = track; error = null;});
    try {
      await widget.localPlayer.pause();
      if (!mounted || !foreground || g != playbackGeneration || widget.localPlayer.engine.playing) return;
      await audio.stop();
      if (!mounted || g != playbackGeneration) return;
      // Only the official public endpoint, no Authorization, LAIN headers or caching.
      await audio.setAudioSource(AudioSource.uri(track.streamUri)).timeout(const Duration(seconds: 25));
      if (!mounted || !foreground || g != playbackGeneration || widget.localPlayer.engine.playing) {
        return;
      }
      unawaited(audio.play().catchError((Object e) {
        if (mounted && g == playbackGeneration) setState(() => error = 'Поток Audius недоступен.');
      }));
    } catch (_) {
      if (mounted && g == playbackGeneration) setState(() {error = 'Не удалось открыть поток Audius.'; selected = null;});
      if (mounted && g == playbackGeneration) {try {await audio.stop();} catch (_) {}}
    } finally {
      if (mounted && g == playbackGeneration) setState(() => preparing = false);
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Audius · новая музыка'), actions: [
      IconButton(onPressed: loading ? null : load, icon: const Icon(Icons.refresh)),
    ]),
    body: Column(children: [
      const Padding(padding: EdgeInsets.all(12), child: Text('Публичные потоки Audius. Только онлайн; без загрузки в медиатеку и без оценок LAIN. При выходе с экрана воспроизведение остановится.')),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: DropdownButton<String>(
        isExpanded: true, value: genre,
        items: AudiusDiscovery.genres.map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
        onChanged: loading ? null : (value) {
          if (value == null || value == genre) return;
          setState(() => genre = value);
          unawaited(load());
        },
      )),
      if (loading || preparing) const LinearProgressIndicator(),
      if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      if (selected != null) StreamBuilder<PlayerState>(
        stream: audio.playerStateStream,
        builder: (_, snapshot) => ListTile(
          title: Text(selected?.title ?? ''),
          subtitle: Text(preparing ? 'Подключение…' : snapshot.data?.processingState == ProcessingState.completed ? 'Завершено' : snapshot.data?.playing == true ? 'Воспроизводится' : 'Остановлено'),
          trailing: IconButton(onPressed: stop, icon: const Icon(Icons.stop)),
        ),
      ),
      Expanded(child: !loading && rows.isEmpty
        ? const Center(child: Text('Нет подходящих треков.'))
        : ListView.builder(itemCount: rows.length, itemBuilder: (_, i) {
          final track = rows[i];
          return ListTile(
            leading: const Icon(Icons.play_circle_outline),
            title: Text(track.title), subtitle: Text(track.artist),
            selected: selected?.id == track.id,
            onTap: preparing ? null : () => play(track),
          );
        })),
    ]),
  );
}
