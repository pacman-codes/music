import 'dart:math';
import 'api.dart';
import 'audius.dart';

/// Explicitly separates a library track ID from a public Audius ID.
class MixedEntry {
  final Track? local;
  final AudiusTrack? online;
  const MixedEntry.local(Track track):local=track,online=null;
  const MixedEntry.online(AudiusTrack track):local=null,online=track;
  String get key=>local!=null?'local:'+local!.id.toString():'audius:'+online!.id;
  String get title=>local?.title??online!.title;
  String get artist=>local?.artist??online!.artist;
  bool get isOnline=>online!=null;
  String get identity{
    String norm(String text)=>text.trim().toLowerCase().replaceAll(RegExp(r'\s+'),' ');
    return norm(artist)+'\u0000'+norm(title);
  }
}

/// Target proportion, not a promise when one of the sources has insufficient tracks.
/// The same artist/title in the library takes precedence over an external duplicate.
List<MixedEntry> mixTracks(List<Track> local,List<AudiusTrack> online,{required int onlinePercent,int limit=40,Iterable<MixedEntry> exclude=const []}){
  if(onlinePercent<0||onlinePercent>100||limit<1||limit>80)throw ArgumentError('Invalid mix');
  final keys=exclude.map((e)=>e.key).toSet();
  final names=exclude.map((e)=>e.identity).toSet();
  bool accept(MixedEntry e){
    if(keys.contains(e.key)||names.contains(e.identity))return false;
    keys.add(e.key);names.add(e.identity);return true;
  }
  final a=onlinePercent==100?<MixedEntry>[]:local.where((t)=>t.playable).map(MixedEntry.local).where(accept).take(80).toList();
  final b=onlinePercent==0?<MixedEntry>[]:online.map(MixedEntry.online).where(accept).take(80).toList();
  final result=<MixedEntry>[];
  // Avoid silently turning a 50/50 mix into mostly one source when both are available.
  final target=a.isNotEmpty&&b.isNotEmpty
    ? min(limit,max(2,min(a.length*100~/(100-onlinePercent),b.length*100~/onlinePercent)))
    : limit;
  var li=0,oi=0;
  while(result.length<target){
    final canLocal=li<a.length;
    final canOnline=oi<b.length;
    if(!canLocal&&!canOnline)break;
    final wantOnline=oi*100 < (result.length+1)*onlinePercent-50;
    if(canOnline&&(!canLocal||wantOnline)){result.add(b[oi++]);}
    else{result.add(a[li++]);}
  }
  return result;
}
