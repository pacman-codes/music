import 'api.dart';
import 'audius.dart';
import 'audius_radio.dart';
import 'mixed_queue.dart';

/// Session-scoped, bounded mixed radio. Fetching does not modify the active
/// player queue; the caller commits a batch only if this session is still active.
class MixedRadio {
  final LainApi api;
  final int onlinePercent;
  final AudiusRadio _online;
  final _seen=<String,MixedEntry>{};
  final _excludedOnline=<String>{}, _excludedLocal=<int>{};
  final _localPool=<Track>[];
  final _onlinePool=<AudiusTrack>[];
  bool _closed=false,_onlineDone=false,_onlineRankReady=true;
  int _rounds=0,_localEmpty=0;
  static const maxRounds=24;
  bool get exhausted=>_closed||(_rounds>=maxRounds
    ? _localPool.isEmpty&&(!_onlineRankReady||_onlinePool.isEmpty)
    : _onlineDone&&_onlinePool.isEmpty&&_localEmpty>=3&&_localPool.isEmpty);
  bool get onlineUnavailable=>_onlineDone;
  MixedRadio(this.api,{required this.onlinePercent,required List<Track> local,required List<AudiusTrack> online,AudiusRadio? provider}):
    _online=provider??AudiusRadio(api){
    if(onlinePercent<=0||onlinePercent>=100)throw ArgumentError('Mixed share must be between 0 and 100');
    _localPool.addAll(local.where((t)=>t.playable).take(80));
    _onlinePool.addAll(online.take(80));
  }

  void remember(Iterable<MixedEntry> entries){
    for(final e in entries){_seen[e.key]=e;}
    _online.remember(entries.where((e)=>e.online!=null).map((e)=>e.online!));
    _prune();
  }

  void excludeOnline(String id){_excludedOnline.add(id);_online.exclude(id);_prune();}
  void excludeLocal(int id){_excludedLocal.add(id);_prune();}

  void _prune(){
    final names=_seen.values.map((e)=>e.identity).toSet();
    bool blocked(MixedEntry e)=>_seen.containsKey(e.key)||names.contains(e.identity);
    _localPool.removeWhere((t)=>_excludedLocal.contains(t.id)||blocked(MixedEntry.local(t)));
    _onlinePool.removeWhere((t)=>_excludedOnline.contains(t.id)||blocked(MixedEntry.online(t)));
  }

  /// Pull at most one page per source. Reuse unused ranked candidates rather
  /// than throwing them away after every short batch.
  Future<void> fill()async{
    if(_closed||exhausted||_rounds>=maxRounds)return;
    _rounds++;
    _prune();
    if(_localPool.length<8&&_localEmpty<3){
      var added=0;
      try{
        final data=await api.request('GET','/v1/wave',query:{'mode':'balanced'}) as Map;
        if(_closed)return;
        final before=_localPool.length;
        final ids=_localPool.map((t)=>t.id).toSet();
        _localPool.addAll(api.rows(data['results']).where((t)=>t.playable&&ids.add(t.id)).take(80-before));
        _prune();
        added=_localPool.length-before;
      }catch(_){}
      if(_closed)return;
      _localEmpty=added>0?0:_localEmpty+1;
    }
    if(_onlinePool.length<8&&!_onlineDone){
      try{
        final next=await _online.next();
        if(_closed)return;
        final ids=_onlinePool.map((t)=>t.id).toSet();
        _onlinePool.addAll(next.where((t)=>ids.add(t.id)).take(80-_onlinePool.length));
        _prune();
        _onlineDone=_online.exhausted;
      }catch(_){_onlineDone=true;}
      if(_onlineDone)_online.close();
    }
    if(_closed)return;
    // Recheck unused candidates against current decisions before queueing them.
    _onlineRankReady=_onlinePool.isEmpty;
    if(_onlinePool.isNotEmpty){
      try{
        final ranked=await _online.taste.recommend(_onlinePool.take(80).toList());
        if(_closed)return;
        _onlinePool..clear()..addAll(ranked.tracks);
        _prune();
        _onlineRankReady=true;
      }catch(_){_onlineRankReady=false;}
    }
  }

  List<MixedEntry> take(int limit){
    if(_closed||limit<=0)return [];
    _prune();
    return mixTracks(_localPool,_onlineRankReady?_onlinePool:const <AudiusTrack>[],onlinePercent:onlinePercent,limit:limit,exclude:_seen.values);
  }

  void close(){_closed=true;_online.close();_localPool.clear();_onlinePool.clear();}
}
