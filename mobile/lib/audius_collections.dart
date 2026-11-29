import 'api.dart';
import 'audius.dart';
import 'audius_taste.dart';

/// Saved metadata is a reference, never proof that the stream is still public.
class SavedAudiusTrack {
  final String id,title,artist,genre,status;
  const SavedAudiusTrack._(this.id,this.title,this.artist,this.genre,this.status);
  static SavedAudiusTrack? parse(dynamic row,String expected){
    if(row is! Map||row['status']!=expected||!AudiusTaste.labels.containsKey(expected))return null;
    final id=row['id'],title=row['title'],artist=row['artist'],genre=row['genre'];
    bool validText(dynamic s)=>s is String&&s.trim().isNotEmpty&&s.length<=250;
    if(id is! String||!RegExp(r'^[A-Za-z0-9]{1,32}$').hasMatch(id)||
      !validText(title)||!validText(artist)||!AudiusDiscovery.musicGenres.contains(genre))return null;
    return SavedAudiusTrack._(id,title as String,artist as String,genre as String,expected);
  }
}
class AudiusCollectionPageData {
  final List<SavedAudiusTrack> tracks;
  final int? nextOffset;
  const AudiusCollectionPageData(this.tracks,this.nextOffset);
}
class AudiusCollections {
  final LainApi api;
  AudiusCollections(this.api);
  static const statuses=['add','maybe','later','interesting','never'];
  Future<Map<String,int>> counts()async{
    final result=await api.request('GET','/v1/audius/collections') as Map;
    final counts={for(final status in statuses)status:0};
    for(final row in result['results'] as List){
      if(row is Map&&counts.containsKey(row['status'])&&row['count'] is int&&
        row['count']>=0&&row['count']<=10000)counts[row['status'] as String]=row['count'] as int;
    }
    return counts;
  }
  Future<AudiusCollectionPageData> page(String status,{int offset=0})async{
    if(!statuses.contains(status)||offset<0||offset>10000)throw ArgumentError('Invalid collection');
    final result=await api.request('GET','/v1/audius/collections/$status',query:{'offset':'$offset','limit':'20'}) as Map;
    final seen=<String>{};
    final rows=(result['results'] as List).take(20).map((r)=>SavedAudiusTrack.parse(r,status))
      .whereType<SavedAudiusTrack>().where((t)=>seen.add(t.id)).toList();
    final next=result['next_offset'];
    return AudiusCollectionPageData(rows,result['has_more']==true&&next is int&&next==offset+20&&next<=10000?next:null);
  }
  Future<void> change(SavedAudiusTrack track,String? status)async{
    if(status==null){await api.request('DELETE','/v1/audius/reactions/'+track.id);return;}
    if(!statuses.contains(status))throw ArgumentError('Invalid reaction');
    await api.request('PUT','/v1/audius/reactions/'+track.id,body:{
      'title':track.title,'artist':track.artist,'genre':track.genre,'status':status,
    });
  }
}
