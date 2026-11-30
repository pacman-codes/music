import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'audius.dart';

/// Public stream lookup, separate from the authenticated LAIN API.
/// Do not store returned URLs: a content node URL may be temporary.
class AudiusStream {
  static const _timeout=Duration(seconds:8);
  static const _maxBytes=16384;

  static Uri? safeNode(dynamic value){
    if(value is! String||value.length>4096)return null;
    final uri=Uri.tryParse(value);
    if(uri==null||uri.scheme!='https'||!uri.hasAuthority||uri.userInfo.isNotEmpty||
      uri.port!=443||uri.hasFragment||uri.path.isEmpty)return null;
    final host=uri.host;
    if(!(host=='audius.co'||host.endsWith('.audius.co')||
      host=='audiusindex.org'||host.endsWith('.audiusindex.org')||
      RegExp(r'^audius-(creator|content)-[0-9]+\.theblueprint\.xyz$').hasMatch(host)))return null;
    return uri;
  }

  /// Use the documented no_redirect mode; fall back to the official endpoint
  /// if this mode is unavailable or the returned node isn't recognized.
  static Future<Uri> resolve(AudiusTrack track,{http.Client? client})async{
    final own=client==null;
    final transport=client??http.Client();
    try{
      final request=http.Request('GET',track.streamUri.replace(queryParameters:{'no_redirect':'true'}))
        ..followRedirects=false
        ..headers['Accept']='application/json';
      final response=await transport.send(request).timeout(_timeout);
      if(response.statusCode!=200){
        await response.stream.listen(null).cancel();
        if([401,403,404,429,451].contains(response.statusCode))throw AudiusHttpError(response.statusCode);
        return track.streamUri;
      }
      final type=(response.headers['content-type']??'').split(';').first.trim().toLowerCase();
      if(type!='application/json'||(response.contentLength??0)>_maxBytes){
        await response.stream.listen(null).cancel();return track.streamUri;
      }
      final bytes=BytesBuilder(copy:false);
      await for(final chunk in response.stream.timeout(_timeout)){
        if(bytes.length+chunk.length>_maxBytes)return track.streamUri;
        bytes.add(chunk);
      }
      final payload=jsonDecode(utf8.decode(bytes.takeBytes()));
      return payload is Map?safeNode(payload['data'])??track.streamUri:track.streamUri;
    }on AudiusHttpError{rethrow;}catch(_){return track.streamUri;}
    finally{if(own)transport.close();}
  }
}
