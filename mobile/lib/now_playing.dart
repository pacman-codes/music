import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'api.dart';
import 'player.dart';
import 'audius.dart';
import 'audius_taste.dart';
import 'mixed_queue.dart';

String clockLabel(int ms){
  final seconds=ms.clamp(0,86400000).toInt()~/1000;
  return '${seconds~/60}:${(seconds%60).toString().padLeft(2,'0')}';
}

class NowPlayingPage extends StatefulWidget{
  final LainPlayer player;
  final Future<void> Function(Track) feedback;
  final Future<void> Function(List<Track>) download;
  const NowPlayingPage({super.key,required this.player,required this.feedback,required this.download});
  @override State<NowPlayingPage> createState()=>_NowPlayingPageState();
}
class _NowPlayingPageState extends State<NowPlayingPage>{
  double? drag;
  int? dragTrack;
  LainPlayer get player=>widget.player;
  @override Widget build(BuildContext context)=>ValueListenableBuilder<int>(
    valueListenable:player.changes,builder:(context,_,child){
      final online=player.audiusCurrent;
      if(online!=null)return onlinePage(online);
      final track=player.current;
      return Scaffold(appBar:AppBar(title:const Text('Сейчас играет'),actions:[
        IconButton(onPressed:track==null?null:()=>widget.feedback(track),icon:const Icon(Icons.more_horiz)),
      ]),body:track==null?const Center(child:Text('Выбери песню')):
      ListView(padding:const EdgeInsets.all(20),children:[
        AspectRatio(aspectRatio:1,child:DecoratedBox(decoration:BoxDecoration(
          gradient:const LinearGradient(colors:[Color(0xff3d285f),Color(0xff171421)],begin:Alignment.topLeft,end:Alignment.bottomRight),
          borderRadius:BorderRadius.circular(24)),
          child:const Center(child:Icon(Icons.album_rounded,size:140,color:Color(0xffc7b4ff))))),
        const SizedBox(height:20),
        Text(track.title,style:Theme.of(context).textTheme.headlineMedium),
        Text(track.artist,style:Theme.of(context).textTheme.titleMedium),
        if(player.offlineOnly)const Text('Офлайн · скачанный файл'),
        if(player.mixedMode)Text(player.mixedRadioActive?'Смешанная волна · медиатека':'Смешанная подборка · медиатека'),
        if(player.mixedLoading)const Text('Пополняем очередь…'),
        if(player.mixedStatus!=null)Text(player.mixedStatus!),
        StreamBuilder<Duration>(stream:player.engine.positionStream,builder:(context,snapshot){
          final duration=player.engine.duration?.inMilliseconds??0;
          final value=dragTrack==track.id&&drag!=null?drag!:player.displayedPosition.toDouble();
          final pos=value.clamp(0,duration).toDouble();
          return Column(children:[
            Slider(value:pos,max:duration>0?duration.toDouble():1,
              onChanged:duration>0&&!player.busy?(v)=>setState((){drag=v;dragTrack=track.id;}):null,
              onChangeEnd:duration>0&&!player.busy?(v){setState(()=>drag=null);player.seek(Duration(milliseconds:v.round()));}:null),
            Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
              Text(clockLabel(duration==0?player.displayedPosition:pos.toInt())),
              Text(duration>0?clockLabel(duration):'—'),
            ]),
          ]);
        }),
        if(player.engine.processingState==ProcessingState.loading||player.engine.processingState==ProcessingState.buffering)
          const LinearProgressIndicator(),
        Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
          IconButton(onPressed:player.busy?null:player.toggleRepeat,icon:Icon(player.repeatOne?Icons.repeat_one:Icons.repeat),
            tooltip:'Повтор трека',color:player.repeatOne?Theme.of(context).colorScheme.primary:null),
          IconButton(onPressed:player.busy?null:player.skipToPrevious,icon:const Icon(Icons.skip_previous,size:36)),
          IconButton(onPressed:player.busy?null:player.engine.playing?player.pause:player.play,
            icon:Icon(player.engine.playing?Icons.pause_circle_filled:Icons.play_circle_fill,size:68)),
          IconButton(onPressed:player.busy?null:player.skipToNext,icon:const Icon(Icons.skip_next,size:36)),
          IconButton(onPressed:()=>widget.download([track]),icon:Icon(player.cache?.isPinned(track.id)==true?Icons.download_done:Icons.download),
            tooltip:'Скачать оригинал'),
        ]),
        Row(children:[const Icon(Icons.volume_down),Expanded(child:Slider(value:player.volume,min:0,max:1,
          onChanged:(v)=>player.setVolume(v))),const Icon(Icons.volume_up)]),
        if(player.error!=null)Text(player.error!),
        const Divider(),Text('Следующие треки',style:Theme.of(context).textTheme.titleLarge),
        if(player.preparing.isNotEmpty)Text('На сервере подготавливается: ${player.preparing.length}'),
        if(player.mixedMode)...[
          for(var i=player.index+1;i<player.mixedTracks.length;i++)mixedUpcoming(i,player.mixedTracks[i]),
        ],
        for(var i=player.index+1;i<player.tracks.length;i++)
          upcomingRow(i,player.tracks[i]),
      ]));
    });
  Future<void> onlineFeedback(AudiusTrack track)async{
    final api=player.api;
    if(api==null)return;
    final taste=AudiusTaste(api);
    try{
      final decisions=await taste.decisions([track]);
      if(!mounted)return;
      final previous=decisions[track.id];
      final status=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:ListView(
        shrinkWrap:true,children:[
          ListTile(title:Text(track.title),subtitle:Text(track.artist)),
          for(final e in AudiusTaste.labels.entries)
            ListTile(title:Text(e.value),selected:previous==e.key,
              trailing:previous==e.key?const Icon(Icons.check):null,onTap:()=>Navigator.pop(ctx,e.key)),
          if(previous!=null)ListTile(title:const Text('Снять оценку'),onTap:()=>Navigator.pop(ctx,'clear')),
        ])));
      if(status==null||!mounted||player.api!=api)return;
      await taste.save(track,status=='clear'?null:status);
      if(status=='never'||status=='interesting'||status=='later')await player.removeUpcomingAudius(track.id);
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Оценка сохранена')));
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось сохранить оценку Audius')));
    }
  }

  Widget onlinePage(AudiusTrack track)=>Scaffold(
    appBar:AppBar(title:const Text('Сейчас играет · Audius'),actions:[
      IconButton(onPressed:()=>onlineFeedback(track),tooltip:'Оценить',icon:const Icon(Icons.more_horiz)),
    ]),
    body:ListView(padding:const EdgeInsets.all(20),children:[
      AspectRatio(aspectRatio:1,child:DecoratedBox(decoration:BoxDecoration(
        gradient:const LinearGradient(colors:[Color(0xff3d285f),Color(0xff171421)]),
        borderRadius:BorderRadius.circular(24)),
        child:const Center(child:Icon(Icons.cloud_circle,size:140,color:Color(0xffc7b4ff))))),
      const SizedBox(height:20),
      Text(track.title,style:Theme.of(context).textTheme.headlineMedium),
      Text(track.artist,style:Theme.of(context).textTheme.titleMedium),
      Text(player.mixedMode?(player.mixedRadioActive?'Смешанная волна · Audius':'Смешанная подборка · Audius'):player.audiusRadioActive?'Audius · персональная онлайн-волна':'Audius · онлайн, без офлайн-файла'),
      if(player.radioLoading||player.mixedLoading)const Text('Пополняем очередь…'),
      if(player.mixedStatus!=null)Text(player.mixedStatus!),
      if(player.radioStatus!=null)Text(player.radioStatus!),
      StreamBuilder<Duration>(stream:player.engine.positionStream,builder:(context,snapshot){
        final duration=player.engine.duration?.inMilliseconds??0;
        final pos=player.displayedPosition.clamp(0,duration).toDouble();
        return Column(children:[
          Slider(value:pos,max:duration>0?duration.toDouble():1,
            onChanged:duration>0&&!player.busy?(v){}:null,
            onChangeEnd:duration>0&&!player.busy?(v)=>player.seek(Duration(milliseconds:v.round())):null),
          Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
            Text(clockLabel(duration==0?player.displayedPosition:pos.toInt())),Text(duration>0?clockLabel(duration):'—'),
          ]),
        ]);
      }),
      if(player.busy||player.engine.processingState==ProcessingState.loading||player.engine.processingState==ProcessingState.buffering)
        const LinearProgressIndicator(),
      Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
        IconButton(onPressed:player.busy?null:player.toggleRepeat,icon:Icon(player.repeatOne?Icons.repeat_one:Icons.repeat),tooltip:'Повтор трека'),
        IconButton(onPressed:player.busy?null:player.skipToPrevious,icon:const Icon(Icons.skip_previous,size:36)),
        IconButton(onPressed:player.busy?null:player.engine.playing?player.pause:player.play,icon:Icon(player.engine.playing?Icons.pause_circle_filled:Icons.play_circle_fill,size:60)),
        IconButton(onPressed:player.busy?null:player.skipToNext,icon:const Icon(Icons.skip_next,size:36)),
        IconButton(onPressed:player.busy?null:player.stop,icon:const Icon(Icons.stop),tooltip:'Остановить'),
      ]),
      Row(children:[const Icon(Icons.volume_down),Expanded(child:Slider(value:player.volume,min:0,max:1,onChanged:(v)=>player.setVolume(v))),const Icon(Icons.volume_up)]),
      if(player.error!=null)Text(player.error!),
      const Divider(),Text('Следующие треки',style:Theme.of(context).textTheme.titleLarge),
      if(player.mixedMode)...[
        for(var i=player.index+1;i<player.mixedTracks.length;i++)mixedUpcoming(i,player.mixedTracks[i]),
      ],
      for(var i=player.index+1;i<player.audiusTracks.length;i++)
        onlineUpcoming(i,player.audiusTracks[i]),
    ]),
  );

  Widget mixedUpcoming(int i,MixedEntry entry)=>ListTile(key:ValueKey(entry.key),
    leading:Icon(entry.isOnline?Icons.cloud:Icons.music_note),title:Text(entry.title),subtitle:Text(entry.artist+(entry.isOnline?' · Audius':' · Медиатека')),
    onTap:(){if(i<player.mixedTracks.length&&player.mixedTracks[i].key==entry.key)player.skipToQueueItem(i);},
    trailing:IconButton(tooltip:'Убрать из очереди',icon:const Icon(Icons.close),onPressed:()=>player.removeUpcomingMixed(entry.key)));

  Widget onlineUpcoming(int i,AudiusTrack track)=>ListTile(key:ValueKey(track.id),leading:const Icon(Icons.cloud),
    title:Text(track.title),subtitle:Text(track.artist),
    onTap:(){if(i<player.audiusTracks.length&&player.audiusTracks[i].id==track.id)player.skipToQueueItem(i);},
    trailing:IconButton(tooltip:'Убрать из очереди',icon:const Icon(Icons.close),onPressed:()=>player.removeUpcomingAudius(track.id)));

  Widget upcomingRow(int i,Track t)=>ListTile(key:ValueKey('$i:${t.id}'),
    leading:const Icon(Icons.music_note),title:Text(t.title),subtitle:Text(t.artist),
    onTap:(){if(i<player.tracks.length&&player.tracks[i].id==t.id)player.skipToQueueItem(i);},
    trailing:PopupMenuButton<String>(onSelected:(action){
      player.editUpcoming(i,t.id,action=='up'?-1:action=='down'?1:0);
    },itemBuilder:(_)=>[
      if(i>player.index+1)const PopupMenuItem(value:'up',child:Text('Выше')),
      if(i+1<player.tracks.length)const PopupMenuItem(value:'down',child:Text('Ниже')),
      const PopupMenuItem(value:'remove',child:Text('Убрать из очереди')),
    ]));

}
