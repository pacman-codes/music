import 'unified_reactions_page.dart';
import 'lain_design.dart';
import 'dart:io';
import 'android_updates.dart';
import 'neural_taste_page.dart';
import 'track_artwork.dart';
import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'api.dart';
import 'cache.dart';
import 'player.dart';
import 'catalog.dart';
import 'audius_page.dart';
import 'offline_page.dart';
import 'now_playing.dart';
import 'audio_insight.dart';
import 'equalizer.dart';
import 'device_sync.dart';
import 'listening_summary.dart';
import 'package:flutter/foundation.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var enableEq=false;
  if(!kIsWeb&&defaultTargetPlatform==TargetPlatform.android){
    try{enableEq=await Sessions.storage.read(key:androidEqBootKey)=='true';}catch(_){}
  }
  final player=LainPlayer(enableAndroidEq:enableEq);
  await AudioService.init(builder:()=>player,config:const AudioServiceConfig(
    androidNotificationChannelId:'ink.soodoo.lain.playback',
    androidNotificationChannelName:'LAIN · Музыка',
    // audio_service requires ongoing=false when stopForegroundOnPause=false.
    androidNotificationOngoing:false,
    // Keep the media service available across pauses on Android 12+.
    androidStopForegroundOnPause:false,
  ));
  final audio=await AudioSession.instance;
  await audio.configure(const AudioSessionConfiguration.music());
  runApp(LainApp(player:player));
}

class LainApp extends StatefulWidget {
  final LainPlayer player;
  const LainApp({super.key,required this.player});
  @override State<LainApp> createState()=>_LainAppState();
}

class _LainAppState extends State<LainApp> {
  LainApi? api;
  bool loading=true;
  String? error;
  final server=TextEditingController(text:'https://music.soodoo.ink');
  final code=TextEditingController();
  final label=TextEditingController(text:'Мой телефон');
  @override void initState(){super.initState();unawaited(restore());}
  Future<void> connect(LainApi client) async{
    final cache=await AudioCache.create(client);
    await widget.player.attach(client,cache);
    if(!mounted)return;
    setState(()=>api=client);
  }
  Future<void> restore() async{
    try{final saved=await Sessions.restore();if(saved!=null)await connect(saved);}
    catch(_){if(mounted)setState(()=>error='Не удалось восстановить сессию. Подключись заново.');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> pair() async{
    setState((){loading=true;error=null;});
    try{
      final client=await LainApi.pair(server.text,code.text,label.text);
      await Sessions.save(client);
      await connect(client);
      code.clear();
    }catch(e){if(mounted)setState(()=>error=e is FormatException||e is ApiError?e.toString():'Не удалось подключиться');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> logout() async{
    final client=api;
    setState(()=>loading=true);
    try{
      await widget.player.disconnect();
      try{await client?.request('DELETE','/v1/session');}catch(_){}
      await Sessions.clear();
    }finally{
      client?.client.close();
      if(mounted)setState((){api=null;loading=false;});
    }
  }
  @override void dispose(){server.dispose();code.dispose();label.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>MaterialApp(
    title:'LAIN',debugShowCheckedModeBanner:false,
    theme:LainDesign.theme(),
    home:loading?const Scaffold(body:Center(child:CircularProgressIndicator())):
      api!=null?Home(api:api!,player:widget.player,onLogout:logout):
      Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(
        padding:const EdgeInsets.all(28),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('L A I N',style:TextStyle(fontSize:40,letterSpacing:8)),
          const SizedBox(height:12),const Text('Твоя музыка. Твой сервер.'),
          const SizedBox(height:28),
          TextField(controller:server,keyboardType:TextInputType.url,autocorrect:false,
            decoration:const InputDecoration(labelText:'HTTPS-адрес сервера')),
          TextField(controller:label,decoration:const InputDecoration(labelText:'Название устройства')),
          TextField(controller:code,obscureText:true,autocorrect:false,
            decoration:const InputDecoration(labelText:'Одноразовый ключ привязки')),
          const SizedBox(height:20),
          if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
          FilledButton(onPressed:pair,child:const Text('Подключить')),
          const SizedBox(height:8),const Text('Ключ создаётся на сервере и действует 10 минут.'),
        ]),
      )))),
  );
}

class Home extends StatefulWidget{
  final LainApi api;
  final LainPlayer player;
  final Future<void> Function() onLogout;
  const Home({super.key,required this.api,required this.player,required this.onLogout});
  @override State<Home> createState()=>_HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver{
  final updateGate=UpdateCheckGate();
  AndroidUpdateCheck? pendingUpdate;
  int? dismissedUpdate;
  bool updatePageOpen=false;
  Future<void> checkUpdateInForeground()async{
    if(!Platform.isAndroid||updatePageOpen)return;
    final result=await updateGate.run(()=>checkAndroidUpdate(api));
    if(mounted&&result!=null)setState(()=>pendingUpdate=result.release==null?null:result);
  }
  Future<void> showUpdates()async{
    if(updatePageOpen)return;
    updatePageOpen=true;
    try{await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>AndroidUpdatePage(api:api)));}
    finally{updatePageOpen=false;}
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed)unawaited(checkUpdateInForeground());
  }
  int tab=0;
  final search=TextEditingController();
  List<Track> library=[];
  List<dynamic> playlists=[],history=[];
  int? before;
  int? playlistId;
  String? playlistName;
  List<Track> playlistTracks=[];
  int playlistPage=0,playlistPages=1;
  bool loading=false;
  String? error;
  String mode='balanced';
  Map<String,dynamic>? settings,taste;
  List<dynamic> smart=[];
  int _request=0;
  LainApi get api=>widget.api;
  LainPlayer get player=>widget.player;
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);unawaited(loadLibrary());unawaited(checkUpdateInForeground());}
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);search.dispose();super.dispose();}
  Future<void> run(Future<void> Function() fn) async{
    if(loading)return;
    final id=++_request;
    setState((){loading=true;error=null;});
    try{await fn();}catch(e){if(mounted&&id==_request)setState(()=>error=e is ApiError?e.toString():'Не удалось загрузить данные');}
    finally{if(mounted&&id==_request)setState(()=>loading=false);}
  }
  Future<void> loadLibrary({bool more=false})=>run(()async{
    final data=await api.library(query:search.text.trim(),before:more?before:null);
    if(!mounted)return;
    setState((){library=more?[...library,...api.rows(data['results'])]:api.rows(data['results']);before=data['next_before'] as int?;});
  });
  Future<void> loadPlaylists()=>run(()async{
    final rows=await api.playlists();
    final auto=await api.request('GET','/v1/smart-playlists') as Map;
    if(mounted)setState((){playlists=rows;smart=auto['results'] as List;});
  });
  Future<void> openPlaylist(int id,String name,int page)=>run(()async{
    final data=await api.playlist(id,page);
    if(!mounted)return;
    setState((){playlistId=id;playlistName=name;playlistTracks=api.rows(data['results']);
      playlistPage=data['page'] as int;playlistPages=data['pages'] as int;});
  });
  Future<void> loadProfile()=>run(()async{
    final values=await api.settings();
    final rows=await api.history();
    final profile=await api.request('GET','/v1/taste/profile') as Map;
    if(mounted)setState((){settings=values;history=rows;taste=Map<String,dynamic>.from(profile);});
  });
  void chooseTab(int index){
    setState(()=>tab=index);
    if(index==1&&library.isEmpty)unawaited(loadLibrary());
    if(index==2)unawaited(loadPlaylists());
    if(index==4)unawaited(loadProfile());
  }
  void message(String text){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));}
  Future<void> feedback(Track t) async{
    final action=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:ListView(
      shrinkWrap:true,padding:const EdgeInsets.all(16),children:[
        Text(t.title,style:Theme.of(ctx).textTheme.titleLarge),
        Text(t.artist),const SizedBox(height:8),
        for(final e in const {'add':'Добавлю','maybe':'Может добавлю','never':'Никогда','later':'Не сейчас','interesting':'Интересно, но не слушать'}.entries)
          ListTile(title:Text(e.value),onTap:()=>Navigator.pop(ctx,e.key)),
        ListTile(leading:const Icon(Icons.playlist_add),title:const Text('В плейлист'),onTap:()=>Navigator.pop(ctx,'playlist')),
        if(t.playable)ListTile(leading:const Icon(Icons.graphic_eq),title:const Text('Анализ и похожие по звучанию'),onTap:()=>Navigator.pop(ctx,'insight')),
        if(t.playable)ListTile(leading:const Icon(Icons.download),title:const Text('Скачать офлайн'),onTap:()=>Navigator.pop(ctx,'download')),
        if(t.playable)ListTile(leading:const Icon(Icons.queue_music),title:const Text('Следующим'),onTap:()=>Navigator.pop(ctx,'next')),
        if(tab==2&&playlistId!=null)ListTile(leading:const Icon(Icons.remove_circle_outline),title:const Text('Убрать из плейлиста'),onTap:()=>Navigator.pop(ctx,'remove')),
        if(tab==2&&playlistId!=null&&isCustomPlaylist)...[
          ListTile(title:const Text('Выше'),onTap:()=>Navigator.pop(ctx,'up')),
          ListTile(title:const Text('Ниже'),onTap:()=>Navigator.pop(ctx,'down')),
        ],
        const Divider(),const Text('Оценка 1–10'),
        Wrap(children:[for(var n=1;n<=10;n++)TextButton(onPressed:()=>Navigator.pop(ctx,'rate:$n'),child:Text('$n'))]),
      ],
    )));
    if(action==null||!mounted)return;
    try{
      if(action=='insight'){
        await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>AudioInsightPage(api:api,player:player,track:t)));return;
      }
      if(action=='download'){await downloadTracks([t]);return;}
      if(action=='playlist'){await addToPlaylist(t);return;}
      if(action=='next'){await player.enqueueNext(t);return;}
      if(action=='remove'){await api.request('DELETE','/v1/playlists/$playlistId/tracks/${t.id}');}
      else if(action=='up'||action=='down'){await api.request('PUT','/v1/playlists/$playlistId/tracks/${t.id}/position',body:{'delta':action=='up'?-1:1});}
      else if(action.startsWith('rate:')){await api.rate(t.id,int.parse(action.substring(5)));}
      else{await api.react(t.id,action);}
      message('Сохранено');
      if(tab==1){await loadLibrary();}else if(tab==2&&playlistId!=null){await openPlaylist(playlistId!,playlistName!,playlistPage);}
    }catch(e){message(e.toString());}
  }
  Future<void> prepare(Track t)async{
    try{
      final states=await api.prefetch([t.id]);
      if(states.isEmpty)return;
      final state=states.first['state'];
      message(switch(state){'ready'=>'Аудио готово. Обнови список.','queued'||'running'=>'Сервер готовит аудио.','failed'=>'Источник не удалось загрузить.','busy'=>'Очередь загрузки заполнена.',_=>'Нет одобренного источника.'});
    }catch(e){message(e.toString());}
  }
  Widget trackRow(Track t,List<Track> rows){
    final ready=rows.where((x)=>x.playable).toList();
    return ListTile(
      leading:TrackArtwork(urls:t.artwork,online:false,size:48,identity:t.title+t.artist,api:api,trackId:t.id),
      title:Text(t.title,maxLines:1,overflow:TextOverflow.ellipsis),
      subtitle:Text('${t.artist}${t.rating!=null?' · ${t.rating}/10':''}${t.playable?'':' · нет аудио'}',maxLines:1,overflow:TextOverflow.ellipsis),
      onTap:t.playable?()=>player.start(ready,initial:ready.indexWhere((x)=>x.id==t.id)):()=>prepare(t),
      trailing:IconButton(icon:Icon(t.liked?Icons.favorite:Icons.more_horiz),onPressed:()=>feedback(t)),
    );
  }
  Future<void> downloadTracks(List<Track> rows)async{
    final ready=rows.where((t)=>t.playable).toList();
    if(ready.isEmpty){message('Нет готового аудио');return;}
    if(!mounted)return;
    await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>DownloadPage(player:player,tracks:ready)));
  }
  Future<void> confirmLogout()async{
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Отключить устройство?'),
      content:const Text('Локальные скачанные файлы, очередь и ещё не синхронизированная история будут удалены с этого устройства. Музыка и коллекция на сервере останутся.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Отмена')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Отключить'))]));
    if(confirmed==true&&mounted)await widget.onLogout();
  }
  Future<void> showOffline()async{
    await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>OfflinePage(player:player)));
  }
  Future<void> showStorage()async{
    if(player.cache==null)return;
    await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>StoragePage(player:player)));
  }
  bool _playerPageOpen=false;
  Future<void> showNowPlaying()async{
    if(!mounted||!player.hasCurrent||_playerPageOpen)return;
    _playerPageOpen=true;
    try{
      await Navigator.push<void>(context,lainPlayerRoute(context,
        NowPlayingPage(player:player,feedback:feedback,download:downloadTracks)));
    }finally{_playerPageOpen=false;}
  }
  Future<void> downloadPlaylist()async{
    final id=playlistId;
    if(id==null)return;
    try{
      final data=await api.request('GET','/v1/playlists/$id/queue') as Map;
      if(mounted)await downloadTracks(api.rows(data['results']));
    }catch(e){message(e.toString());}
  }
  Future<void> showWaveModes()async{
    final selected=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(
      child:Padding(padding:const EdgeInsets.fromLTRB(18,6,18,18),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('Настройка волны',style:Theme.of(ctx).textTheme.titleLarge),
        const SizedBox(height:10),
        for(final e in const {'balanced':'Баланс','discover':'Открытия','favorites':'Избранное'}.entries)
          ListTile(title:Text(e.value),leading:Icon(mode==e.key?Icons.radio_button_checked:Icons.radio_button_off),
            onTap:()=>Navigator.pop(ctx,e.key)),
      ]))));
    if(selected!=null&&mounted)setState(()=>mode=selected);
  }
  Widget home()=>ListView(padding:const EdgeInsets.fromLTRB(18,8,18,16),children:[
    const Text('ТВОЯ МУЗЫКА  /  LAIN',style:TextStyle(fontSize:11,fontWeight:FontWeight.w700,
      letterSpacing:2.2,color:Color(0xfff4eaff))),
    const SizedBox(height:12),
    Row(children:[
      Expanded(child:InkWell(borderRadius:BorderRadius.circular(16),onTap:()=>chooseTab(3),
        child:GlassPanel(padding:const EdgeInsets.symmetric(horizontal:12,vertical:11),child:Row(children:[
          const Icon(Icons.search_rounded,size:20),const SizedBox(width:9),
          const Expanded(child:Text('Треки, альбомы, исполнители',maxLines:1,overflow:TextOverflow.ellipsis,
            style:TextStyle(color:LainDesign.muted,fontSize:13))),
        ])))),
      const SizedBox(width:8),
      GlassIconButton(icon:Icons.tune_rounded,tooltip:'Настроить волну',onPressed:showWaveModes),
    ]),
    const SizedBox(height:12),
    Container(decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),
      border:Border.all(color:const Color(0x88f3e7ff)),
      boxShadow:const [BoxShadow(color:Color(0x30323880),blurRadius:18,offset:Offset(0,8))]),
      child:ClipRRect(borderRadius:BorderRadius.circular(23),child:Stack(children:[
        Positioned.fill(child:RepaintBoundary(child:library.isEmpty
          ?const CustomPaint(painter:WaveLandscape())
          :LayoutBuilder(builder:(context,constraints){
            final side=constraints.maxWidth;
            final track=library.first;
            return ClipRect(child:FittedBox(fit:BoxFit.cover,child:SizedBox.square(
              dimension:side,child:TrackArtwork(urls:track.artwork,online:false,size:side,
                identity:track.title+track.artist,api:api,trackId:track.id))));
          }))),
        const Positioned.fill(child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
          gradient:LinearGradient(begin:Alignment.centerLeft,end:Alignment.centerRight,
            colors:[Color(0xd91b1735),Color(0x771b1735),Color(0x101b1735)],
            stops:[0,.55,1]))))),
        Padding(padding:const EdgeInsets.fromLTRB(17,15,12,15),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Твоя подборка',style:TextStyle(fontSize:12,color:Colors.white70)),
          const SizedBox(height:7),
          const Text('Моя\nволна',style:TextStyle(fontSize:34,height:1.04,fontWeight:FontWeight.w800,letterSpacing:-1)),
          const SizedBox(height:8),
          Text(switch(mode){'discover'=>'Новые открытия','favorites'=>'Любимые треки',_=>'Твой музыкальный баланс'},
            style:const TextStyle(fontSize:11,color:Colors.white70)),
          const SizedBox(height:9),
          Row(mainAxisSize:MainAxisSize.min,children:[
            IconButton.filled(tooltip:'Слушать волну',onPressed:player.busy?null:()=>player.startWave(mode),
              style:IconButton.styleFrom(backgroundColor:const Color(0x70e2c5ff),foregroundColor:Colors.white,
                minimumSize:const Size(46,46)),icon:const Icon(Icons.play_arrow_rounded,size:29)),
            const SizedBox(width:8),const Text('Слушать',style:TextStyle(fontSize:13,fontWeight:FontWeight.w600)),
          ]),
        ])),
      ]))),
    const SizedBox(height:15),
    Text('Категории',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontSize:17)),
    const SizedBox(height:10),
    Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      MusicShortcut(icon:Icons.headphones_rounded,label:'Audius',tint:const Color(0xffbfa2ff),
        onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>AudiusPage(localPlayer:player)))),
      MusicShortcut(icon:Icons.download_rounded,label:'Офлайн',tint:const Color(0xff74c8ed),onTap:showOffline),
      MusicShortcut(icon:Icons.library_music_rounded,label:'Коллекция',tint:const Color(0xfff0a1d0),onTap:()=>chooseTab(1)),
      MusicShortcut(icon:Icons.queue_music_rounded,label:'Плейлисты',tint:const Color(0xff9cb7fd),onTap:()=>chooseTab(2)),
    ]),
    const SizedBox(height:10),
    if(library.isNotEmpty)...[
      Row(children:[Expanded(child:Text('Из коллекции',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontSize:17))),
        TextButton(onPressed:()=>chooseTab(1),child:const Text('Все'))]),
      for(final track in library.take(3)) Padding(padding:const EdgeInsets.only(bottom:4),
        child:ListTile(
          dense:true,minLeadingWidth:48,horizontalTitleGap:11,
          leading:TrackArtwork(urls:track.artwork,online:false,size:44,identity:track.title+track.artist,api:api,trackId:track.id),
          title:Text(track.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600)),
          subtitle:Text(track.artist,maxLines:1,overflow:TextOverflow.ellipsis),
          trailing:Icon(track.playable?Icons.play_circle_outline_rounded:Icons.cloud_download_outlined),
          onTap:track.playable?(){
            final ready=library.where((x)=>x.playable).toList();
            player.start(ready,initial:ready.indexWhere((x)=>x.id==track.id));
          }:()=>prepare(track))),
      const SizedBox(height:12),
    ],
    if(player.preparing.isNotEmpty)ListTile(leading:const Icon(Icons.cloud_download),title:Text('Сервер готовит: ${player.preparing.length}')),
    Text('Очередь',style:Theme.of(context).textTheme.titleLarge),
    if(player.tracks.isEmpty&&!player.audiusMode&&!player.mixedMode)const ListTile(title:Text('Пока пусто')),
    if(player.mixedMode)ListTile(leading:const Icon(Icons.shuffle),title:Text(player.mixedRadioActive?'Смешанная волна':'Смешанная подборка'),subtitle:Text('${player.mixedTracks.where((e)=>e.isOnline).length} онлайн · ${player.mixedTracks.where((e)=>!e.isOnline).length} из медиатеки')),
    if(player.mixedLoading)const ListTile(title:Text('Пополняем смешанную волну…')),
    if(player.mixedStatus!=null)ListTile(title:Text(player.mixedStatus!)),
    for(var i=0;i<player.mixedTracks.length;i++)
      ListTile(selected:i==player.index,leading:Icon(i==player.index?Icons.equalizer:player.mixedTracks[i].isOnline?Icons.cloud:Icons.music_note),title:Text(player.mixedTracks[i].title),subtitle:Text(player.mixedTracks[i].artist+(player.mixedTracks[i].isOnline?' · Audius':' · Медиатека')),onTap:()=>player.skipToQueueItem(i)),
    if(player.audiusMode)ListTile(leading:const Icon(Icons.cloud),title:Text(player.audiusRadioActive?'Персональная онлайн-волна':'Онлайн-очередь Audius'),
      subtitle:player.radioLoading?const Text('Пополняем очередь…'):player.radioStatus!=null?Text(player.radioStatus!):null),
    for(var i=0;i<player.audiusTracks.length;i++)
      ListTile(selected:i==player.index,leading:Icon(i==player.index?Icons.equalizer:Icons.cloud),title:Text(player.audiusTracks[i].title),subtitle:Text(player.audiusTracks[i].artist),onTap:()=>player.skipToQueueItem(i)),
    for(var i=0;i<player.tracks.length;i++)
      ListTile(selected:i==player.index,leading:Icon(i==player.index?Icons.equalizer:Icons.music_note),title:Text(player.tracks[i].title),
        subtitle:Text(player.tracks[i].artist),onTap:()=>player.skipToQueueItem(i),trailing:IconButton(icon:const Icon(Icons.more_horiz),onPressed:()=>feedback(player.tracks[i]))),
  ]);
  Widget collection()=>Column(children:[
    Padding(padding:const EdgeInsets.fromLTRB(18,8,18,0),child:Align(alignment:Alignment.centerLeft,child:Text('Твоя коллекция',style:Theme.of(context).textTheme.headlineMedium))),
    Padding(padding:const EdgeInsets.all(12),child:TextField(controller:search,textInputAction:TextInputAction.search,onSubmitted:(_)=>loadLibrary(),
      decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'Песня или исполнитель',suffixIcon:IconButton(icon:const Icon(Icons.arrow_forward),onPressed:()=>loadLibrary())))),
    Expanded(child:RefreshIndicator(onRefresh:loadLibrary,child:ListView(padding:const EdgeInsets.symmetric(horizontal:8),physics:const AlwaysScrollableScrollPhysics(),children:[
      for(final t in library)trackRow(t,library),
      if(library.isEmpty)const ListTile(title:Text('Нет треков')),
      if(before!=null)TextButton(onPressed:loading?null:()=>loadLibrary(more:true),child:const Text('Ещё')),
    ]))),
  ]);
  bool get isCustomPlaylist=>playlists.any((p)=>p['id']==playlistId&&p['kind']=='custom');
  Future<String?> askName(String title,{String initial=''})async{
    final field=TextEditingController(text:initial);
    try{return await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(title),content:TextField(controller:field,maxLength:80,autofocus:true),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,field.text.trim()),child:const Text('Сохранить'))]));
    }finally{field.dispose();}
  }
  Future<void> createPlaylist()async{
    final name=await askName('Новый плейлист');
    if(name==null||name.isEmpty||!mounted)return;
    try{await api.request('POST','/v1/playlists',body:{'name':name});await loadPlaylists();}
    catch(e){message(e.toString());}
  }
  Future<void> renamePlaylist()async{
    final id=playlistId;
    if(id==null)return;
    final name=await askName('Переименовать',initial:playlistName??'');
    if(name==null||name.isEmpty||!mounted)return;
    try{await api.request('PUT','/v1/playlists/$id',body:{'name':name});
      await loadPlaylists();await openPlaylist(id,name,playlistPage);
    }catch(e){message(e.toString());}
  }
  Future<void> deletePlaylist()async{
    final id=playlistId;
    if(id==null)return;
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Удалить плейлист?'),content:Text(playlistName??''),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Отмена')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Удалить'))]));
    if(confirmed!=true||!mounted)return;
    try{await api.request('DELETE','/v1/playlists/$id');if(mounted)setState(()=>playlistId=null);await loadPlaylists();}
    catch(e){message(e.toString());}
  }
  Future<void> addToPlaylist(Track t)async{
    try{
      final rows=await api.playlists();
      if(!mounted)return;
      final id=await showModalBottomSheet<int>(context:context,builder:(ctx)=>SafeArea(child:ListView(
        shrinkWrap:true,children:[
          for(final p in rows)ListTile(title:Text(p['name'] as String),onTap:()=>Navigator.pop(ctx,p['id'] as int)),
        ])));
      if(id==null)return;
      await api.request('POST','/v1/playlists/$id/tracks',body:{'track_id':t.id});
      message('Добавлено в плейлист');
      if(tab==2&&playlistId!=null)await openPlaylist(playlistId!,playlistName!,playlistPage);
    }catch(e){message(e.toString());}
  }
  Future<void> playFullPlaylist({bool shuffle=false,int? from,int? idOverride})async{
    final id=idOverride??playlistId;
    if(id==null)return;
    try{
      final data=await api.request('GET','/v1/playlists/$id/queue') as Map;
      final rows=api.rows(data['results']).where((t)=>t.playable).toList();
      if(rows.isEmpty){message('Нет готового аудио');return;}
      if(shuffle)rows.shuffle();
      final initial=from==null?0:rows.indexWhere((t)=>t.id==from);
      await player.start(rows,initial:initial<0?0:initial);
    }catch(e){message(e.toString());}
  }
  Future<void> openSmart(Map row)async{
    try{
      final data=await api.request('GET','/v1/smart-playlists/${row['key']}') as Map;
      final rows=api.rows(data['results']);
      if(!mounted)return;
      await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>Scaffold(
        appBar:AppBar(title:Text(data['title'] as String)),
        body:ListView(children:[
          Padding(padding:const EdgeInsets.all(12),child:Text(data['description'] as String)),
          if(data['truncated']==true)const Text('Первые 1000 записей'),
          FilledButton(onPressed:rows.any((t)=>t.playable)?()=>player.start(rows):null,child:const Text('Слушать доступные')),
          for(final t in rows)trackRow(t,rows),
        ]),
      )));
    }catch(e){message(e.toString());}
  }
  Widget playlistsPage()=>ListView(padding:const EdgeInsets.all(16),children:[
    if(playlistId==null)...[
      Row(children:[
        Expanded(child:Text('Моя медиатека',style:Theme.of(context).textTheme.headlineMedium)),
        IconButton.filledTonal(tooltip:'Создать плейлист',onPressed:createPlaylist,icon:const Icon(Icons.add_rounded)),
      ]),
      const SizedBox(height:8),
      const Text('Плейлисты и сохранённая музыка',style:TextStyle(color:LainDesign.muted)),
      const SizedBox(height:18),
      CollectionTile(title:'Создать плейлист',subtitle:'Собери свою коллекцию',
        icon:Icons.add_rounded,tint:const Color(0xff777ac7),onTap:createPlaylist),
      CollectionTile(title:'Скачанная музыка',subtitle:'${player.cache?.downloads.length??0} треков',
        icon:Icons.download_rounded,tint:const Color(0xff4c94bc),onTap:showOffline),
      CollectionTile(title:'Мои оценки',subtitle:'Медиатека, MusicBrainz и Audius',
        icon:Icons.favorite_rounded,tint:const Color(0xffba628f),
        onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>UnifiedReactionsPage(player:player)))),
      const SizedBox(height:14),
      Text('Твои плейлисты',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      for(final row in playlists)CollectionTile(title:row['name'] as String,
        subtitle:'${row['count']} треков',icon:Icons.queue_music_rounded,
        tint:const Color(0xff8270c4),onTap:()=>openPlaylist(row['id'] as int,row['name'] as String,0),
        onPlay:player.busy?null:()=>playFullPlaylist(idOverride:row['id'] as int)),
      if(playlists.isEmpty)const ListTile(title:Text('Нет плейлистов')),
      const SizedBox(height:14),
      Text('Умные плейлисты',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      for(final row in smart)CollectionTile(title:row['title'] as String,
        subtitle:'${row['available_count']} готовых / ${row['count']}',
        icon:Icons.auto_awesome_rounded,tint:const Color(0xff597cbb),
        onTap:()=>openSmart(Map<String,dynamic>.from(row as Map))),
    ]else...[
      ListTile(leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:()=>setState(()=>playlistId=null)),title:Text(playlistName??'')),
      Wrap(alignment:WrapAlignment.center,spacing:8,children:[
        FilledButton.icon(onPressed:()=>playFullPlaylist(),icon:const Icon(Icons.play_arrow),label:const Text('Весь плейлист')),
        OutlinedButton.icon(onPressed:()=>playFullPlaylist(shuffle:true),icon:const Icon(Icons.shuffle),label:const Text('Перемешать')),
        OutlinedButton.icon(onPressed:downloadPlaylist,icon:const Icon(Icons.download),label:const Text('Скачать доступные')),
        if(isCustomPlaylist)...[TextButton(onPressed:renamePlaylist,child:const Text('Переименовать')),TextButton(onPressed:deletePlaylist,child:const Text('Удалить'))],
      ]),
      for(final t in playlistTracks)ListTile(leading:TrackArtwork(urls:t.artwork,online:false,size:48,identity:t.title+t.artist,api:api,trackId:t.id),title:Text(t.title),subtitle:Text(t.artist),onTap:t.playable?()=>playFullPlaylist(from:t.id):()=>prepare(t),trailing:IconButton(icon:const Icon(Icons.more_horiz),onPressed:()=>feedback(t))),
      Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        IconButton(onPressed:playlistPage>0?()=>openPlaylist(playlistId!,playlistName!,playlistPage-1):null,icon:const Icon(Icons.chevron_left)),
        Text('${playlistPage+1} / $playlistPages'),
        IconButton(onPressed:playlistPage+1<playlistPages?()=>openPlaylist(playlistId!,playlistName!,playlistPage+1):null,icon:const Icon(Icons.chevron_right)),
      ]),
    ],
  ]);
  Widget profile()=>ListView(padding:const EdgeInsets.all(16),children:[
    GlassPanel(child:Column(children:[
      Container(width:76,height:76,decoration:BoxDecoration(
        borderRadius:BorderRadius.circular(24),
        gradient:const LinearGradient(colors:[Color(0xffa99bea),Color(0xff6577bf)])),
        child:const Icon(Icons.person_rounded,size:42,color:Colors.white)),
      const SizedBox(height:12),
      Text('Твой музыкальный профиль',textAlign:TextAlign.center,
        style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:4),
      const Text('Личная коллекция и предпочтения',textAlign:TextAlign.center,
        style:TextStyle(color:LainDesign.muted)),
      if(taste!=null)...[
        const SizedBox(height:18),
        Row(children:[
          for(final entry in const {'available_count':'Треки','liked_count':'Нравится','rated_count':'Оценки'}.entries)
            Expanded(child:Column(children:[
              Text('${taste![entry.key]??0}',style:Theme.of(context).textTheme.headlineMedium),
              Text(entry.value,style:const TextStyle(color:LainDesign.muted,fontSize:12)),
            ])),
        ]),
      ],
    ])),
    const SizedBox(height:16),
    if(taste!=null)...[
      Text('Любимые исполнители',style:Theme.of(context).textTheme.titleLarge),
      for(final a in taste!['artists'] as List)Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(a['name'] as String),LinearProgressIndicator(value:((a['affinity'] as num)/4.5).clamp(0,1).toDouble()),
      ])),
      const Text('Вес предпочтения — внутренний коэффициент, не процент совпадения.'),
      const SizedBox(height:20),
    ],
    if(Platform.isAndroid)GlassPanel(padding:EdgeInsets.zero,child:ListTile(leading:const Icon(Icons.system_update),title:const Text('Обновления LAIN'),subtitle:const Text('Проверить новую версию'),trailing:const Icon(Icons.chevron_right),onTap:showUpdates)),
    ListTile(leading:const Icon(Icons.graphic_eq),title:const Text('По звучанию'),subtitle:const Text('Нейроподборка локальной музыки'),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>NeuralTastePage(api:api,player:player)))),
    ListTile(leading:const Icon(Icons.bar_chart),title:const Text('Статистика прослушивания'),subtitle:const Text('Время, треки и исполнители'),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>ListeningSummaryPage(api:api)))),
    const SizedBox(height:16),
    Text('Настройки Волны',style:Theme.of(context).textTheme.titleLarge),
    if(settings==null)Text(loading?'Загружаем настройки…':'Настройки пока недоступны',style:const TextStyle(color:LainDesign.muted)),
    if(settings!=null)...[
      DropdownButton<String>(value:settings!['preset'] as String,isExpanded:true,items:const [
        DropdownMenuItem(value:'balanced',child:Text('Баланс')),
        DropdownMenuItem(value:'familiar',child:Text('Знакомая музыка')),
        DropdownMenuItem(value:'explore',child:Text('Исследование')),
      ],onChanged:(v)=>setState(()=>settings!['preset']=v)),
      Text('Разнообразие: ${settings!['diversity']}%'),
      Slider(value:(settings!['diversity'] as int).toDouble(),max:100,divisions:100,onChanged:(v)=>setState(()=>settings!['diversity']=v.round())),
      Text('Окно повторов: ${settings!['repeat_window']} треков'),
      Slider(value:(settings!['repeat_window'] as int).toDouble(),max:100,divisions:100,onChanged:(v)=>setState(()=>settings!['repeat_window']=v.round())),
      FilledButton(onPressed:loading?null:()=>run(()async{await api.saveSettings(settings!);message('Настройки сохранены');}),child:const Text('Сохранить')),
    ],
    const SizedBox(height:22),Text('История воспроизведения',style:Theme.of(context).textTheme.titleLarge),
    for(final row in history)ListTile(title:Text(row['title'] as String),
      subtitle:Text('${row['artist']} · ${(row['listened_ms'] as int)~/1000} сек.')),
    if(history.isEmpty)const Text('Пока нет подтверждённых событий.'),
    const SizedBox(height:20),ListTile(title:const Text('Сервер'),subtitle:Text(api.origin.toString())),
    if(!kIsWeb&&defaultTargetPlatform==TargetPlatform.android)
      ListTile(leading:const Icon(Icons.equalizer),title:const Text('Эквалайзер Android'),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>EqualizerPage(player:player)))),
    ListTile(leading:const Icon(Icons.devices),title:const Text('Устройства и продолжение'),subtitle:const Text('Очередь и позиция между телефонами'),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>DeviceSyncPage(api:api,player:player)))),
    ListTile(leading:const Icon(Icons.storage),title:const Text('Хранилище и предзагрузка'),subtitle:Text('${player.cache?.cacheMiB??1024} МБ кеша'),onTap:showStorage),
    ListTile(leading:const Icon(Icons.download_done),title:const Text('Скачанная музыка'),onTap:showOffline),
    ListTile(title:const Text('Синхронизация истории'),subtitle:Text('Ожидает отправки: ${player.journal?.pendingCount??0}'),trailing:IconButton(icon:const Icon(Icons.sync),onPressed:()async{await player.journal?.flush();player.changed();})),
    OutlinedButton(onPressed:confirmLogout,child:const Text('Отключить устройство')),
  ]);
  Widget playerBar(){
    final t=player.current;
    final online=player.audiusCurrent;
    if(t==null&&online==null)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.fromLTRB(12,4,12,5),child:FrostedDock(child:Column(mainAxisSize:MainAxisSize.min,children:[
      Row(children:[
        Expanded(child:LainSwipeSurface(onUp:showNowPlaying,child:ListTile(
          dense:true,contentPadding:const EdgeInsets.only(left:9,right:2),
          minLeadingWidth:42,horizontalTitleGap:8,
          leading:TrackArtwork(urls:t?.artwork??online!.thumbnail,online:online!=null,size:42,identity:t?.title??online!.title,api:api,trackId:t?.id),
          title:Text(t?.title??online!.title,maxLines:1,overflow:TextOverflow.ellipsis),
          subtitle:Text(t?.artist??(online!.artist+' · Audius'),maxLines:1,overflow:TextOverflow.ellipsis),
          onTap:showNowPlaying))),
        IconButton(tooltip:'Предыдущий трек',onPressed:player.busy?null:player.skipToPrevious,icon:const Icon(Icons.skip_previous_rounded,size:20)),
        IconButton.filledTonal(tooltip:player.playbackRequested?'Пауза':'Воспроизвести',onPressed:player.busy?null:player.playbackRequested?player.pause:player.play,
          style:IconButton.styleFrom(backgroundColor:const Color(0x65d4c3ff),foregroundColor:Colors.white),
          icon:Icon(player.playbackRequested?Icons.pause_rounded:Icons.play_arrow_rounded,size:25)),
        IconButton(tooltip:'Следующий трек',onPressed:player.busy?null:player.skipToNext,icon:const Icon(Icons.skip_next_rounded,size:20)),
      ]),
      StreamBuilder<Duration>(stream:player.engine.positionStream,builder:(context,snapshot){
        final duration=player.engine.duration?.inMilliseconds??0;
        if(duration<=0)return const SizedBox(height:3);
        final pos=player.displayedPosition.clamp(0,duration).toDouble();
        return Padding(padding:const EdgeInsets.fromLTRB(14,0,14,6),
          child:ClipRRect(borderRadius:BorderRadius.circular(2),child:LinearProgressIndicator(
            minHeight:2,value:pos/duration,backgroundColor:const Color(0x35ffffff),
            color:const Color(0xffe6c6ff),semanticsLabel:'Позиция трека')));
      }),
      if(player.offlineOnly)const Text('Офлайн',style:TextStyle(fontSize:11)),
      if(player.engine.processingState==ProcessingState.loading||player.engine.processingState==ProcessingState.buffering)const LinearProgressIndicator(),
    ])));
  }
  String formatTime(int ms){final seconds=ms~/1000;return '${seconds~/60}:${(seconds%60).toString().padLeft(2,'0')}';}
  @override Widget build(BuildContext context)=>ValueListenableBuilder<int>(valueListenable:player.changes,builder:(context,_,child)=>Scaffold(
    body:LainBackdrop(child:SafeArea(child:Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(18,2,12,0),child:Row(children:[
        const Expanded(child:Text('LAIN',style:TextStyle(fontSize:20,fontWeight:FontWeight.w800,letterSpacing:2.5))),
        IconButton(tooltip:'Обновить',onPressed:loading||tab==3?null:()=>switch(tab){0=>player.startWave(mode),1=>loadLibrary(),2=>playlistId==null?loadPlaylists():openPlaylist(playlistId!,playlistName!,playlistPage),3=>Future<void>.value(),_=>loadProfile()},icon:const Icon(Icons.refresh_rounded)),
        GlassIconButton(tooltip:tab==4?'На главную':'Профиль',onPressed:()=>chooseTab(tab==4?0:4),
          icon:tab==4?Icons.home_rounded:Icons.person_outline_rounded),
      ])),
      if(pendingUpdate?.release!=null&&dismissedUpdate!=pendingUpdate!.release!.code)
        ListTile(dense:true,leading:Icon(pendingUpdate!.compatible?Icons.system_update:Icons.info_outline),
          title:Text(pendingUpdate!.compatible?'Доступна LAIN '+pendingUpdate!.release!.version:'Новая версия требует другой подписи'),
          subtitle:Text(pendingUpdate!.compatible?'Нажми для обновления':'Проверь совместимость; не удаляй приложение'),
          onTap:showUpdates,trailing:IconButton(tooltip:'Скрыть до следующей версии или запуска',icon:const Icon(Icons.close),onPressed:()=>setState(()=>dismissedUpdate=pendingUpdate!.release!.code))),
      if(loading)const LinearProgressIndicator(),
      if(error!=null||player.error!=null)Padding(padding:const EdgeInsets.all(8),child:Text(error??player.error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      Expanded(child:switch(tab){0=>home(),1=>collection(),2=>playlistsPage(),3=>CatalogPage(api:api,player:player),_=>profile()}),
      playerBar(),
      Padding(padding:const EdgeInsets.fromLTRB(12,0,12,6),child:AuroraNavigation(selected:tab,onSelect:chooseTab)),
    ]))),
  ));
}
