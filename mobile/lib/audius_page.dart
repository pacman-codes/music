import 'dart:async';
import 'package:flutter/material.dart';
import 'audius.dart';
import 'audius_taste.dart';
import 'player.dart';

/// Uses the common LAIN player, with a provider-only online queue.
class AudiusPage extends StatefulWidget {
  final LainPlayer localPlayer;
  const AudiusPage({super.key, required this.localPlayer});
  @override State<AudiusPage> createState() => _AudiusPageState();
}

class _AudiusPageState extends State<AudiusPage> {
  final discovery = AudiusDiscovery();
  LainPlayer get player=>widget.localPlayer;
  String genre = AudiusDiscovery.genres.first;
  List<AudiusTrack> rows = [];
  AudiusTrack? get selected=>player.audiusCurrent;
  Map<String,String> decisions = {};
  bool saving = false, tasteReady = false, showHidden = false;
  String? tasteError;
  AudiusTaste? get taste {final api=widget.localPlayer.api;return api==null?null:AudiusTaste(api);}
  List<AudiusTrack> get visible => showHidden ? rows : AudiusTaste.rank(rows, decisions);
  bool loading = false;
  String? error;
  int generation = 0;

  @override void initState() {
    super.initState();
    player.changes.addListener(playerChanged);
    unawaited(load());
  }

  void playerChanged(){if(mounted)setState((){});}

  @override void dispose() {
    generation++;
    player.changes.removeListener(playerChanged);
    discovery.close();
    super.dispose();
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
        final saved=await client.decisions(result);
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
      if(action=='never'||action=='interesting')await player.removeUpcomingAudius(track.id);
      if(mounted&&g==generation)setState(() {
        if(action=='clear'){decisions.remove(track.id);}else{decisions[track.id]=action;}
      });
    } catch (_) {
      if(mounted&&g==generation)setState(()=>tasteError='Не удалось сохранить оценку. Повтори попытку.');
    } finally {
      if(mounted)setState(()=>saving=false);
    }
  }

  Future<void> play(AudiusTrack track) async {
    if(player.busy)return;
    final ranked=AudiusTaste.rank(rows,decisions);
    final list=[track,...ranked.where((t)=>t.id!=track.id)];
    await player.startAudius(list);
  }

  Future<void> playAll() async{
    final ranked=AudiusTaste.rank(rows,decisions);
    if(ranked.isNotEmpty&&!player.busy)await player.startAudius(ranked);
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Audius · новая музыка'), actions: [
      IconButton(onPressed: loading || saving ? null : load, icon: const Icon(Icons.refresh)),
    ]),
    body: Column(children: [
      const Padding(padding: EdgeInsets.all(12), child: Text('Онлайн-потоки Audius. Оценки сохраняются в LAIN. Воспроизведение продолжится в основном плеере.')),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: DropdownButton<String>(
        isExpanded: true, value: genre,
        items: AudiusDiscovery.genres.map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
        onChanged: loading || saving ? null : (value) {
          if (value == null || value == genre) return;
          setState(() => genre = value);
          unawaited(load());
        },
      )),
      if (loading || player.busy || saving) const LinearProgressIndicator(),
      FilledButton.icon(onPressed:loading||player.busy||AudiusTaste.rank(rows,decisions).isEmpty?null:playAll,icon:const Icon(Icons.play_arrow),label:const Text('Слушать подборку')),
      if(tasteError!=null) Padding(padding:const EdgeInsets.all(8),child:Text(tasteError!)),
      SwitchListTile(dense:true,title:const Text('Показывать исключённые'),value:showHidden,onChanged:(v)=>setState(()=>showHidden=v)),
      if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      if (selected != null) ...[
        ListTile(dense:true,title:Text(selected!.title,maxLines:1,overflow:TextOverflow.ellipsis),subtitle:Text(selected!.artist+' · Audius')),
        Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          IconButton(onPressed:player.busy?null:player.skipToPrevious,icon:const Icon(Icons.skip_previous)),
          IconButton(onPressed:player.busy?null:player.engine.playing?player.pause:player.play,icon:Icon(player.engine.playing?Icons.pause:Icons.play_arrow)),
          IconButton(onPressed:player.busy?null:player.skipToNext,icon:const Icon(Icons.skip_next)),
          IconButton(onPressed:player.busy?null:player.stop,icon:const Icon(Icons.stop)),
        ]),
      ],
      if(player.error!=null&&player.audiusMode)Text(player.error!),
      Expanded(child: !loading && visible.isEmpty
        ? const Center(child: Text('Нет подходящих треков.'))
        : ListView.builder(itemCount: visible.length, itemBuilder: (_, i) {
          final track = visible[i];
          return ListTile(
            leading: const Icon(Icons.play_circle_outline),
            title: Text(track.title), subtitle: Text(track.artist + (decisions[track.id]==null?'':' · '+(AudiusTaste.labels[decisions[track.id]]??''))),
            trailing:IconButton(tooltip:'Оценить',onPressed:!tasteReady||saving?null:()=>react(track),icon:const Icon(Icons.more_vert)),
            selected: selected?.id == track.id,
            onTap: player.busy || loading || saving ? null : () => play(track),
          );
        })),
    ]),
  );
}
