import 'dart:async';
import 'api.dart';
import 'audius.dart';
import 'audius_taste.dart';

class AudiusRadioPage {
  final String period;
  final int offset;
  const AudiusRadioPage(this.period,this.offset);
}

/// One traversal of the bounded trending catalog, not an endless replay loop.
class AudiusRadioCursor {
  static const periods=['week','month','year','allTime'];
  int _next=1; // weekly page zero was used to start the radio
  bool get exhausted=>_next>=periods.length*5;
  AudiusRadioPage? take(){
    if(exhausted)return null;
    final value=_next++;
    return AudiusRadioPage(periods[value~/5],(value%5)*20);
  }
}

class AudiusRadio {
  final AudiusTaste taste;
  final AudiusDiscovery discovery;
  final AudiusRadioCursor cursor=AudiusRadioCursor();
  final _ids=<String>{}, _names=<String>{};
  bool _closed=false;
  bool get exhausted=>cursor.exhausted;
  AudiusRadio(LainApi api,{AudiusDiscovery? discovery}):
    taste=AudiusTaste(api),discovery=discovery??AudiusDiscovery();

  static String identity(AudiusTrack track){
    String norm(String text)=>text.trim().toLowerCase().replaceAll(RegExp(r'\s+'),' ');
    return norm(track.artist)+'\u0000'+norm(track.title);
  }

  /// Tracks already queued or manually removed must not be suggested again in this session.
  void remember(Iterable<AudiusTrack> tracks){
    for(final t in tracks){_ids.add(t.id);_names.add(identity(t));}
  }

  /// Also exclude an ID not yet queued (e.g. rejected while a fetch is in flight).
  void exclude(String id)=>_ids.add(id);

  List<AudiusTrack> fresh(Iterable<AudiusTrack> tracks){
    final ids={..._ids},names={..._names};
    return tracks.where((t){
      final name=identity(t);
      if(ids.contains(t.id)||names.contains(name))return false;
      ids.add(t.id);names.add(name);return true;
    }).take(80).toList();
  }

  Future<List<AudiusTrack>> next()async{
    if(_closed)return [];
    final page=cursor.take();
    if(page==null)return [];
    final candidates=<AudiusTrack>[];
    var successful=0;
    for(final genre in AudiusDiscovery.genres){
      if(_closed)return [];
      try{
        candidates.addAll(await discovery.trending(genre,offset:page.offset,period:page.period));
        successful++;
      }on AudiusHttpError catch(e){
        if(e.stopRequests)rethrow;
      }catch(_){}
      if(_closed)return [];
      await Future<void>.delayed(const Duration(milliseconds:500));
    }
    if(_closed)return [];
    if(successful==0)throw StateError('Audius unavailable');
    final pool=fresh(candidates);
    if(pool.isEmpty)return [];
    final result=await taste.recommend(pool);
    if(_closed)return [];
    return fresh(result.tracks).take(20).toList();
  }

  void close(){_closed=true;discovery.close();}
}
