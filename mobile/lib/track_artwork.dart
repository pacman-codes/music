import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'artwork_urls.dart';

/// Bounded, unauthenticated, device-only artwork fetch. No server proxy.
Future<Uint8List?> fetchArtwork(http.Client client,List<String> urls,{required bool online})async{
  for(final value in ArtworkUrls.safeList(urls,online:online)){
    var uri=Uri.parse(value);
    try{
      for(var hop=0;hop<3;hop++){
        final req=http.Request('GET',uri)..followRedirects=false;
        req.headers['Accept']='image/jpeg,image/png,image/webp';
        final response=await client.send(req).timeout(const Duration(seconds:8));
        if([301,302,303,307,308].contains(response.statusCode)){
          await response.stream.listen(null).cancel();
          final location=response.headers['location'];
          if(location==null)break;
          final next=uri.resolve(location);
          // Cover Art Archive redirects to Internet Archive storage. Audius
          // falls back to prevalidated mirrors rather than arbitrary redirects.
          if(online||next.scheme!='https'||next.userInfo.isNotEmpty||next.port!=443||
              !(next.host=='archive.org'||next.host.endsWith('.archive.org')))break;
          uri=next;
          continue;
        }
        final type=(response.headers['content-type']??'').split(';').first.trim().toLowerCase();
        if(response.statusCode!=200||!['image/jpeg','image/png','image/webp'].contains(type)||
          (response.contentLength??0)>1536*1024){
          await response.stream.listen(null).cancel();break;
        }
        final bytes=BytesBuilder(copy:false);
        await for(final chunk in response.stream.timeout(const Duration(seconds:8))){
          if(bytes.length+chunk.length>1536*1024)throw const FormatException('Artwork too large');
          bytes.add(chunk);
        }
        if(bytes.length>0)return bytes.takeBytes();
        break;
      }
    }catch(_){}
  }
  return null;
}

class TrackArtwork extends StatefulWidget {
  final List<String> urls;
  final bool online;
  final double size;
  const TrackArtwork({super.key,required this.urls,required this.online,this.size=48});
  @override State<TrackArtwork> createState()=>_TrackArtworkState();
}

class _TrackArtworkState extends State<TrackArtwork>{
  http.Client? _client;
  Future<Uint8List?>? _future;
  // Small bounded in-memory cache; no persistent artwork downloads.
  static final _cache=<String,Uint8List>{};
  static int _bytes=0;
  static const _budget=8*1024*1024;
  String get _cacheKey=>(widget.online?'online:':'local:')+widget.urls.join('|');

  @override void initState(){super.initState();_load();}
  @override void didUpdateWidget(covariant TrackArtwork old){
    super.didUpdateWidget(old);
    if(old.online!=widget.online||old.urls.join('|')!=widget.urls.join('|'))_load();
  }
  void _load(){
    _client?.close();_client=null;
    final key=_cacheKey;
    final existing=_cache.remove(key);
    if(existing!=null){_cache[key]=existing;_future=Future.value(existing);return;}
    if(widget.urls.isEmpty){_future=null;return;}
    final client=http.Client();_client=client;
    _future=fetchArtwork(client,widget.urls,online:widget.online).then((bytes){
      if(bytes!=null&&mounted&&identical(client,_client)){
        final old=_cache.remove(key);_bytes-=old?.length??0;
        while(_cache.isNotEmpty&&(_bytes+bytes.length>_budget||_cache.length>=40)){
          _bytes-=_cache.remove(_cache.keys.first)!.length;
        }
        _cache[key]=bytes;_bytes+=bytes.length;
      }
      return bytes;
    }).whenComplete(client.close);
  }
  @override void dispose(){_client?.close();super.dispose();}
  Widget fallback()=>DecoratedBox(decoration:const BoxDecoration(
    gradient:LinearGradient(colors:[Color(0xff3d285f),Color(0xff171421)])),
    child:Center(child:Icon(widget.online?Icons.cloud_circle:Icons.album_rounded,size:widget.size*.48,color:const Color(0xffc7b4ff))));
  @override Widget build(BuildContext context)=>ClipRRect(
    borderRadius:BorderRadius.circular(widget.size>100?24:8),
    child:SizedBox(width:widget.size,height:widget.size,child:FutureBuilder<Uint8List?>(
      key:ValueKey(_cacheKey),future:_future,builder:(_,snapshot){
        final bytes=snapshot.data;
        if(bytes==null)return fallback();
        return Image.memory(bytes,fit:BoxFit.cover,
          cacheWidth:(widget.size*2).round().clamp(64,1000).toInt(),
          errorBuilder:(_,__,___)=>fallback());
      })));
}
