import 'track_artwork.dart';
import 'lain_design.dart';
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
  String? dragOnline;
  LainPlayer get player=>widget.player;
  Widget gestureCover(List<String> urls,{required bool online})=>LainSwipeSurface(
    onLeft:(){if(!player.busy)player.skipToNext();},
    onRight:(){if(!player.busy)player.skipToPrevious();},
    child:LayoutBuilder(builder:(_,constraints){
      final size=constraints.maxWidth.clamp(48.0,360.0).toDouble();
      return Center(child:Container(decoration:BoxDecoration(
        borderRadius:BorderRadius.circular(28),
        boxShadow:const [BoxShadow(color:Color(0x60534ab5),blurRadius:28,offset:Offset(0,10))]),
        child:TrackArtwork(urls:urls,online:online,size:size,
          identity:player.audiusCurrent?.title??player.current?.title??'',api:online?null:player.api,trackId:online?null:player.current?.id)));
    }),
  );
  Widget playerHeader(String title,VoidCallback? onMore)=>Row(children:[
    GlassIconButton(tooltip:'Свернуть плеер',onPressed:()=>Navigator.maybePop(context),icon:Icons.keyboard_arrow_down_rounded),
    Expanded(child:Column(mainAxisSize:MainAxisSize.min,children:[
      Text(title,textAlign:TextAlign.center,maxLines:1,overflow:TextOverflow.ellipsis,
        style:const TextStyle(fontSize:15,fontWeight:FontWeight.w600)),
      const SizedBox(height:3),
      Text(player.mixedMode?'Смешанная волна':player.audiusMode?'Онлайн-музыка':'Медиатека',
        style:const TextStyle(color:LainDesign.muted,fontSize:12)),
    ])),
    GlassIconButton(tooltip:'Действия с треком',onPressed:onMore,icon:Icons.more_horiz_rounded),
  ]);
  Widget trackHeading(String title,String artist,VoidCallback onMore,{bool liked=false})=>Row(children:[
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height:4),
      Text(artist,maxLines:2,overflow:TextOverflow.ellipsis,
        style:Theme.of(context).textTheme.titleMedium?.copyWith(color:LainDesign.muted)),
    ])),
    GlassIconButton(tooltip:'Оценить трек',onPressed:onMore,
      icon:liked?Icons.favorite_rounded:Icons.favorite_border_rounded),
  ]);
  @override Widget build(BuildContext context)=>ValueListenableBuilder<int>(
    valueListenable:player.changes,builder:(context,_,child){
      final online=player.audiusCurrent;
      if(online!=null)return onlinePage(online);
      final track=player.current;
      return Scaffold(body:track==null?SafeArea(child:Column(children:[
        playerHeader('Сейчас играет',null),const Expanded(child:Center(child:Text('Выбери песню'))),
      ])):
      ArtworkBackdrop(urls:track.artwork,online:false,api:player.api,trackId:track.id,child:SafeArea(child:ListView(padding:const EdgeInsets.fromLTRB(20,4,20,20),children:[
        playerHeader('Сейчас играет',()=>widget.feedback(track)),
        const SizedBox(height:14),
        gestureCover(track.artwork,online:false),
        const SizedBox(height:24),
        trackHeading(track.title,track.artist,()=>widget.feedback(track),liked:track.liked),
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
              onChanged:duration>0&&!player.busy?(v)=>setState((){drag=v;dragTrack=track.id;dragOnline=null;}):null,
              onChangeEnd:duration>0&&!player.busy?(v){setState(()=>drag=null);player.seek(Duration(milliseconds:v.round()));}:null),
            Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
              Text(clockLabel(duration==0?player.displayedPosition:pos.toInt())),
              Text(duration>0?clockLabel(duration):'—'),
            ]),
          ]);
        }),
        if(player.engine.processingState==ProcessingState.loading||player.engine.processingState==ProcessingState.buffering)
          const LinearProgressIndicator(),
        Wrap(alignment:WrapAlignment.spaceEvenly,crossAxisAlignment:WrapCrossAlignment.center,children:[
          IconButton(onPressed:player.busy?null:player.toggleRepeat,icon:Icon(player.repeatOne?Icons.repeat_one:Icons.repeat),
            tooltip:'Повтор трека',color:player.repeatOne?Theme.of(context).colorScheme.primary:null),
          IconButton(tooltip:'Предыдущий трек',onPressed:player.busy?null:player.skipToPrevious,icon:const Icon(Icons.skip_previous,size:36)),
          LainTransportButton(playing:player.playbackRequested,onPressed:player.busy?null:player.playbackRequested?player.pause:player.play),
          IconButton(tooltip:'Следующий трек',onPressed:player.busy?null:player.skipToNext,icon:const Icon(Icons.skip_next,size:36)),
          IconButton(onPressed:showQueue,icon:const Icon(Icons.queue_music_rounded),tooltip:'Следующие треки'),
        ]),
        const SizedBox(height:22),
        auxiliaryDock(download:()=>widget.download([track])),
        if(player.error!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(player.error!)),
      ]))));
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
    body:ArtworkBackdrop(urls:track.artwork,online:true,child:SafeArea(child:ListView(padding:const EdgeInsets.fromLTRB(20,4,20,20),children:[
      playerHeader('Сейчас играет · Audius',()=>onlineFeedback(track)),
      const SizedBox(height:14),
      gestureCover(track.artwork,online:true),
      const SizedBox(height:24),
      trackHeading(track.title,track.artist,()=>onlineFeedback(track)),
      Text(player.mixedMode?(player.mixedRadioActive?'Смешанная волна · Audius':'Смешанная подборка · Audius'):player.audiusRadioActive?'Audius · персональная онлайн-волна':'Audius · онлайн, без офлайн-файла'),
      if(player.radioLoading||player.mixedLoading)const Text('Пополняем очередь…'),
      if(player.mixedStatus!=null)Text(player.mixedStatus!),
      if(player.radioStatus!=null)Text(player.radioStatus!),
      StreamBuilder<Duration>(stream:player.engine.positionStream,builder:(context,snapshot){
        final duration=player.engine.duration?.inMilliseconds??0;
        final value=dragOnline==track.id&&drag!=null?drag!:player.displayedPosition.toDouble();
        final pos=value.clamp(0,duration).toDouble();
        return Column(children:[
          Slider(value:pos,max:duration>0?duration.toDouble():1,
            onChanged:duration>0&&!player.busy?(v)=>setState((){drag=v;dragOnline=track.id;dragTrack=null;}):null,
            onChangeEnd:duration>0&&!player.busy?(v){setState(()=>drag=null);player.seek(Duration(milliseconds:v.round()));}:null),
          Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
            Text(clockLabel(duration==0?player.displayedPosition:pos.toInt())),Text(duration>0?clockLabel(duration):'—'),
          ]),
        ]);
      }),
      if(player.busy||player.engine.processingState==ProcessingState.loading||player.engine.processingState==ProcessingState.buffering)
        const LinearProgressIndicator(),
      Wrap(alignment:WrapAlignment.spaceEvenly,crossAxisAlignment:WrapCrossAlignment.center,children:[
        IconButton(onPressed:player.busy?null:player.toggleRepeat,icon:Icon(player.repeatOne?Icons.repeat_one:Icons.repeat),tooltip:'Повтор трека',color:player.repeatOne?LainDesign.violet:null),
        IconButton(tooltip:'Предыдущий трек',onPressed:player.busy?null:player.skipToPrevious,icon:const Icon(Icons.skip_previous,size:36)),
        LainTransportButton(playing:player.playbackRequested,onPressed:player.busy?null:player.playbackRequested?player.pause:player.play),
        IconButton(tooltip:'Следующий трек',onPressed:player.busy?null:player.skipToNext,icon:const Icon(Icons.skip_next,size:36)),
        IconButton(onPressed:showQueue,icon:const Icon(Icons.queue_music_rounded),tooltip:'Следующие треки'),
      ]),
      const SizedBox(height:22),
      auxiliaryDock(),
      if(player.error!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(player.error!)),
    ]))),
  );

  Widget auxiliaryDock({VoidCallback? download})=>FrostedDock(child:Padding(
    padding:const EdgeInsets.symmetric(vertical:6,horizontal:12),
    child:Row(mainAxisAlignment:MainAxisAlignment.spaceAround,children:[
      IconButton(tooltip:'Громкость',onPressed:showVolume,icon:const Icon(Icons.tune_rounded)),
      IconButton(tooltip:'Очередь',onPressed:showQueue,icon:const Icon(Icons.queue_music_rounded)),
      if(download!=null)IconButton(tooltip:'Скачать оригинал',onPressed:download,icon:const Icon(Icons.download_rounded))
      else IconButton(tooltip:'Остановить',onPressed:player.busy?null:player.stop,icon:const Icon(Icons.stop_circle_outlined)),
    ])));
  Future<void> showVolume()async{
    await showModalBottomSheet<void>(context:context,builder:(ctx)=>SafeArea(child:ValueListenableBuilder<int>(
      valueListenable:player.changes,builder:(_,__,___)=>Padding(padding:const EdgeInsets.fromLTRB(18,6,18,18),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          Text('Громкость',style:Theme.of(ctx).textTheme.titleLarge),
          Row(children:[const Icon(Icons.volume_down_rounded),Expanded(child:Slider(
            value:player.volume,onChanged:player.setVolume)),const Icon(Icons.volume_up_rounded)]),
        ])))));
  }
  Future<void> showQueue()async{
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(ctx)=>SafeArea(
      child:FractionallySizedBox(heightFactor:.78,child:ValueListenableBuilder<int>(
        valueListenable:player.changes,builder:(_,__,___)=>Column(children:[
          Padding(padding:const EdgeInsets.all(14),child:Text('Следующие треки',style:Theme.of(ctx).textTheme.titleLarge)),
          Expanded(child:ListView(padding:const EdgeInsets.symmetric(horizontal:12),children:[
            if(player.preparing.isNotEmpty)Text('На сервере подготавливается: ${player.preparing.length}'),
            if(player.mixedMode)...[
              for(var i=player.index+1;i<player.mixedTracks.length;i++)mixedUpcoming(i,player.mixedTracks[i]),
            ]else if(player.audiusMode)...[
              for(var i=player.index+1;i<player.audiusTracks.length;i++)onlineUpcoming(i,player.audiusTracks[i]),
            ]else...[
              for(var i=player.index+1;i<player.tracks.length;i++)upcomingRow(i,player.tracks[i]),
            ],
            if(player.index+1>=(player.mixedMode?player.mixedTracks.length:player.audiusMode?player.audiusTracks.length:player.tracks.length))
              const Padding(padding:EdgeInsets.all(18),child:Text('Пока нет следующих треков')),
          ])),
        ])))));
  }

  Widget mixedUpcoming(int i,MixedEntry entry)=>ListTile(key:ValueKey(entry.key),
    leading:TrackArtwork(urls:entry.online?.thumbnail??entry.local?.artwork??const [],online:entry.isOnline,size:44),title:Text(entry.title),subtitle:Text(entry.artist+(entry.isOnline?' · Audius':' · Медиатека')),
    onTap:(){if(i<player.mixedTracks.length&&player.mixedTracks[i].key==entry.key)player.skipToQueueItem(i);},
    trailing:IconButton(tooltip:'Убрать из очереди',icon:const Icon(Icons.close),onPressed:()=>player.removeUpcomingMixed(entry.key)));

  Widget onlineUpcoming(int i,AudiusTrack track)=>ListTile(key:ValueKey(track.id),leading:TrackArtwork(urls:track.thumbnail,online:true,size:44),
    title:Text(track.title),subtitle:Text(track.artist),
    onTap:(){if(i<player.audiusTracks.length&&player.audiusTracks[i].id==track.id)player.skipToQueueItem(i);},
    trailing:IconButton(tooltip:'Убрать из очереди',icon:const Icon(Icons.close),onPressed:()=>player.removeUpcomingAudius(track.id)));

  Widget upcomingRow(int i,Track t)=>ListTile(key:ValueKey('$i:${t.id}'),
    leading:TrackArtwork(urls:t.artwork,online:false,size:44,api:player.api,trackId:t.id,identity:t.title+t.artist),title:Text(t.title),subtitle:Text(t.artist),
    onTap:(){if(i<player.tracks.length&&player.tracks[i].id==t.id)player.skipToQueueItem(i);},
    trailing:PopupMenuButton<String>(onSelected:(action){
      player.editUpcoming(i,t.id,action=='up'?-1:action=='down'?1:0);
    },itemBuilder:(_)=>[
      if(i>player.index+1)const PopupMenuItem(value:'up',child:Text('Выше')),
      if(i+1<player.tracks.length)const PopupMenuItem(value:'down',child:Text('Ниже')),
      const PopupMenuItem(value:'remove',child:Text('Убрать из очереди')),
    ]));

}
