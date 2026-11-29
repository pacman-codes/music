import 'api.dart';
import 'audius.dart';

/// Server-backed, provider-specific taste data; no requests to Audius carry LAIN credentials.
class AudiusTaste {
  final LainApi api;
  AudiusTaste(this.api);
  static const labels = <String,String>{
    'add':'Добавлю','maybe':'Может добавлю','never':'Никогда',
    'later':'Не сейчас','interesting':'Интересно, но слушать не буду',
  };

  Future<Map<String,String>> decisions(List<AudiusTrack> tracks) async {
    final ids=tracks.map((t)=>t.id).toSet().take(20).toList();
    if(ids.isEmpty)return {};
    final result=<String,String>{};
    final data=await api.request('GET','/v1/audius/reactions',
      query:{'ids':ids.join(',')}) as Map;
    for(final row in data['results'] as List) {
      if(row is Map && row['id'] is String && ids.contains(row['id']) && labels.containsKey(row['status'])) {
        result[row['id'] as String]=row['status'] as String;
      }
    }
    return result;
  }

  Future<void> save(AudiusTrack track,String? status) async {
    if(status==null) {
      await api.request('DELETE','/v1/audius/reactions/${track.id}');
      return;
    }
    if(!labels.containsKey(status)) throw ArgumentError.value(status);
    await api.request('PUT','/v1/audius/reactions/${track.id}',body:{
      'title':track.title,'artist':track.artist,'genre':track.genre,'status':status,
    });
  }

  static List<AudiusTrack> rank(List<AudiusTrack> rows,Map<String,String> decisions) {
    final visible=rows.where((t)=>decisions[t.id]!='never'&&decisions[t.id]!='interesting').toList();
    int weight(AudiusTrack t)=>switch(decisions[t.id]) {
      'add'=>2,'maybe'=>1,'later'=>-1,_=>0,
    };
    final position={for(var i=0;i<visible.length;i++)visible[i].id:i};
    visible.sort((a,b){
      final order=weight(b).compareTo(weight(a));
      return order==0?position[a.id]!.compareTo(position[b.id]!):order;
    });
    return visible;
  }
}
