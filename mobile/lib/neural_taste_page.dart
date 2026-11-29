import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'player.dart';
import 'track_artwork.dart';

class NeuralTastePage extends StatefulWidget {
  final LainApi api;
  final LainPlayer player;
  const NeuralTastePage({super.key,required this.api,required this.player});
  @override State<NeuralTastePage> createState()=>_NeuralTastePageState();
}

class _NeuralTastePageState extends State<NeuralTastePage>{
  Map<String,dynamic>? data;
  bool loading=false;
  String? error;
  int revision=0;
  @override void initState(){super.initState();unawaited(load());}
  Future<void> load()async{
    final generation=++revision;
    setState((){loading=true;error=null;data=null;});
    try{
      final result=Map<String,dynamic>.from(await widget.api.request('GET','/v1/neural/for-you') as Map);
      if(result['method']!='musicnn_taste_v1')throw const FormatException('Unknown neural method');
      if(mounted&&generation==revision)setState(()=>data=result);
    }on ApiError catch(e){
      if(mounted&&generation==revision)setState(()=>error=e.status==404?'Обнови сервер для нейроподборки.':e.toString());
    }catch(_){
      if(mounted&&generation==revision)setState(()=>error='Не удалось загрузить нейроподборку.');
    }finally{
      if(mounted&&generation==revision)setState(()=>loading=false);
    }
  }
  String status(dynamic state)=>switch(state){
    'disabled'=>'Модель не активирована на сервере.',
    'needs_analysis'=>'Модель активирована. Ждём анализа локальных файлов.',
    'needs_feedback'=>'Оцени понравившиеся проанализированные треки, чтобы сформировать профиль.',
    'ready'=>'Подборка по сходству звучания с любимыми треками.',
    _=>'Состояние модели неизвестно.',
  };

  @override Widget build(BuildContext context){
    final result=data;
    final rows=result==null?<dynamic>[]:(result['results'] as List);
    final tracks=widget.api.rows(rows).where((t)=>t.playable).toList();
    return Scaffold(appBar:AppBar(title:const Text('По звучанию'),actions:[
      IconButton(onPressed:loading?null:load,icon:const Icon(Icons.refresh),tooltip:'Обновить'),
    ]),body:ListView(padding:const EdgeInsets.all(16),children:[
      const Text('MusiCNN · локальная музыка'),
      if(loading)const LinearProgressIndicator(),
      if(error!=null)Text(error!),
      if(result!=null)...[
        Text(status(result['state']),style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:8),
        Text('Проанализировано: '+result['analyzed_tracks'].toString()),
        Text('Положительных примеров: '+result['positive_seeds'].toString()),
        Text('Отрицательных примеров: '+result['negative_seeds'].toString()),
        const SizedBox(height:8),
        if(tracks.isNotEmpty)FilledButton.icon(onPressed:()=>widget.player.start(tracks),
          icon:const Icon(Icons.play_arrow),label:const Text('Слушать нейроподборку')),
        if(result['state']=='ready'&&tracks.isEmpty)const Text('Пока нет подходящих проанализированных треков.'),
        for(final row in rows)
          if(row['playable']==true) ListTile(
            leading:TrackArtwork(urls:Track.fromJson(Map<String,dynamic>.from(row as Map)).artwork,online:false),
            title:Text(row['title'] as String),
            subtitle:Text(row['artist'].toString()+'\nПохож по звучанию на: '+row['seed_artist'].toString()+' — '+row['seed_title'].toString()),
            onTap:()=>widget.player.start(tracks,initial:tracks.indexWhere((t)=>t.id==row['id'])),
          ),
      ],
      const Divider(),
      const Text('Сходство рассчитывается по звуковым эмбеддингам, а не по названиям. Явные отрицательные оценки исключают треки; сходство с отрицательными примерами снижает вес. Audius в этой подборке не анализируется.'),
    ]));
  }
}
