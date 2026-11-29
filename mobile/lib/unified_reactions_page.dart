import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'audius.dart';
import 'audius_taste.dart';
import 'audius_collections.dart';
import 'mixed_queue.dart';
import 'player.dart';

class ReactionItem {
  final String source,status,title,artist;
  final Track? track;
  final SavedAudiusTrack? online;
  final String? mbid;
  const ReactionItem(this.source,this.status,this.title,this.artist,this.track,this.online,this.mbid);
  String get key=>source=='audius'?'audius:'+online!.id:source=='local'?'local:'+track!.id.toString():'catalog:'+mbid!;
  static ReactionItem? parse(dynamic row,String status){
    if(row is! Map||row['status']!=status||row['title'] is! String||row['artist'] is! String)return null;
    final source=row['source'];
    try{
      if(source=='audius'){
        final online=SavedAudiusTrack.parse({...row,'id':row['provider_id']},status);
        if(online==null)return null;
        return ReactionItem(source,status,online.title,online.artist,null,online,null);
      }
      final track=row['track'] is Map?Track.fromJson(Map<String,dynamic>.from(row['track'])):null;
      final mbid=row['mbid'];
      if(source=='local'&&(track==null||track.id<=0))return null;
      if(source=='catalog'&&(mbid is! String||!RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$').hasMatch(mbid)))return null;
      if(source!='local'&&source!='catalog')return null;
      return ReactionItem(source,status,row['title'],row['artist'],track,null,mbid is String?mbid:null);
    }catch(_){return null;}
  }
}

class UnifiedReactionsPage extends StatefulWidget {
  final LainPlayer player;
  const UnifiedReactionsPage({super.key,required this.player});
  @override State<UnifiedReactionsPage> createState()=>_UnifiedReactionsPageState();
}
class _UnifiedReactionsPageState extends State<UnifiedReactionsPage>{
  final discovery=AudiusDiscovery();
  LainApi get api=>widget.player.api!;
  String status='add',source='all';
  Map<String,int> counts={};
  List<ReactionItem> rows=[];
  int? nextOffset;
  bool busy=false;
  String? message;
  bool get canPlay=>['add','maybe','later'].contains(status);
  @override void initState(){super.initState();widget.player.changes.addListener(playerChanged);unawaited(load());}
  void playerChanged(){if(mounted)setState((){});}
  @override void dispose(){discovery.close();widget.player.changes.removeListener(playerChanged);super.dispose();}
  Future<void> load({bool append=false})async{
    if(busy)return;
    final offset=append?nextOffset:0;
    if(offset==null)return;
    setState((){busy=true;message=null;if(!append){rows=[];nextOffset=null;}});
    try{
      final totals=await api.request('GET','/v1/collections/reactions') as Map;
      final page=await api.request('GET','/v1/collections/reactions/'+status,query:{'source':source,'offset':'$offset'}) as Map;
      if(!mounted)return;
      final seen=rows.map((r)=>r.key).toSet();
      final parsed=(page['results'] as List).take(20).map((r)=>ReactionItem.parse(r,status)).whereType<ReactionItem>().where((r)=>seen.add(r.key));
      final next=page['next_offset'];
      setState((){
        counts={for(final r in totals['results'] as List)if(r is Map&&r['status'] is String&&r['count'] is int)r['status'] as String:r['count'] as int};
        rows=[...rows,...parsed];nextOffset=page['has_more']==true&&next is int&&next==offset+20?next:null;
      });
    }catch(_){if(mounted)setState(()=>message='Не удалось загрузить оценки. Проверь сервер.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> change(ReactionItem item)async{
    if(busy)return;
    final action=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:ListView(shrinkWrap:true,children:[
      ListTile(title:Text(item.title),subtitle:Text(item.artist)),
      for(final entry in AudiusTaste.labels.entries)ListTile(title:Text(entry.value),selected:entry.key==item.status,onTap:()=>Navigator.pop(ctx,entry.key)),
      if(item.online!=null)ListTile(title:const Text('Снять оценку'),onTap:()=>Navigator.pop(ctx,'clear')),
    ])));
    if(action==null||!mounted||busy)return;
    setState(()=>busy=true);
    try{
      if(item.online!=null){
        await AudiusCollections(api).change(item.online!,action=='clear'?null:action);
        if(['never','interesting','later'].contains(action))await widget.player.removeUpcomingAudius(item.online!.id);
      }else{
        if(item.source=='catalog'){await api.request('PUT','/v1/discovery/'+item.mbid!+'/reaction',body:{'status':action});}
        else{await api.react(item.track!.id,action);}
        if(item.track!=null&&['never','interesting','later'].contains(action))await widget.player.removeUpcomingLocal(item.track!.id);
      }
      if(mounted){setState(()=>busy=false);await load();}
    }catch(_){if(mounted)setState(()=>message='Не удалось изменить оценку.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> play(List<ReactionItem> items)async{
    if(busy||widget.player.busy||!canPlay)return;
    setState((){busy=true;message='Проверяем доступность…';});
    final ready=<MixedEntry>[];
    var providerStopped=false,unavailable=0;
    try{
      for(final item in items.take(10)){
        if(!mounted)return;
        if(item.online==null){
          final t=item.track;
          if(t!=null&&t.playable){ready.add(MixedEntry.local(t));}else{unavailable++;}
        }else if(!providerStopped){
          try{
            final track=await discovery.byId(item.online!.id);
            if(track!=null){ready.add(MixedEntry.online(track));}else{unavailable++;}
          }on AudiusHttpError catch(e){providerStopped=e.stopRequests;unavailable++;}
          catch(_){unavailable++;}
          if(!mounted)return;
          if(!providerStopped&&items.length>1)await Future<void>.delayed(const Duration(milliseconds:500));
        }else{unavailable++;}
      }
      if(!mounted)return;
      if(ready.isNotEmpty&&!widget.player.busy){
        await widget.player.startMixedEntries(ready);
        if(mounted)setState(()=>message='В очереди: '+ready.length.toString()+' · недоступно: '+unavailable.toString());
      }else{setState(()=>message='Нет доступных треков или плеер занят.');}
    }catch(_){if(mounted)setState(()=>message='Не удалось начать воспроизведение.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  static const sources={'all':'Все','local':'Медиатека','catalog':'MusicBrainz','audius':'Audius'};
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Мои оценки'),actions:[
    IconButton(onPressed:busy?null:()=>load(),icon:const Icon(Icons.refresh)),
  ]),body:ListView(padding:const EdgeInsets.all(16),children:[
    for(final value in AudiusCollections.statuses)ListTile(selected:status==value,title:Text(AudiusTaste.labels[value]!),trailing:Text((counts[value]??0).toString()),
      onTap:busy?null:(){setState(()=>status=value);unawaited(load());}),
    const Divider(),
    DropdownButton<String>(value:source,isExpanded:true,items:[for(final s in sources.entries)DropdownMenuItem(value:s.key,child:Text(s.value))],
      onChanged:busy?null:(v){if(v!=null){setState(()=>source=v);unawaited(load());}}),
    if(canPlay&&rows.isNotEmpty)FilledButton.icon(onPressed:busy||widget.player.busy?null:()=>play(rows.take(10).toList()),
      icon:const Icon(Icons.play_arrow),label:const Text('Слушать первые 10')),
    if(!canPlay)const Text('Список для управления вкусом.'),
    if(busy)const LinearProgressIndicator(),
    if(message!=null)Text(message!),
    if(!busy&&rows.isEmpty)const Text('Нет композиций.'),
    for(final item in rows)ListTile(
      leading:Icon(item.online!=null?Icons.cloud:item.track?.playable==true?Icons.music_note:Icons.bookmark_outline),
      title:Text(item.title),subtitle:Text(item.artist+' · '+sources[item.source]!+(item.online==null&&item.track?.playable!=true?' · Нет аудио':'')),
      onTap:busy||widget.player.busy||!canPlay||(item.online==null&&item.track?.playable!=true)?null:()=>play([item]),
      trailing:IconButton(onPressed:busy?null:()=>change(item),icon:const Icon(Icons.more_vert),tooltip:'Изменить оценку')),
    if(nextOffset!=null)TextButton(onPressed:busy?null:()=>load(append:true),child:const Text('Ещё')),
  ]));
}
