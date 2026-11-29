import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'player.dart';

class SourceMusicPage extends StatefulWidget {
  final LainApi api;
  final LainPlayer player;
  const SourceMusicPage({super.key,required this.api,required this.player});
  @override State<SourceMusicPage> createState()=>_SourceMusicPageState();
}

class _SourceMusicPageState extends State<SourceMusicPage>{
  final query=TextEditingController();
  List<dynamic> results=[],imports=[];
  List<String> tags=[];
  String tag='';
  bool busy=false,enabled=false,loaded=false;
  String? status;
  LainApi get api=>widget.api;
  @override void initState(){super.initState();unawaited(refresh());}
  @override void dispose(){query.dispose();super.dispose();}
  Future<void> run(Future<void> Function() work)async{
    if(busy)return;
    setState((){busy=true;status=null;});
    try{await work();}
    catch(e){if(mounted)setState(()=>status=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> fetchStatus()async{
    final data=await api.request('GET','/v1/providers/jamendo') as Map;
    if(!mounted)return;
    final rows=data['results'] as List;
    final known={for(final row in rows)row['id']:row};
    setState((){
      loaded=true;enabled=data['enabled']==true;
      tags=List<String>.from(data['tags'] as List);
      imports=rows;
      results=[for(final row in results) if(known.containsKey(row['id'])){...row as Map,...known[row['id']] as Map}else row];
    });
  }
  Future<void> refresh()=>run(fetchStatus);
  Future<void> search()=>run(()async{
    final data=await api.request('GET','/v1/providers/jamendo/search',query:{'q':query.text.trim(),'tag':tag}) as Map;
    if(mounted)setState(()=>results=data['results'] as List);
  });
  Future<void> prepare(Map row)=>run(()async{
    final id=row['id'] as String;
    final data=await api.request('POST','/v1/providers/jamendo/$id/prepare') as Map;
    if(!mounted)return;
    final state=data['state'] as String;
    setState(()=>status=state=='ready'?'Аудио готово':state=='busy'?'Очередь заполнена':state=='failed'?'Загрузка не удалась':'Поставлено в очередь. Обнови список через несколько секунд.');
    await fetchStatus();
  });
  Future<void> play(Map row)async{
    final tid=row['track_id'] as int?;
    if(tid==null||row['state']!='ready')return;
    await widget.player.start([Track(tid,row['title'] as String,row['artist'] as String,true,false,null,null)]);
  }
  String state(dynamic raw)=>switch(raw){'ready'=>'Готово','queued'=>'В очереди','running'=>'Загружается','failed'=>'Ошибка загрузки',_=>'Доступно для импорта'};
  String license(Map row){
    final uri=Uri.tryParse(row['license'] as String? ?? '');
    if(uri==null||uri.pathSegments.length<3)return 'Creative Commons';
    return 'CC ${uri.pathSegments[1].toUpperCase()} ${uri.pathSegments[2]}';
  }
  Widget item(Map row)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(row['title'] as String,style:Theme.of(context).textTheme.titleMedium),
      Text(row['artist'] as String),
      Text('${state(row['state'])} · ${license(row)}'),
      SelectableText(row['source'] as String? ?? '',style:Theme.of(context).textTheme.bodySmall),
      Row(children:[
        if(row['state']=='ready')FilledButton.icon(onPressed:()=>play(row),icon:const Icon(Icons.play_arrow),label:const Text('Слушать'))
        else OutlinedButton.icon(onPressed:busy||!enabled||['queued','running','failed'].contains(row['state'])?null:()=>prepare(row),
          icon:const Icon(Icons.cloud_download),label:const Text('Добавить аудио')),
      ]),
    ],
  )));
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Новая музыка · Jamendo'),actions:[
    IconButton(onPressed:busy?null:refresh,icon:const Icon(Icons.refresh)),
  ]),body:ListView(padding:const EdgeInsets.all(12),children:[
    const Text('Независимые исполнители. Только записи, для которых артист разрешил скачивание. Источник и лицензия сохраняются.'),
    if(loaded&&!enabled)const Text('Источник ещё не настроен на сервере. Нужен Jamendo Client ID и включённый загрузчик.'),
    if(enabled)...[
      TextField(controller:query,onSubmitted:(_)=>search(),maxLength:100,decoration:const InputDecoration(labelText:'Исполнитель или трек')),
      DropdownButton<String>(value:tags.contains(tag)?tag:'',isExpanded:true,items:[
        const DropdownMenuItem(value:'',child:Text('Все жанры')),
        for(final name in tags)DropdownMenuItem(value:name,child:Text(name)),
      ],onChanged:busy?null:(v)=>setState(()=>tag=v??'')),
      FilledButton.icon(onPressed:busy?null:search,icon:const Icon(Icons.search),label:const Text('Найти музыку')),
    ],
    if(busy)const LinearProgressIndicator(),
    if(status!=null)Text(status!),
    if(results.isNotEmpty)...[
      const Padding(padding:EdgeInsets.symmetric(vertical:12),child:Text('Результаты поиска')),
      for(final row in results)item(row as Map),
    ],
    const Padding(padding:EdgeInsets.symmetric(vertical:12),child:Text('Загрузки и импортированная музыка')),
    if(imports.isEmpty)const Text('Пока нет записей.'),
    for(final row in imports)item(row as Map),
  ]));
}
