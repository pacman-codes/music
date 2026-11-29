/// Public artwork URLs only. Conservative allowlist; never use LAIN credentials.
class ArtworkUrls {
  static bool _audiusHost(String host)=>host=='audius.co'||host.endsWith('.audius.co')||
    host=='audiusindex.org'||host.endsWith('.audiusindex.org')||
    RegExp(r'^audius-(creator|content)-[0-9]+\.theblueprint\.xyz$').hasMatch(host);

  static Uri? _https(dynamic value){
    if(value is! String||value.length>1024)return null;
    final uri=Uri.tryParse(value);
    if(uri==null||uri.scheme!='https'||!uri.hasAuthority||uri.userInfo.isNotEmpty||
      uri.port!=443||uri.hasQuery||uri.hasFragment)return null;
    return uri;
  }

  static Uri? audius(dynamic value){
    final uri=_https(value);
    if(uri==null||!_audiusHost(uri.host)||!RegExp(r'^/(content|ipfs)/[A-Za-z0-9]{10,128}/(150x150|480x480|1000x1000)\.(jpg|jpeg|png|webp)$').hasMatch(uri.path))return null;
    return uri;
  }

  static List<String> fromAudius(dynamic artwork,{bool small=false}){
    if(artwork is! Map)return [];
    final sizes=small?['150x150','480x480','1000x1000']:['480x480','1000x1000','150x150'];
    final mirrors=artwork['mirrors'];
    for(final size in sizes){
      final raw=artwork[size]??artwork['_'+size];
      final original=_https(raw);
      if(original==null)continue;
      final found=<String>{};
      final base=audius(raw);
      if(base!=null)found.add(base.toString());
      if(mirrors is List){
        for(final mirror in mirrors.take(8)){
          final host=_https(mirror);
          if(host==null||!_audiusHost(host.host)||!['','/'].contains(host.path))continue;
          final candidate=audius(original.replace(host:host.host).toString());
          if(candidate!=null)found.add(candidate.toString());
        }
      }
      if(found.isNotEmpty)return found.take(3).toList();
    }
    return [];
  }

  static Uri? album(dynamic value){
    final uri=_https(value);
    if(uri==null||uri.host!='coverartarchive.org'||
      !RegExp(r'^/(release|release-group)/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/front-(250|500)$').hasMatch(uri.path))return null;
    return uri;
  }
  static List<String> safeList(dynamic values,{required bool online}){
    if(values is! List)return [];
    return values.take(3).map(online?audius:album).whereType<Uri>().map((u)=>u.toString()).toSet().toList();
  }
}
