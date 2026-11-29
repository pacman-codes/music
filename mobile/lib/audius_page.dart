import 'dart:async';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'audius.dart';
import 'audius_taste.dart';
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
  Map<String,String> decisions = {};
  bool saving = false, tasteReady = false, showHidden = false;
  String? tasteError;
  AudiusTaste? get taste {final api=widget.localPlayer.api;return api==null?null:AudiusTaste(api);}
  List<AudiusTrack> get visible => showHidden ? rows : AudiusTaste.rank(rows, decisions);
  bool loading = false, preparing = false, foreground = true;
  String? error;
  int generation = 0, playbackGeneration = 0;

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    localPlaying = widget.localPlayer.engine.playingStream.listen((playing) {
      if (playing && mounted && (selected!=null||preparing)) unawaited(stop());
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
    setState(() {loading = true; error = null; rows = []; decisions = {}; tasteReady=false; tasteError=null;});
    try {
      final result = await discovery.trending(requested);
      if (mounted && g == generation) setState(() => rows = result);
      try {
        final client=taste;
        if(client==null) throw StateError('No LAIN session');
        final saved=await client.decisions(requested);
        if(mounted && g==generation) setState(() {decisions=saved;tasteReady=true;});
      } catch (_) {
        if(mounted && g==generation) setState(() => tasteError='Оценки недоступны. Обнови список после обновления сервера.');
      }
    } catch (_) {
      if (mounted && g == generation) setState(() => error = 'Каталог Audius недоступен. Повтори позже.');
    } finally {
      if (mounted && g == generation) setState(() => loading = false);
    }
  }

  Future<void> react(AudiusTrack track) async {
    if(saving||loading||!tasteReady)return;
    final client=taste;
    if(client==null)return;
    final g=generation;
    final previous=decisions[track.id];
    final action=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:ListView(
      shrinkWrap:true,children:[
        ListTile(title:Text(track.title),subtitle:Text(track.artist)),
        for(final entry in AudiusTaste.labels.entries)
          ListTile(title:Text(entry.value),selected:previous==entry.key,
            trailing:previous==entry.key?const Icon(Icons.check):null,
            onTap:()=>Navigator.pop(ctx,entry.key)),
        if(previous!=null)ListTile(title:const Text('Снять оценку'),onTap:()=>Navigator.pop(ctx,'clear')),
      ])));
    if(action==null||!mounted||g!=generation||saving)return;
    setState(() {saving=true;tasteError=null;});
    try {
      await client.save(track,action=='clear'?null:action);
      if(mounted&&g==generation)setState(() {
        if(action=='clear'){decisions.remove(track.id);}else{decisions[track.id]=action;}
      });
    } catch (_) {
      if(mounted&&g==generation)setState(()=>tasteError='Не удалось сохранить оценку. Повтори попытку.');
    } finally {
      if(mounted)setState(()=>saving=false);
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
      IconButton(onPressed: loading || saving ? null : load, icon: const Icon(Icons.refresh)),
    ]),
    body: Column(children: [
      const Padding(padding: EdgeInsets.all(12), child: Text('Публичные потоки Audius. Только онлайн, без загрузки в медиатеку. Оценки сохраняются в LAIN. При выходе с экрана воспроизведение остановится.')),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: DropdownButton<String>(
        isExpanded: true, value: genre,
        items: AudiusDiscovery.genres.map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
        onChanged: loading || saving ? null : (value) {
          if (value == null || value == genre) return;
          setState(() => genre = value);
          unawaited(load());
        },
      )),
      if (loading || preparing || saving) const LinearProgressIndicator(),
      if(tasteError!=null) Padding(padding:const EdgeInsets.all(8),child:Text(tasteError!)),
      SwitchListTile(dense:true,title:const Text('Показывать исключённые'),value:showHidden,onChanged:(v)=>setState(()=>showHidden=v)),
      if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      if (selected != null) StreamBuilder<PlayerState>(
        stream: audio.playerStateStream,
        builder: (_, snapshot) => ListTile(
          title: Text(selected?.title ?? ''),
          subtitle: Text(preparing ? 'Подключение…' : snapshot.data?.processingState == ProcessingState.completed ? 'Завершено' : snapshot.data?.playing == true ? 'Воспроизводится' : 'Остановлено'),
          trailing: IconButton(onPressed: stop, icon: const Icon(Icons.stop)),
        ),
      ),
      Expanded(child: !loading && visible.isEmpty
        ? const Center(child: Text('Нет подходящих треков.'))
        : ListView.builder(itemCount: visible.length, itemBuilder: (_, i) {
          final track = visible[i];
          return ListTile(
            leading: const Icon(Icons.play_circle_outline),
            title: Text(track.title), subtitle: Text(track.artist + (decisions[track.id]==null?'':' · '+(AudiusTaste.labels[decisions[track.id]]??''))),
            trailing:IconButton(tooltip:'Оценить',onPressed:!tasteReady||saving?null:()=>react(track),icon:const Icon(Icons.more_vert)),
            selected: selected?.id == track.id,
            onTap: preparing ? null : () => play(track),
          );
        })),
    ]),
  );
}
