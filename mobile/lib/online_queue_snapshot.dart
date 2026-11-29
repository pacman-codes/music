import 'api.dart';
import 'audius.dart';
import 'mixed_queue.dart';

/// Local-only snapshot. No stream URL, headers, credentials, or report IDs
/// are restored from disk. Radio cursors are deliberately not persisted.
class OnlineQueueSnapshot {
  final String mode;
  final List<MixedEntry> entries;
  final int index,position;
  const OnlineQueueSnapshot._(this.mode,this.entries,this.index,this.position);

  static Map<String,dynamic> encode(String mode,List<MixedEntry> entries,int index,int position,{required bool finished}){
    if(!['audius','mixed'].contains(mode)||entries.isEmpty||entries.length>80||index<0||index>=entries.length){
      throw const FormatException('Invalid queue snapshot');
    }
    return {'version':2,'mode':mode,'index':index,'position_ms':finished?0:position.clamp(0,86400000),
      'entries':[for(final e in entries) e.local!=null
        ?{'source':'local','track':e.local!.toJson()}
        :{'source':'audius','track':{'id':e.online!.id,'title':e.online!.title,'artist':e.online!.artist,'genre':e.online!.genre,if(e.online!.artwork.isNotEmpty)'artwork':e.online!.artwork,if(e.online!.thumbnail.isNotEmpty)'thumbnail':e.online!.thumbnail}}]};
  }

  static OnlineQueueSnapshot decode(Map<String,dynamic> raw){
    if(raw['version']!=2||!['audius','mixed'].contains(raw['mode']))throw const FormatException('Invalid queue version');
    final rows=raw['entries'],index=raw['index'],position=raw['position_ms'],mode=raw['mode'] as String;
    if(rows is! List||rows.isEmpty||rows.length>80||index is! int||index<0||index>=rows.length||
      position is! int||position<0||position>86400000)throw const FormatException('Invalid queue bounds');
    final entries=<MixedEntry>[],seen=<String>{};
    for(final row in rows){
      if(row is! Map||row['track'] is! Map)throw const FormatException('Invalid entry');
      final t=Map<String,dynamic>.from(row['track'] as Map);
      late MixedEntry entry;
      if(row['source']=='local'&&mode=='mixed'){
        final local=Track.fromJson(t);
        if(local.id<=0||!local.playable||local.title.trim().isEmpty||local.artist.trim().isEmpty)throw const FormatException('Invalid local track');
        entry=MixedEntry.local(local);
      }else if(row['source']=='audius'){
        final genre=t['genre'];
        if(genre is! String)throw const FormatException('Invalid genre');
        final parsed=AudiusDiscovery.parse({'data':[{'id':t['id'],'title':t['title'],'user':{'name':t['artist']},'genre':genre,'is_streamable':true}]},genre);
        if(parsed.length!=1)throw const FormatException('Invalid Audius metadata');
        entry=MixedEntry.online(parsed.single.withSavedArtwork(t['artwork'],t['thumbnail']));
      }else{throw const FormatException('Invalid source');}
      if(!seen.add(entry.key))throw const FormatException('Duplicate queue ID');
      entries.add(entry);
    }
    return OnlineQueueSnapshot._(mode,List.unmodifiable(entries),index,position);
  }
}
