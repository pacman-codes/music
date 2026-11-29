import 'dart:async';
import 'package:flutter/material.dart';
import 'audius.dart';
import 'audius_taste.dart';
import 'audius_collections.dart';
import 'player.dart';

class AudiusCollectionsPage extends StatefulWidget {
  final LainPlayer player;
  const AudiusCollectionsPage({super.key,required this.player});
  @override State<AudiusCollectionsPage> createState()=>_AudiusCollectionsPageState();
}
class _AudiusCollectionsPageState extends State<AudiusCollectionsPage>{
  final discovery=AudiusDiscovery();
  late final AudiusCollections collections;
  String status='add';
  Map<String,int> counts={};
  List<SavedAudiusTrack> rows=[];
  int? nextOffset;
  bool busy=false;
  String? message;
  bool get canPlay=>['add','maybe','later'].contains(status);
  @override void initState(){
    super.initState();
    collections=AudiusCollections(widget.player.api!);
    widget.player.changes.addListener(playerChanged);
    unawaited(load());
  }
  void playerChanged(){if(mounted)setState((){});}
  @override void dispose(){discovery.close();widget.player.changes.removeListener(playerChanged);super.dispose();}
  Future<void> load({bool append=false})async{
    if(busy)return;
    final offset=append?nextOffset:0;
    if(offset==null)return;
    setState((){busy=true;message=null;if(!append){rows=[];nextOffset=null;}});
    try{
      final totals=await collections.counts();
      final page=await collections.page(status,offset:offset);
      if(!mounted)return;
      final seen=rows.map((t)=>t.id).toSet();
      setState((){counts=totals;rows=[...rows,...page.tracks.where((t)=>seen.add(t.id))];nextOffset=page.nextOffset;});
    }catch(_){if(mounted)setState(()=>message='Не удалось загрузить сохранённые оценки.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> change(SavedAudiusTrack track)async{
    if(busy)return;
    final action=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:ListView(shrinkWrap:true,children:[
      ListTile(title:Text(track.title),subtitle:Text(track.artist)),
      for(final entry in AudiusTaste.labels.entries)ListTile(title:Text(entry.value),selected:entry.key==track.status,onTap:()=>Navigator.pop(ctx,entry.key)),
      ListTile(title:const Text('Снять оценку'),onTap:()=>Navigator.pop(ctx,'clear')),
    ])));
    if(action==null||!mounted||busy)return;
    setState(()=>busy=true);
    try{
      await collections.change(track,action=='clear'?null:action);
      if(['never','interesting','later'].contains(action))await widget.player.removeUpcomingAudius(track.id);
      if(mounted)setState(()=>busy=false);
      if(mounted)await load();
    }catch(_){if(mounted)setState(()=>message='Не удалось изменить оценку.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> play(List<SavedAudiusTrack> selected)async{
    if(busy||widget.player.busy||!canPlay||selected.isEmpty)return;
    setState((){busy=true;message='Проверяем доступность треков Audius…';});
    final ready=<AudiusTrack>[];
    var unavailable=0;
    try{
      for(final saved in selected.take(10)){
        if(!mounted)return;
        try{
          final track=await discovery.byId(saved.id);
          if(track!=null){ready.add(track);}else{unavailable++;}
        }on AudiusHttpError catch(e){
          if(e.stopRequests)rethrow;
          unavailable++;
        }catch(_){unavailable++;}
        if(!mounted)return;
        if(selected.length>1)await Future<void>.delayed(const Duration(milliseconds:500));
      }
      if(!mounted)return;
      if(ready.isNotEmpty&&!widget.player.busy){
        await widget.player.startAudius(ready);
        if(mounted)setState(()=>message='В очереди: '+ready.length.toString()+' · недоступно: '+unavailable.toString());
      }else{setState(()=>message='Нет доступных треков или плеер занят.');}
    }catch(_){if(mounted)setState(()=>message='Audius ограничил запросы или временно недоступен. Повтори позже.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Мои оценки · Audius'),actions:[
    IconButton(onPressed:busy?null:()=>load(),icon:const Icon(Icons.refresh)),
  ]),body:ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Пять списков синхронизируются между подключёнными устройствами. Это ссылки на онлайн-музыку, не скачанные файлы.'),
    for(final value in AudiusCollections.statuses)
      ListTile(selected:status==value,title:Text(AudiusTaste.labels[value]!),trailing:Text((counts[value]??0).toString()),
        onTap:busy?null:(){setState(()=>status=value);unawaited(load());}),
    const Divider(),
    Text(AudiusTaste.labels[status]!,style:Theme.of(context).textTheme.titleLarge),
    if(canPlay&&rows.isNotEmpty)FilledButton.icon(onPressed:busy||widget.player.busy?null:()=>play(rows.take(10).toList()),
      icon:const Icon(Icons.play_arrow),label:const Text('Слушать первые 10')),
    if(!canPlay)const Text('Этот список хранится для управления вкусом, а не для автоматического воспроизведения.'),
    if(busy)const LinearProgressIndicator(),
    if(message!=null)Text(message!),
    if(!busy&&rows.isEmpty)const Text('Здесь пока нет композиций.'),
    for(final track in rows)ListTile(
      leading:Icon(canPlay?Icons.music_note:Icons.bookmark_outline),
      title:Text(track.title),subtitle:Text(track.artist+' · '+track.genre),
      onTap:busy||widget.player.busy||!canPlay?null:()=>play([track]),
      trailing:IconButton(onPressed:busy?null:()=>change(track),icon:const Icon(Icons.more_vert),tooltip:'Изменить оценку')),
    if(nextOffset!=null)TextButton(onPressed:busy?null:()=>load(append:true),child:const Text('Ещё')),
  ]));
}
