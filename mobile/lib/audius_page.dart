import 'audius_collections_page.dart';
import 'track_artwork.dart';
import 'lain_design.dart';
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
  static const personalKey='personal',searchKey='search';
  final searchController=TextEditingController();
  String activeQuery='';
  int searchOffset=0;
  bool searchMore=false;
  bool get isSearch=>genre==searchKey;
  String genre = personalKey;
  int onlinePercent=50;
  AudiusPersonal? personal;
  bool get isPersonal=>genre==personalKey;
  List<AudiusTrack> rows = [];
  AudiusTrack? get selected=>player.audiusCurrent;
  Map<String,String> decisions = {};
  bool saving = false, tasteReady = false, showHidden = false;
  String? tasteError;
  AudiusTaste? get taste {final api=widget.localPlayer.api;return api==null?null:AudiusTaste(api);}
  List<AudiusTrack> get ranked => isPersonal ? (personal?.tracks??const <AudiusTrack>[]) : AudiusTaste.rank(rows,decisions);
  List<AudiusTrack> get visible => showHidden ? rows : ranked;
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
    searchController.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final g = ++generation;
    final requested = genre;
    if(isSearch){await search();return;}
    setState(() {loading = true; error = null; rows = []; decisions = {}; personal=null; tasteReady=false; tasteError=null;});
    try {
      if(requested==personalKey){
        final client=taste;
        if(client==null)throw StateError('No LAIN session');
        final candidates=<AudiusTrack>[];
        var failures=0;
        for(final gName in AudiusDiscovery.genres){
          if(!mounted||g!=generation)return;
          try{candidates.addAll(await discovery.trending(gName));}
          on AudiusHttpError catch(e){if(e.stopRequests)rethrow;failures++;}
          catch(_){failures++;}
          if(g!=generation||!mounted)return;
          await Future<void>.delayed(const Duration(milliseconds:500));
        }
        if(!mounted||g!=generation)return;
        if(failures==AudiusDiscovery.genres.length)throw StateError('No genres available');
        final ids=<String>{};
        final unique=candidates.where((t)=>ids.add(t.id)).take(80).toList();
        final result=await client.recommend(unique);
        if(mounted&&g==generation)setState((){
          rows=unique;personal=result;decisions=result.decisions;tasteReady=true;
          if(failures>0)tasteError='Часть жанров временно недоступна.';
        });
        return;
      }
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
      if (mounted && g == generation) setState(() => error = requested==personalKey?'Персональная подборка недоступна. Проверь сервер или выбери жанр.':'Каталог Audius недоступен. Повтори позже.');
    } finally {
      if (mounted && g == generation) setState(() => loading = false);
    }
  }

  Future<void> search({bool append=false})async{
    if(loading||saving||!isSearch)return;
    final query=append?activeQuery:searchController.text.trim();
    if(query.length<2||query.length>100){setState(()=>error='Введи от 2 до 100 символов.');return;}
    final offset=append?searchOffset:0;
    if(offset>80)return;
    final g=++generation;
    setState((){
      loading=true;error=null;tasteError=null;
      if(!append){rows=[];decisions={};personal=null;tasteReady=false;searchMore=false;activeQuery=query;searchOffset=0;}
    });
    try{
      final result=await discovery.search(query,offset:offset);
      if(!mounted||g!=generation)return;
      String identity(AudiusTrack t)=>[t.artist,t.title].map((s)=>s.trim().toLowerCase().replaceAll(RegExp(r'\s+'),' ')).join('\u0000');
      final seen=rows.map((t)=>t.id).toSet(),names=rows.map(identity).toSet();
      final added=result.where((t)=>seen.add(t.id)&&names.add(identity(t))).toList();
      setState((){
        rows=[...rows,...added];searchOffset=offset+20;
        // A short filtered page need not mean the upstream catalog ended.
        searchMore=offset<80;
      });
      try{
        final client=taste;
        if(client==null)throw StateError('No LAIN session');
        final saved=await client.decisions(added);
        if(mounted&&g==generation)setState((){decisions.addAll(saved);tasteReady=true;});
      }catch(_){
        if(mounted&&g==generation)setState(()=>tasteError='Оценки недоступны для новых результатов.');
      }
    }catch(_){if(mounted&&g==generation)setState(()=>error='Поиск Audius недоступен. Повтори позже.');}
    finally{if(mounted&&g==generation)setState(()=>loading=false);}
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
      if(action=='never'||action=='interesting'||(isPersonal&&action=='later'))await player.removeUpcomingAudius(track.id);
      if(mounted&&g==generation)setState(() {
        if(action=='clear'){decisions.remove(track.id);}else{decisions[track.id]=action;}
        if(personal!=null&&(action=='never'||action=='interesting'||action=='later')){
          final old=personal!;
          personal=AudiusPersonal(old.tracks.where((t)=>t.id!=track.id).toList(),decisions,old.reasons,old.reactionCount);
        }
      });
      if(isPersonal&&mounted&&g==generation){
        try{
          final updated=await client.recommend(rows);
          if(mounted&&g==generation)setState((){personal=updated;decisions=updated.decisions;});
        }catch(_){
          if(mounted&&g==generation)setState(()=>tasteError='Оценка сохранена. Обнови подборку для пересчёта.');
        }
      }
    } catch (_) {
      if(mounted&&g==generation)setState(()=>tasteError='Не удалось сохранить оценку. Повтори попытку.');
    } finally {
      if(mounted)setState(()=>saving=false);
    }
  }

  Future<void> play(AudiusTrack track) async {
    if(player.busy)return;
    final list=[track,...ranked.where((t)=>t.id!=track.id)];
    await player.startAudius(list);
  }

  Future<void> playAll() async{
    if(ranked.isNotEmpty&&!player.busy)await player.startAudius(ranked);
  }

  Future<void> startRadio()async{
    if(isPersonal&&ranked.isNotEmpty&&!player.busy)await player.startAudius(ranked,radio:true);
  }

  Future<void> startMixed({bool radio=false})async{
    if(isPersonal&&ranked.isNotEmpty&&!player.busy)await player.startMixed(ranked,onlinePercent:onlinePercent,radio:radio);
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Audius · новая музыка'), actions: [
      IconButton(onPressed: loading || saving ? null : load, icon: const Icon(Icons.refresh)),
    ]),
    body: LainBackdrop(child:ListView(padding:const EdgeInsets.all(16),children: [
      const GlassPanel(spectrum:true,child:LainSection(eyebrow:'A U D I U S',title:'За пределами коллекции',subtitle:'Онлайн-потоки и новые музыкальные открытия. Оценки сохраняются в LAIN.')),
      const SizedBox(height:8),
      ListTile(leading:const Icon(Icons.library_music),title:const Text('Мои оценки · 5 списков'),trailing:const Icon(Icons.chevron_right),onTap:player.api==null?null:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>AudiusCollectionsPage(player:player)))),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: DropdownButton<String>(
        isExpanded: true, value: genre,
        items: [const DropdownMenuItem(value:personalKey,child:Text('Для тебя')),const DropdownMenuItem(value:searchKey,child:Text('Поиск')), ...AudiusDiscovery.musicGenres.map((g) => DropdownMenuItem(value: g, child: Text(g)))],
        onChanged: loading || saving ? null : (value) {
          if (value == null || value == genre) return;
          setState(() => genre = value);
          if(value==searchKey){generation++;setState((){rows=[];decisions={};personal=null;error=null;tasteError=null;tasteReady=false;searchMore=false;});}
          else{unawaited(load());}
        },
      )),
      if(isSearch) Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:TextField(controller:searchController,maxLength:100,textInputAction:TextInputAction.search,onSubmitted:(_)=>search(),decoration:InputDecoration(labelText:'Исполнитель или трек',suffixIcon:IconButton(onPressed:loading||saving?null:()=>search(),icon:const Icon(Icons.search))))),
      if (loading || player.busy || saving) const LinearProgressIndicator(),
      FilledButton.icon(onPressed:loading||saving||player.busy||ranked.isEmpty?null:playAll,icon:const Icon(Icons.play_arrow),label:const Text('Слушать подборку')),
      if(isPersonal) FilledButton.icon(onPressed:loading||saving||player.busy||ranked.isEmpty?null:startRadio,icon:const Icon(Icons.waves),label:const Text('Персональная онлайн-волна')),
      if(isPersonal) ...[
        const SizedBox(height:12),
        GlassPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Смешанная волна',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:6),
        Text('Доля Audius в смешанной подборке: $onlinePercent%'),
        Slider(value:onlinePercent.toDouble(),min:25,max:75,divisions:2,label:'$onlinePercent%',onChanged:player.busy?null:(v)=>setState(()=>onlinePercent=v.round())),
        OutlinedButton.icon(onPressed:loading||saving||player.busy||ranked.isEmpty?null:startMixed,icon:const Icon(Icons.shuffle),label:const Text('Смешать с медиатекой')),
        FilledButton.icon(onPressed:loading||saving||player.busy||ranked.isEmpty?null:()=>startMixed(radio:true),icon:const Icon(Icons.waves),label:const Text('Смешанная волна')),
        ])),
      ],
      if(player.radioLoading||player.mixedLoading)const Text('Пополняем очередь…'),
      if(player.mixedStatus!=null)Padding(padding:const EdgeInsets.all(8),child:Text(player.mixedStatus!)),
      if(player.radioStatus!=null)Padding(padding:const EdgeInsets.all(8),child:Text(player.radioStatus!)),
      if(isPersonal&&personal!=null) Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Text('По исполнителям и жанрам · оценок Audius: ${personal!.reactionCount}')),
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
      if(player.error!=null&&(player.audiusMode||player.mixedMode))Text(player.error!),
      if(!loading&&visible.isEmpty)const Padding(padding:EdgeInsets.all(24),child:Center(child:Text('Нет подходящих треков.'))),
      for(final track in visible)
          ListTile(
            leading: TrackArtwork(urls:track.thumbnail,online:true,size:48),
            title: Text(track.title), subtitle: Text([track.artist,if(isSearch)track.genre,if(decisions[track.id]!=null)AudiusTaste.labels[decisions[track.id]]??'',if(isPersonal)...(personal?.reasons[track.id]??const <String>[]).map((reason)=>AudiusPersonal.labels[reason]).whereType<String>()].join(' · ')),
            trailing:IconButton(tooltip:'Оценить',onPressed:!tasteReady||saving?null:()=>react(track),icon:const Icon(Icons.more_vert)),
            selected: selected?.id == track.id,
            onTap: player.busy || loading || saving ? null : () => play(track),
          ),
      if(isSearch&&searchMore)TextButton(onPressed:loading||saving?null:()=>search(append:true),child:const Text('Ещё результаты')),
    ])),
  );
}
