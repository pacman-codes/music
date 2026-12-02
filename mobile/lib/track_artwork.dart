import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'lain_design.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'artwork_urls.dart';
import 'api.dart';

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

/// Shared bounded loader: identical covers share a request, even across widgets.
/// No app credentials or persistent files are used.
class ArtworkLoader {
  final http.Client Function() _createClient;
  final int maxActive,maxPending;
  final _cache=<String,Uint8List>{};
  final _inFlight=<String,Future<Uint8List?>>{};
  final _pending=<Future<void> Function()>[];
  int _bytes=0,_active=0;
  static const _budget=8*1024*1024;
  ArtworkLoader({http.Client Function()? createClient,this.maxActive=3,this.maxPending=32})
    :_createClient=createClient??(() => http.Client()) {
    if(maxActive<1||maxPending<0)throw ArgumentError('Invalid artwork limits');
  }

  Future<Uint8List?> load(List<String> urls,{required bool online}){
    final safe=ArtworkUrls.safeList(urls,online:online);
    if(safe.isEmpty)return Future.value(null);
    final key=(online?'online:':'local:')+safe.join('|');
    final cached=_cache.remove(key);
    if(cached!=null){_cache[key]=cached;return Future.value(cached);}
    final existing=_inFlight[key];
    if(existing!=null)return existing;
    if(_active>=maxActive&&_pending.length>=maxPending)return Future.value(null);
    final result=Completer<Uint8List?>();
    _inFlight[key]=result.future;
    Future<void> run()async{
      http.Client? client;
      try{
        client=_createClient();
        final bytes=await fetchArtwork(client,safe,online:online);
        if(bytes!=null){
          while(_cache.isNotEmpty&&(_bytes+bytes.length>_budget||_cache.length>=40)){
            _bytes-=_cache.remove(_cache.keys.first)!.length;
          }
          _cache[key]=bytes;_bytes+=bytes.length;
        }
        result.complete(bytes);
      }catch(_){result.complete(null);}
      finally{
        client?.close();_inFlight.remove(key);
        _active--;_pump();
      }
    }
    _pending.add(run);_pump();
    return result.future;
  }
  void _pump(){
    while(_active<maxActive&&_pending.isNotEmpty){
      _active++;
      unawaited(_pending.removeAt(0)());
    }
  }
}

final _sharedArtworkLoader = ArtworkLoader();

/// Private metadata lookup stays on the authenticated LAIN origin. Public
/// image fetch uses the separate unauthenticated allowlisted loader.
class LocalCoverLookup {
  final LainApi api;
  final _pending = <int,Future<List<String>>>{};
  final _cache = <int,List<String>>{};
  final _failedUntil=<int,DateTime>{};
  final _queue=<Future<void> Function()>[];
  int _active=0;
  LocalCoverLookup(this.api);
  Future<List<String>> get(int id) {
    final existing=_pending[id];
    if(existing!=null)return existing;
    final cached=_cache[id];
    if(cached!=null)return Future.value(cached);
    final until=_failedUntil[id];
    if(until!=null&&until.isAfter(DateTime.now()))return Future.value(const []);
    if(_pending.length>=12)return Future.value(const []);
    final result=Completer<List<String>>();
    _pending[id]=result.future;
    _queue.add(()async{
      try{
        final data=await api.request('GET','/v1/tracks/$id/cover');
        final urls=ArtworkUrls.safeList(data is Map?data['cover_urls']:null,online:false);
        if(_cache.length>=80)_cache.remove(_cache.keys.first);
        _cache[id]=urls;
        _failedUntil.remove(id);
        result.complete(urls);
      }catch(_){
        if(_failedUntil.length>=80)_failedUntil.remove(_failedUntil.keys.first);
        _failedUntil[id]=DateTime.now().add(const Duration(minutes:1));
        result.complete(const []);
      }finally{
        _pending.remove(id);
        _active--;
        _pump();
      }
    });
    _pump();
    return result.future;
  }
  void _pump(){
    while(_active<2&&_queue.isNotEmpty){
      _active++;
      unawaited(_queue.removeAt(0)());
    }
  }
}
final _localLookups=Expando<LocalCoverLookup>();
Future<List<String>> localCoverUrls(LainApi? api,int? id,List<String> urls)async{
  if(urls.isNotEmpty||api==null||id==null||id<=0)return urls;
  final lookup=_localLookups[api]??=LocalCoverLookup(api);
  return lookup.get(id);
}


/// Choose a bounded accent from a tiny decoded cover, not from its URL.
Color? artworkAccent(Uint8List rgba) {
  double r = 0, g = 0, b = 0, total = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final red = rgba[i], green = rgba[i+1], blue = rgba[i+2];
    final high = [red,green,blue].reduce((x,y) => x > y ? x : y);
    final low = [red,green,blue].reduce((x,y) => x < y ? x : y);
    if (rgba[i+3] < 180 || high < 35 || high-low < 15) continue;
    final weight = (high-low) / 255.0;
    r += red * weight; g += green * weight; b += blue * weight; total += weight;
  }
  if (total == 0) return null;
  return Color.fromARGB(255,(r/total).round(),(g/total).round(),(b/total).round());
}

Future<Color?> _coverAccent(List<String> urls, bool online,{LainApi? api,int? trackId}) async {
  try {
    final resolved=online?urls:await localCoverUrls(api,trackId,urls);
    final bytes = await _sharedArtworkLoader.load(resolved, online: online);
    if (bytes == null) return null;
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 16, targetHeight: 16);
    try {
      final frame = await codec.getNextFrame();
      try {
        final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
        return data == null ? null : artworkAccent(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      } finally { frame.image.dispose(); }
    } finally { codec.dispose(); }
  } catch (_) { return null; }
}

/// The player alone samples the existing bounded artwork loader. No polling
/// or repeated decode on position updates; old cover futures cannot set tint.
class ArtworkBackdrop extends StatefulWidget {
  final List<String> urls;
  final bool online;
  final Widget child;
  final LainApi? api;
  final int? trackId;
  const ArtworkBackdrop({super.key, required this.urls, required this.online, required this.child,this.api,this.trackId});
  @override State<ArtworkBackdrop> createState() => _ArtworkBackdropState();
}
class _ArtworkBackdropState extends State<ArtworkBackdrop> {
  Color? _accent;
  int _generation = 0;
  void _load() {
    final generation = ++_generation;
    unawaited(_resolve(generation));
  }
  Future<void> _resolve(int generation) async {
    final color = await _coverAccent(widget.urls, widget.online,api:widget.api,trackId:widget.trackId);
    if (!mounted || generation != _generation || color == _accent) return;
    setState(() => _accent = color);
  }
  @override void initState() { super.initState(); _load(); }
  @override void didUpdateWidget(covariant ArtworkBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.online != widget.online || oldWidget.urls.join('|') != widget.urls.join('|') ||
      oldWidget.api!=widget.api || oldWidget.trackId!=widget.trackId) _load();
  }
  // Keep the backdrop and scrollable child mounted across cover changes.
  // AnimatedContainer interpolates the last tint into the next tint.
  @override Widget build(BuildContext context) => LainBackdrop(accent: _accent, child: widget.child);
}

class TrackArtwork extends StatefulWidget {
  final List<String> urls;
  final bool online;
  final double size;
  final String identity;
  final LainApi? api;
  final int? trackId;
  const TrackArtwork({super.key,required this.urls,required this.online,this.size=48,this.identity='',this.api,this.trackId});
  @override State<TrackArtwork> createState()=>_TrackArtworkState();
}

class _TrackArtworkState extends State<TrackArtwork>{
  Future<Uint8List?>? _future;
  static final _loader=_sharedArtworkLoader;
  String get _cacheKey=>(widget.online?'online:':'local:${widget.trackId}:')+widget.urls.join('|');

  @override void initState(){super.initState();_load();}
  @override void didUpdateWidget(covariant TrackArtwork old){
    super.didUpdateWidget(old);
    if(old.online!=widget.online||old.urls.join('|')!=widget.urls.join('|')||
      old.trackId!=widget.trackId||old.api!=widget.api)_load();
  }
  void _load(){
    final online=widget.online;
    final urls=widget.urls;
    final api=widget.api;
    final id=widget.trackId;
    _future=urls.isEmpty&&(online||api==null||id==null)?null:
      (online?Future.value(urls):localCoverUrls(api,id,urls))
        .then((resolved)=>_loader.load(resolved,online:online));
  }
  Widget fallback(){
    final seed=(widget.identity.isEmpty?widget.urls.join('|'):widget.identity).codeUnits.fold<int>(0,(a,b)=>(a*31+b)&0x7fffffff);
    final hue=(seed%360).toDouble();
    final base=HSVColor.fromAHSV(1,hue,.55,.72).toColor();
    final deep=HSVColor.fromAHSV(1,(hue+55)%360,.65,.25).toColor();
    return DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
      begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[base,deep])),
      child:Stack(fit:StackFit.expand,children:[
        CustomPaint(painter:_MissingCoverPainter(seed)),
        if(widget.size>=100) const Align(alignment:Alignment.bottomCenter,child:Padding(
          padding:EdgeInsets.all(14),child:Text('Нет обложки',
            style:TextStyle(fontSize:12,color:Colors.white70)))),
        Center(child:Icon(widget.online?Icons.cloud_outlined:Icons.music_note_rounded,
          size:widget.size>=100?32:widget.size*.35,color:const Color(0xffefebff))),
      ]));
  }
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


/// Decorative placeholder, never represented as the artist's album artwork.
class _MissingCoverPainter extends CustomPainter {
  final int seed;
  const _MissingCoverPainter(this.seed);
  @override void paint(Canvas canvas,Size size){
    final r=size.shortestSide;
    final center=Offset(size.width*(.25+(seed%5)*.11),size.height*.45);
    final rect=Rect.fromCircle(center:center,radius:r*.7);
    canvas.drawCircle(center,r*.7,Paint()..shader=const RadialGradient(
      colors:[Color(0x70ffffff),Color(0x00ffffff)]).createShader(rect));
    final line=Paint()..style=PaintingStyle.stroke..strokeWidth=r*.008
      ..color=const Color(0x50ffffff);
    for(var i=1;i<=5;i++){
      final rad=r*(.18+i*.105);
      canvas.drawOval(Rect.fromCenter(center:center,width:rad*1.6,height:rad*2.2),line);
    }
  }
  @override bool shouldRepaint(covariant _MissingCoverPainter oldDelegate)=>oldDelegate.seed!=seed;
}
