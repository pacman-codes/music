import 'dart:async';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'api.dart';

class AndroidRelease {
  final String version,digest,notes,signer;
  final int code,size;
  const AndroidRelease._(this.version,this.code,this.size,this.digest,this.notes,this.signer);
  factory AndroidRelease.parse(dynamic row){
    if(row is! Map||row['package']!='ink.soodoo.lain'||
       row['version'] is! String||!RegExp(r'^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$').hasMatch(row['version'])||
       row['version_code'] is! int||row['version_code']<1||row['version_code']>2100000000||
       row['size'] is! int||row['size']<1||row['size']>200*1024*1024||
       row['sha256'] is! String||!RegExp(r'^[a-f0-9]{64}$').hasMatch(row['sha256'])||
       row['signer_sha256'] is! String||!RegExp(r'^[a-f0-9]{64}||row['notes'].length>2000)throw const FormatException('Invalid release');
    return AndroidRelease._(row['version'],row['version_code'],row['size'],row['sha256'],row['notes'],row['signer_sha256']);
  }
  bool compatibleWith(dynamic fingerprint)=>fingerprint==signer;
  String get path=>'/v1/app/android/apk/'+digest;
}

Future<void> downloadAndroidRelease(LainApi api,AndroidRelease release,Directory directory,
    http.Client client,{void Function(int)? progress})async{
  await directory.create(recursive:true);
  final partial=File(directory.path+'/update.part');
  final target=File(directory.path+'/update.apk');
  try{
    if(await target.exists())await target.delete();
    final request=http.Request('GET',api.uri(release.path))..followRedirects=false;
    request.headers.addAll(api.headers);
    final response=await client.send(request).timeout(const Duration(seconds:20));
    if(response.statusCode!=200||response.contentLength!=release.size||
      response.headers['content-type']?.split(';').first!='application/vnd.android.package-archive'){
      await response.stream.listen(null).cancel();
      throw const FormatException('Unexpected APK response');
    }
    final sink=partial.openWrite();
    var count=0;
    final deadline=Stopwatch()..start();
    try{
      await for(final chunk in response.stream.timeout(const Duration(seconds:20))){
        count+=chunk.length;
        if(count>release.size||deadline.elapsed>const Duration(minutes:10))throw const FormatException('APK download limit');
        sink.add(chunk);
        await sink.flush();
        progress?.call(count);
      }
    }finally{await sink.close();}
    if(count!=release.size||(await sha256.bind(partial.openRead()).first).toString()!=release.digest){
      throw const FormatException('APK checksum mismatch');
    }
    await partial.rename(target.path);
  }finally{if(await partial.exists())await partial.delete();}
}

class AndroidUpdatePage extends StatefulWidget{
  final LainApi api;
  const AndroidUpdatePage({super.key,required this.api});
  @override State<AndroidUpdatePage> createState()=>_AndroidUpdatePageState();
}
class _AndroidUpdatePageState extends State<AndroidUpdatePage>{
  static const channel=MethodChannel('lain/update');
  AndroidRelease? release;
  Map? installed;
  http.Client? client;
  bool busy=false,downloaded=false;
  bool get compatible=>release?.compatibleWith(installed?['signer_sha256'])??false;
  int received=0;
  String? status;
  @override void initState(){super.initState();unawaited(check());}
  @override void dispose(){client?.close();super.dispose();}
  Future<void> check()async{
    if(busy)return;
    setState((){busy=true;status=null;release=null;downloaded=false;received=0;});
    try{
      final info=await channel.invokeMapMethod<String,dynamic>('info');
      if(info==null||info['package']!='ink.soodoo.lain'||info['version_code'] is! int)throw const FormatException('Installed app identity');
      final data=await widget.api.request('GET','/v1/app/android/update') as Map;
      final next=data['release']==null?null:AndroidRelease.parse(data['release']);
      if(!mounted)return;
      setState((){
        installed=info;
        release=next!=null&&next.code>info['version_code']?next:null;
        status=release!=null?(compatible?'Доступна новая версия.':'Подпись новой версии отличается. Обновление поверх этой сборки невозможно. Не удаляй приложение.'):next==null?'На сервере нет опубликованной сборки.':'Установлена актуальная версия.';
      });
    }catch(_){if(mounted)setState(()=>status='Не удалось проверить обновления. Возможно, сервер ещё не обновлён.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> install()async{
    final next=release;
    if(next==null||busy||!compatible)return;
    setState((){busy=true;status=null;});
    try{
      final root=await getTemporaryDirectory();
      final target=File(root.path+'/lain-updates/update.apk');
      if(downloaded){
        downloaded=await target.exists()&&await target.length()==next.size&&
          (await sha256.bind(target.openRead()).first).toString()==next.digest;
      }
      if(!downloaded){
        final httpClient=http.Client();client=httpClient;
        try{
          await downloadAndroidRelease(widget.api,next,Directory(root.path+'/lain-updates'),httpClient,
            progress:(n){if(mounted)setState(()=>received=n);});
        }finally{httpClient.close();client=null;}
        if(!mounted)return;
        setState(()=>downloaded=true);
      }
      final result=await channel.invokeMethod<String>('install',{'version_code':next.code,'signer_sha256':next.signer});
      if(mounted)setState(()=>status=result=='permission'
        ?'Разреши установку из этого источника в настройках Android, вернись и нажми кнопку ещё раз.'
        :'Подтверди обновление в системном окне Android.');
    }on PlatformException catch(e){
      if(mounted)setState(()=>status=e.code=='signature'
        ?'Подпись APK не совпадает с установленной версией. Не удаляй приложение без резервной копии данных.'
        :'Не удалось открыть установщик Android.');
    }catch(_){if(mounted)setState((){downloaded=false;status='Не удалось скачать или проверить APK.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Обновления LAIN')),body:ListView(padding:const EdgeInsets.all(20),children:[
    if(installed!=null)...[
      Text('Установлено: '+installed!['version'].toString()+' ('+installed!['version_code'].toString()+')'),
      ExpansionTile(title:const Text('Отпечаток подписи установленного APK'),children:[
        SelectableText(installed!['signer_sha256']?.toString()??'Не определён'),
      ]),
    ],
    if(release!=null)...[
      Text('Новая версия: '+release!.version,style:Theme.of(context).textTheme.titleLarge),
      Text(release!.notes),
      Text('Размер: '+(release!.size/1024/1024).toStringAsFixed(1)+' МиБ'),
      FilledButton.icon(onPressed:busy||!compatible?null:install,icon:const Icon(Icons.system_update),label:Text(downloaded?'Установить обновление':'Скачать и установить')),
    ],
    if(busy)LinearProgressIndicator(value:release!=null&&received>0?received/release!.size:null),
    if(status!=null)Text(status!),
    OutlinedButton(onPressed:busy?null:check,child:const Text('Проверить обновления')),
    const Text('Обновления подписываются тем же ключом, что и установленное приложение. Android проверяет пакет и запрашивает подтверждение установки.'),
  ]));
}
).hasMatch(row['signer_sha256'])||
       row['notes'] is! String||row['notes'].length>2000)throw const FormatException('Invalid release');
    return AndroidRelease._(row['version'],row['version_code'],row['size'],row['sha256'],row['notes']);
  }
  String get path=>'/v1/app/android/apk/'+digest;
}

Future<void> downloadAndroidRelease(LainApi api,AndroidRelease release,Directory directory,
    http.Client client,{void Function(int)? progress})async{
  await directory.create(recursive:true);
  final partial=File(directory.path+'/update.part');
  final target=File(directory.path+'/update.apk');
  try{
    if(await target.exists())await target.delete();
    final request=http.Request('GET',api.uri(release.path))..followRedirects=false;
    request.headers.addAll(api.headers);
    final response=await client.send(request).timeout(const Duration(seconds:20));
    if(response.statusCode!=200||response.contentLength!=release.size||
      response.headers['content-type']?.split(';').first!='application/vnd.android.package-archive'){
      await response.stream.listen(null).cancel();
      throw const FormatException('Unexpected APK response');
    }
    final sink=partial.openWrite();
    var count=0;
    final deadline=Stopwatch()..start();
    try{
      await for(final chunk in response.stream.timeout(const Duration(seconds:20))){
        count+=chunk.length;
        if(count>release.size||deadline.elapsed>const Duration(minutes:10))throw const FormatException('APK download limit');
        sink.add(chunk);
        await sink.flush();
        progress?.call(count);
      }
    }finally{await sink.close();}
    if(count!=release.size||(await sha256.bind(partial.openRead()).first).toString()!=release.digest){
      throw const FormatException('APK checksum mismatch');
    }
    await partial.rename(target.path);
  }finally{if(await partial.exists())await partial.delete();}
}

class AndroidUpdatePage extends StatefulWidget{
  final LainApi api;
  const AndroidUpdatePage({super.key,required this.api});
  @override State<AndroidUpdatePage> createState()=>_AndroidUpdatePageState();
}
class _AndroidUpdatePageState extends State<AndroidUpdatePage>{
  static const channel=MethodChannel('lain/update');
  AndroidRelease? release;
  Map? installed;
  http.Client? client;
  bool busy=false,downloaded=false;
  int received=0;
  String? status;
  @override void initState(){super.initState();unawaited(check());}
  @override void dispose(){client?.close();super.dispose();}
  Future<void> check()async{
    if(busy)return;
    setState((){busy=true;status=null;release=null;downloaded=false;received=0;});
    try{
      final info=await channel.invokeMapMethod<String,dynamic>('info');
      if(info==null||info['package']!='ink.soodoo.lain'||info['version_code'] is! int)throw const FormatException('Installed app identity');
      final data=await widget.api.request('GET','/v1/app/android/update') as Map;
      final next=data['release']==null?null:AndroidRelease.parse(data['release']);
      if(!mounted)return;
      setState((){
        installed=info;
        release=next!=null&&next.code>info['version_code']?next:null;
        status=release!=null?'Доступна новая версия.':next==null?'На сервере нет опубликованной сборки.':'Установлена актуальная версия.';
      });
    }catch(_){if(mounted)setState(()=>status='Не удалось проверить обновления. Возможно, сервер ещё не обновлён.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> install()async{
    final next=release;
    if(next==null||busy)return;
    setState((){busy=true;status=null;});
    try{
      if(!downloaded){
        final root=await getTemporaryDirectory();
        final httpClient=http.Client();client=httpClient;
        try{
          await downloadAndroidRelease(widget.api,next,Directory(root.path+'/lain-updates'),httpClient,
            progress:(n){if(mounted)setState(()=>received=n);});
        }finally{httpClient.close();client=null;}
        if(!mounted)return;
        setState(()=>downloaded=true);
      }
      final result=await channel.invokeMethod<String>('install',{'version_code':next.code});
      if(mounted)setState(()=>status=result=='permission'
        ?'Разреши установку из этого источника в настройках Android, вернись и нажми кнопку ещё раз.'
        :'Подтверди обновление в системном окне Android.');
    }on PlatformException catch(e){
      if(mounted)setState(()=>status=e.code=='signature'
        ?'Подпись APK не совпадает с установленной версией. Не удаляй приложение без резервной копии данных.'
        :'Не удалось открыть установщик Android.');
    }catch(_){if(mounted)setState((){downloaded=false;status='Не удалось скачать или проверить APK.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Обновления LAIN')),body:ListView(padding:const EdgeInsets.all(20),children:[
    if(installed!=null)Text('Установлено: '+installed!['version'].toString()+' ('+installed!['version_code'].toString()+')'),
    if(release!=null)...[
      Text('Новая версия: '+release!.version,style:Theme.of(context).textTheme.titleLarge),
      Text(release!.notes),
      Text('Размер: '+(release!.size/1024/1024).toStringAsFixed(1)+' МиБ'),
      FilledButton.icon(onPressed:busy?null:install,icon:const Icon(Icons.system_update),label:Text(downloaded?'Установить обновление':'Скачать и установить')),
    ],
    if(busy)LinearProgressIndicator(value:release!=null&&received>0?received/release!.size:null),
    if(status!=null)Text(status!),
    OutlinedButton(onPressed:busy?null:check,child:const Text('Проверить обновления')),
    const Text('Обновления подписываются тем же ключом, что и установленное приложение. Android проверяет пакет и запрашивает подтверждение установки.'),
  ]));
}
