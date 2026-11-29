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

  Future<AudiusPersonal> recommend(List<AudiusTrack> tracks) async {
    final byId={for(final t in tracks.take(80))t.id:t};
    if(byId.isEmpty)return const AudiusPersonal([],{}, {},0);
    final data=await api.request('POST','/v1/audius/recommend',body:{
      'candidates':[for(final t in byId.values)
        {'id':t.id,'title':t.title,'artist':t.artist,'genre':t.genre}],
    }) as Map;
    if(data['method']!='metadata_affinity_v1')throw const FormatException('Unknown recommendation method');
    final selected=<AudiusTrack>[], reasons=<String,List<String>>{};
    final seen=<String>{};
    for(final row in (data['results'] as List).take(40)){
      if(row is! Map||row['id'] is! String)continue;
      final id=row['id'] as String;
      final track=byId[id];
      if(track==null||!seen.add(id))continue;
      selected.add(track);
      final raw=row['reasons'];
      reasons[id]=raw is List?raw.whereType<String>().take(4).toList():[];
    }
    final decisions=<String,String>{};
    final raw=data['decisions'];
    if(raw is Map){
      for(final entry in raw.entries){
        if(byId.containsKey(entry.key)&&labels.containsKey(entry.value)){
          decisions[entry.key as String]=entry.value as String;
        }
      }
    }
    return AudiusPersonal(selected,decisions,reasons,data['reaction_count'] as int? ?? 0);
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

class AudiusPersonal {
  final List<AudiusTrack> tracks;
  final Map<String,String> decisions;
  final Map<String,List<String>> reasons;
  final int reactionCount;
  const AudiusPersonal(this.tracks,this.decisions,this.reasons,this.reactionCount);
  static const labels={
    'positive_artist_reactions':'Понравились другие треки исполнителя',
    'existing_taste_artist':'Исполнитель в твоём профиле вкуса',
    'preferred_genre':'Жанр с положительными реакциями',
    'unrated':'Ещё не оценён',
    'positive_listening':'По недавним прослушиваниям',
  };
}
