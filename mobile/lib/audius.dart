import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'artwork_urls.dart';

/// Public metadata only. Never reuse the authenticated LAIN HTTP client.
class AudiusTrack {
  final String id, title, artist, genre;
  final List<String> artwork, thumbnail;
  const AudiusTrack._(this.id, this.title, this.artist, this.genre,{this.artwork=const [],this.thumbnail=const []});
  AudiusTrack withSavedArtwork(dynamic full,dynamic small)=>AudiusTrack._(id,title,artist,genre,
    artwork:List.unmodifiable(ArtworkUrls.safeList(full,online:true)),
    thumbnail:List.unmodifiable(ArtworkUrls.safeList(small,online:true)));
  Uri get streamUri => Uri.https('api.audius.co', '/v1/tracks/$id/stream');
}

class AudiusDiscovery {
  static const genres = ['Drum & Bass', 'Jungle', 'Dubstep', 'Experimental'];
  static const musicGenres = ['Electronic','Rock','Metal','Alternative','Hip-Hop/Rap','Experimental','Punk','Folk','Pop','Ambient','Soundtrack','World','Jazz','Acoustic','Funk','R&B/Soul','Devotional','Classical','Reggae','Country','Blues','Kids','Latin','Lo-Fi','Hyperpop','Dancehall','Techno','Trap','House','Tech House','Deep House','Disco','Electro','Jungle','Progressive House','Hardstyle','Glitch Hop','Trance','Future Bass','Future House','Tropical House','Downtempo','Drum & Bass','Dubstep','Jersey Club','Vaporwave','Moombahton'];
  static final _id = RegExp(r'^[A-Za-z0-9]{1,32}$');
  static const maxBytes = 2 * 1024 * 1024;
  final http.Client _client;
  AudiusDiscovery({http.Client? client}): _client = client ?? http.Client();

  static String _norm(String value) => value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  static bool _truthy(dynamic v) {
    if (v == null || v == false || v == 0 || v == '') return false;
    if (v is Map || v is List) return v.isNotEmpty;
    return true;
  }
  static bool _text(dynamic v) => v is String && v.trim().isNotEmpty && v.length <= 250;

  static List<AudiusTrack> parse(dynamic payload, String? genre) {
    if ((genre!=null&&!musicGenres.contains(genre)) || payload is! Map || payload['data'] is! List) {
      throw const FormatException('Unexpected Audius metadata');
    }
    final ids = <String>{};
    final names = <String>{};
    final results = <AudiusTrack>[];
    for (final raw in (payload['data'] as List).take(20)) {
      if (raw is! Map) continue;
      final id = raw['id'], title = raw['title'], user = raw['user'];
      final artist = user is Map ? user['name'] : null;
      final tag = raw['genre'];
      if (id is! String || !_id.hasMatch(id) || !_text(title) || !_text(artist) ||
          tag is! String || !musicGenres.contains(tag) || (genre!=null&&_norm(tag)!=_norm(genre)) || raw['is_streamable'] != true) continue;
      if (['stream_conditions','streamConditions','is_stream_gated','isStreamGated',
           'is_purchaseable','is_purchasable','is_unlisted','is_delete','is_deleted',
           'access_authorities'].any((key) => _truthy(raw[key]))) continue;
      final t = title as String, a = artist as String;
      final name = _norm(a) + '\u0000' + _norm(t);
      if (ids.contains(id) || names.contains(name)) continue;
      ids.add(id); names.add(name);
      results.add(AudiusTrack._(id, t.trim(), a.trim(), tag,
        artwork:List.unmodifiable(ArtworkUrls.fromAudius(raw['artwork'])),
        thumbnail:List.unmodifiable(ArtworkUrls.fromAudius(raw['artwork'],small:true))));
    }
    return results;
  }

  Future<List<AudiusTrack>> trending(String genre,{int offset=0,String period='week'}) async {
    if (!musicGenres.contains(genre)) throw ArgumentError.value(genre);
    if(offset<0||offset>80||offset%20!=0||!['week','month','year','allTime'].contains(period))throw ArgumentError('Invalid Audius page');
    return _get('/v1/tracks/trending',{'genre':genre,'time':period,'limit':'20',if(offset>0)'offset':'$offset'},genre);
  }

  Future<List<AudiusTrack>> search(String query,{int offset=0})async{
    query=query.trim();
    if(query.length<2||query.length>100||offset<0||offset>80||offset%20!=0)throw ArgumentError('Invalid search');
    return _get('/v1/tracks/search',{'query':query,'limit':'20','offset':'$offset'},null);
  }

  /// Revalidate the public provider record before explicitly replaying a saved ID.
  Future<AudiusTrack?> byId(String id)async{
    if(!_id.hasMatch(id))throw ArgumentError('Invalid Audius ID');
    final rows=await _get('/v1/tracks/$id',{},null,single:true);
    return rows.where((t)=>t.id==id).firstOrNull;
  }

  Future<List<AudiusTrack>> _get(String path,Map<String,String> params,String? genre,{bool single=false})async{
    final request = http.Request('GET', Uri.https('api.audius.co',path,params))
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';
    final response = await _client.send(request).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      throw AudiusHttpError(response.statusCode);
    }
    final bytes = BytesBuilder(copy:false);
    await for (final chunk in response.stream.timeout(const Duration(seconds: 15))) {
      if (bytes.length + chunk.length > maxBytes) throw const FormatException('Audius response too large');
      bytes.add(chunk);
    }
    final payload=jsonDecode(utf8.decode(bytes.takeBytes()));
    if(single&&payload is Map&&payload['data'] is Map){return parse({'data':[payload['data']]},genre);}
    return parse(payload, genre);
  }

  void close() => _client.close();
}

/// A bounded provider queue with a stable, source-native identity.
class AudiusQueue {
  final List<AudiusTrack> tracks;
  final int initial;
  const AudiusQueue._(this.tracks,this.initial);
  factory AudiusQueue.build(List<AudiusTrack> list,{int initial=0}) {
    if(list.isEmpty)throw ArgumentError('Empty Audius queue');
    final target=list[initial.clamp(0,list.length-1).toInt()];
    final seen=<String>{};
    final distinct=list.where((t)=>seen.add(t.id)).take(80).toList();
    var index=distinct.indexWhere((t)=>t.id==target.id);
    if(index<0){
      distinct.removeLast();
      distinct.insert(0,target);
      index=0;
    }
    return AudiusQueue._(List.unmodifiable(distinct),index);
  }
}

class AudiusHttpError implements Exception {
  final int status;
  const AudiusHttpError(this.status);
  bool get stopRequests=>[401,403,429,451].contains(status);
  bool get missingTrack=>status==404||status==410;
  @override String toString()=>'Audius HTTP $status';
}
