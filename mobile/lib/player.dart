import 'dart:async';
import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:flutter/foundation.dart';
import 'api.dart';
import 'cache.dart';
import 'journal.dart';
import 'audius.dart';
import 'audius_stream.dart';
import 'audius_radio.dart';
import 'mixed_queue.dart';
import 'mixed_radio.dart';
import 'online_queue_snapshot.dart';
import 'playback_completion.dart';

class LainPlayer extends BaseAudioHandler {
  final AndroidEqualizer? equalizer;
  late final AudioPlayer engine;
  final changes=ValueNotifier<int>(0);
  final tracks=<Track>[];
  final audiusTracks=<AudiusTrack>[];
  final mixedTracks=<MixedEntry>[];
  bool get mixedMode=>mixedTracks.isNotEmpty;
  MixedRadio? _mixedRadio, _mixedFetching;
  bool _mixedWaiting=false;
  int _mixedNextAt=0;
  String? mixedStatus;
  bool get mixedRadioActive=>_mixedRadio!=null;
  bool get mixedLoading=>_mixedRadio!=null&&identical(_mixedRadio,_mixedFetching);
  MixedEntry? get mixedCurrent=>index>=0&&index<mixedTracks.length?mixedTracks[index]:null;
  AudiusRadio? _radio, _radioFetching;
  bool _radioWaiting=false;
  int _radioNextAt=0;
  String? radioStatus;
  bool get audiusRadioActive=>_radio!=null;
  bool get radioLoading=>_radio!=null&&identical(_radio,_radioFetching);
  bool get audiusMode=>audiusTracks.isNotEmpty;
  AudiusTrack? get audiusCurrent=>mixedMode?mixedCurrent?.online:index>=0&&index<audiusTracks.length?audiusTracks[index]:null;
  bool get hasCurrent=>current!=null||audiusCurrent!=null;
  bool _localWaiting=false;
  final _completion=PlaybackCompletion();
  bool get waitingForRadio=>_radioWaiting||_mixedWaiting||_localWaiting;
  bool _switchingSource=false;
  bool get playbackRequested=>engine.playing||waitingForRadio||_switchingSource;
  final preparing=<int,Track>{};
  LainApi? api;
  AudioCache? cache;
  SessionJournal? journal;
  bool offlineOnly=false;
  bool shareProgress=false;
  bool _publishing=false;
  String? _lastShared;
  String? syncError;
  int _lastSyncTick=0;
  static const shareProgressKey='lain_share_progress';
  bool _restored=false;
  int _resumePosition=0;
  bool _repeatOne=false;
  bool get repeatOne=>_repeatOne;
  double volume=1.0;
  int index=-1;
  String? waveMode;
  String? error;
  bool busy=false;
  bool _filling=false;
  bool _warming=false;
  bool _polling=false;
  int _generation=0;
  Future<void> _tail=Future.value();
  String _playId='';
  int _listened=0;
  int _lastProgress=0;
  int _lastPosition=0;
  final _clock=Stopwatch()..start();
  int _lastTick=0;
  bool _started=false;
  bool _finished=false;
  Track? get current => mixedMode?mixedCurrent?.local:index>=0&&index<tracks.length?tracks[index]:null;
  void changed(){changes.value++;}
  LainPlayer({bool enableAndroidEq=false}):equalizer=enableAndroidEq?AndroidEqualizer():null{
    final effect=equalizer;
    engine=AudioPlayer(audioPipeline:effect==null?null:AudioPipeline(androidAudioEffects:[effect]));
    engine.playbackEventStream.listen((_){_publish();_scheduleCompletion();},onError:(Object e){error='Ошибка воспроизведения';changed();});
    engine.playerStateStream.listen((state){
      _publish();
      _scheduleCompletion();
    });
    engine.durationStream.listen((d){
      final item=mediaItem.value;
      if(item!=null&&d!=null)mediaItem.add(item.copyWith(duration:d));
    });
    engine.positionStream.listen(_tick);
    Timer.periodic(const Duration(seconds:5),(_){
      _scheduleCompletion();
      if(api!=null&&!busy){
        if(!offlineOnly)unawaited(journal?.flush()??Future<void>.value());
        if(shareProgress&&!offlineOnly&&!_restored&&engine.playing&&_clock.elapsedMilliseconds-_lastSyncTick>=15000){
          _lastSyncTick=_clock.elapsedMilliseconds;unawaited(publishCheckpoint(quiet:true));
        }
        if(audiusMode&&(engine.playing||_radioWaiting))unawaited(_refillAudius());
        if(mixedMode&&(engine.playing||_mixedWaiting))unawaited(_refillMixed());
        if(!_restored&&(hasCurrent||waveMode!=null)){
          _persist();
          if(!offlineOnly){unawaited(_poll());unawaited(_refill());unawaited(_warm());}
        }
      }
    });
  }
  PlaybackAttempt get _attempt=>(_generation,index,_playId);
  void _scheduleCompletion(){
    final scheduled=_completion.schedule(_attempt,busy:busy,finished:_finished,
      playing:engine.playing,completed:engine.processingState==ProcessingState.completed,
      hasCurrent:hasCurrent);
    if(scheduled==null)return;
    unawaited(_serial(()async{
      if(_completion.claim(scheduled,_attempt,finished:_finished,
          playing:engine.playing,completed:engine.processingState==ProcessingState.completed)){
        await _advance('complete');
      }
    }));
  }
  Future<void> _serial(Future<void> Function() task){
    final next=_tail.then((_)async{
      busy=true;changed();
      try{await task();error=null;}catch(e){error=e is ApiError?e.toString():e is AudiusHttpError?'Audius: HTTP ${e.status}. Поток недоступен.':e is AudiusStreamFailure?'Поток Audius недоступен: ${e.detail}':e is FormatException&&e.message=='Audius stream unavailable'?'Поток Audius недоступен. Попробуй следующий трек.':e is FormatException&&e.message=='Switch to local playback first'?'Сначала включи локальную музыку.':'Не удалось выполнить действие';}
      finally{busy=false;_publish();_persist();_scheduleCompletion();}
    });
    _tail=next;
    return next;
  }
  Future<void> attach(LainApi client,AudioCache storage) => _serial(()async{
    api=client;cache=storage;_generation++;
    storage.protectedIds=()=>{if(current!=null)current!.id};
    journal=await SessionJournal.open(storage.durable,client);
    try{shareProgress=await Sessions.storage.read(key:shareProgressKey)=='true';}catch(_){}
    final data=await journal!.readQueue();
    if(data!=null){
      try{
        if(data['version']==2){
          final snapshot=OnlineQueueSnapshot.decode(data);
          _resetAudiusRadio();tracks.clear();audiusTracks.clear();mixedTracks.clear();preparing.clear();
          if(snapshot.mode=='mixed'){mixedTracks.addAll(snapshot.entries);}
          else{audiusTracks.addAll(snapshot.entries.map((e)=>e.online!));}
          index=snapshot.index;offlineOnly=false;waveMode=null;
          _restored=true;_finished=false;_resumePosition=snapshot.position;
          _playId='';_listened=0;_started=false;
          final local=current;
          mediaItem.add(local!=null?item(local):audiusItem(audiusCurrent!));_syncQueue();
          return;
        }
        final rows=client.rows(data['tracks']).where((t)=>t.id>0&&t.playable).take(1000).toList();
        final idx=data['index'] as int;
        if(idx>=0&&idx<rows.length){
          tracks..clear()..addAll(rows);index=idx;
          offlineOnly=data['offline']==true;
          final mode=data['wave'];
          waveMode=!offlineOnly&&['balanced','discover','favorites'].contains(mode)?mode as String:null;
          _resumePosition=data['finished']==true?0:(data['position_ms'] as int).clamp(0,86400000).toInt();
          _restored=true;_finished=false;mediaItem.add(item(rows[idx]));_syncQueue();
        }
      }catch(_){}
    }
  });
  Future<void> setShareProgress(bool value)async{
    await Sessions.storage.write(key:shareProgressKey,value:value?'true':'false');
    shareProgress=value;_lastShared=null;changed();
  }
  Future<bool> publishCheckpoint({bool quiet=false})async{
    final client=api;
    if(client==null||mixedMode||current==null||_publishing||offlineOnly||index>=1000)return false;
    final snapshot=<String,dynamic>{'track_ids':tracks.take(1000).map((t)=>t.id).toList(),
      'index':index,'position_ms':(_finished?0:displayedPosition).clamp(0,86400000),'wave':waveMode};
    final fingerprint=snapshot.toString();
    if(quiet&&fingerprint==_lastShared)return true;
    _publishing=true;
    try{
      await client.request('PUT','/v1/checkpoint',body:snapshot);
      if(api==client){_lastShared=fingerprint;syncError=null;}
      return true;
    }catch(e){if(api==client)syncError=e is ApiError?e.toString():'Не удалось сохранить позицию';return false;}
    finally{_publishing=false;changed();}
  }
  Future<void> clearCheckpoint()async{
    final client=api;if(client==null)return;
    await setShareProgress(false);
    // Wait for the in-flight write before deletion, so it cannot resurrect the checkpoint.
    final deadline=DateTime.now().add(const Duration(seconds:25));
    while(_publishing&&DateTime.now().isBefore(deadline)){await Future<void>.delayed(const Duration(milliseconds:100));}
    if(_publishing)throw const ApiError(0);
    await client.request('DELETE','/v1/checkpoint');
    _lastShared=null;changed();
  }
  Future<bool> restoreCheckpoint(Map<String,dynamic> data)async{
    final client=api;if(client==null)return false;
    var applied=false;
    await _serial(()async{
      final rows=client.rows(data['results']);
      final idx=data['index'] as int;
      if(rows.isEmpty||rows.length>1000||idx<0||idx>=rows.length||rows.any((t)=>!t.playable))throw const FormatException('Invalid checkpoint');
      _finish('stop');await engine.stop();
      _generation++;_resetAudiusRadio();audiusTracks.clear();mixedTracks.clear();preparing.clear();offlineOnly=false;
      tracks..clear()..addAll(rows);index=idx;
      final mode=data['wave'];waveMode=['balanced','discover','favorites'].contains(mode)?mode as String:null;
      _resumePosition=(data['position_ms'] as int).clamp(0,86400000).toInt();
      _restored=true;_finished=false;_playId='';_listened=0;_started=false;
      mediaItem.add(item(rows[idx]));_syncQueue();applied=true;
    });
    return applied;
  }
  int get displayedPosition=>_restored?_resumePosition:engine.position.inMilliseconds;
  void _persist(){
    final j=journal;
    if(j==null)return;
    if(mixedMode||audiusMode){
      if(!hasCurrent)return;
      final entries=mixedMode?List<MixedEntry>.of(mixedTracks):audiusTracks.map(MixedEntry.online).toList();
      unawaited(j.saveOnlineQueue(mixedMode?'mixed':'audius',entries,index,displayedPosition,finished:_finished).catchError((Object _){}));
      return;
    }
    unawaited(j.saveQueue(List.of(tracks),index,displayedPosition,waveMode,offline:offlineOnly,
      finished:_finished).catchError((Object _){}));
  }
  Future<void> startOffline(List<Track> list,{int initial=0})async{
    final storage=cache;
    if(storage==null)return;
    final ready=<Track>[];
    for(final t in list.take(1000)){
      if(await storage.hasOffline(t.id))ready.add(t.ready());
    }
    final target=initial>=0&&initial<list.length?list[initial].id:null;
    final selected=target==null?0:ready.indexWhere((t)=>t.id==target);
    await start(ready,initial:max(0,selected),offline:true);
  }
  Future<void> toggleRepeat()=>_serial(()async{
    _repeatOne=!_repeatOne;
  });
  Future<void> setVolume(double value)async{
    volume=value.clamp(0,1).toDouble();
    await engine.setVolume(volume);changed();
  }
  MediaItem item(Track t)=>MediaItem(id:'${t.id}',title:t.title,artist:t.artist);
  MediaItem audiusItem(AudiusTrack t)=>MediaItem(id:'audius:${t.id}',title:t.title,artist:t.artist,album:'Audius');
  void _publish(){
    final state=engine.processingState;
    playbackState.add(PlaybackState(
      controls:[MediaControl.skipToPrevious,playbackRequested?MediaControl.pause:MediaControl.play,MediaControl.skipToNext,MediaControl.stop],
      systemActions:const {MediaAction.seek},
      androidCompactActionIndices:const [0,1,2],
      processingState:waitingForRadio||_switchingSource?AudioProcessingState.buffering:switch(state){
        ProcessingState.idle=>AudioProcessingState.idle,
        ProcessingState.loading=>AudioProcessingState.loading,
        ProcessingState.buffering=>AudioProcessingState.buffering,
        ProcessingState.ready=>AudioProcessingState.ready,
        ProcessingState.completed=>AudioProcessingState.completed,
      },
      playing:playbackRequested,updatePosition:engine.position,
      bufferedPosition:engine.bufferedPosition,speed:engine.speed,
      queueIndex:index>=0?index:null,
      repeatMode:_repeatOne?AudioServiceRepeatMode.one:AudioServiceRepeatMode.none));
    changed();
  }
  void _syncQueue(){queue.add(mixedMode?mixedTracks.map((e)=>e.local!=null?item(e.local!):audiusItem(e.online!)).toList():audiusMode?audiusTracks.map(audiusItem).toList():tracks.map(item).toList());changed();}
  void _tick(Duration p){
    final now=_clock.elapsedMilliseconds;
    final delta=p.inMilliseconds-_lastPosition,wall=now-_lastTick;
    if(!busy&&!_finished&&hasCurrent&&engine.playing&&engine.processingState==ProcessingState.ready
       &&wall>0&&wall<2000&&delta>0&&delta<=wall+300){
      _listened+=min(delta,wall);
      if(!_started&&_listened>=2000){_started=true;_lastProgress=_listened;_report('start');}
      if(_started&&_listened-_lastProgress>=30000){_lastProgress=_listened;_report('progress');}
    }
    _lastTick=now;_lastPosition=p.inMilliseconds;
  }
  void _report(String event){
    final t=current,online=audiusCurrent,client=api;
    if(!hasCurrent||client==null||_playId.isEmpty||_listened<2000)return;
    final id=_playId,elapsed=_listened,duration=engine.duration?.inMilliseconds;
    final j=journal;
    if(online!=null){
      if(j!=null)unawaited(j.reportAudius(online,id,event,elapsed,duration).catchError((Object _){}));
      return;
    }
    if(t==null)return;
    if(j!=null){unawaited(j.report(t,id,event,elapsed,duration,send:!offlineOnly).catchError((Object _){}));}
    else{unawaited(client.report(t,id,event,elapsed,duration).catchError((Object _){}));}
  }
  void _finish(String event){if(!_finished){_finished=true;_report(event);}}
  String _newId(){
    final random=Random.secure();
    return List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  }
  Future<void> start(List<Track> list,{int initial=0,bool offline=false})=>_serial(()async{
    final ready=list.where((t)=>t.playable).take(1000).toList();
    if(ready.isEmpty)throw const ApiError(404);
    _finish('stop');await engine.stop();
    _generation++;_resetAudiusRadio();audiusTracks.clear();mixedTracks.clear();waveMode=null;preparing.clear();offlineOnly=offline;_restored=false;_resumePosition=0;
    tracks..clear()..addAll(ready);_syncQueue();
    await _load(initial.clamp(0,ready.length-1).toInt());
  });
  Future<void> enqueueNext(Track track)=>_serial(()async{
    if(mixedMode){
      if(!track.playable||mixedTracks.length>=80)throw const ApiError(404);
      final entry=MixedEntry.local(track);
      if(!mixedTracks.any((e)=>e.key==entry.key||e.identity==entry.identity)){mixedTracks.insert(index+1,entry);_mixedRadio?.remember([entry]);_syncQueue();}
      return;
    }
    if(audiusMode)throw const FormatException('Switch to local playback first');
    if(!track.playable||offlineOnly&&await cache?.hasOffline(track.id)!=true)throw const ApiError(404);
    if(tracks.length>=1000)throw const FormatException('Queue full');
    if(current==null){
      tracks..clear()..add(track);_syncQueue();await _load(0);return;
    }
    tracks.insert(index+1,track);
    _syncQueue();
    unawaited(_warm());
  });
  Future<void> editUpcoming(int position,int expectedId,int delta)=>_serial(()async{
    if(position<=index||position>=tracks.length||tracks[position].id!=expectedId)return;
    if(delta==0){tracks.removeAt(position);}
    else if(delta==-1||delta==1){
      final target=position+delta;
      if(target<=index||target>=tracks.length)return;
      final track=tracks[position];tracks[position]=tracks[target];tracks[target]=track;
    }
    _syncQueue();unawaited(_warm());
  });
  Future<void> startWave(String mode)=>_serial(()async{
    final client=api;if(client==null)return;
    final data=await client.wave(mode);
    _finish('stop');await engine.stop();
    _generation++;_resetAudiusRadio();audiusTracks.clear();mixedTracks.clear();waveMode=mode;preparing.clear();offlineOnly=false;_restored=false;_resumePosition=0;
    tracks..clear()..addAll(client.rows(data['results']).where((t)=>t.playable));
    for(final t in client.rows(data['preparing'])){preparing[t.id]=t;}
    index=-1;mediaItem.add(null);_syncQueue();
    if(tracks.isNotEmpty){await _load(0);}
    else if(preparing.isEmpty){throw const ApiError(404);}
    else {_localWaiting=true;_publish();unawaited(_poll());}
  });
  /// Use the same audio engine and system media controls, but never treat
  /// a public provider ID as a local DB track or pass LAIN headers to Audius.
  Future<void> startMixedEntries(List<MixedEntry> entries)=>_serial(()async{
    if(api==null)throw const ApiError(401);
    final seen=<String>{};
    final plan=entries.where((e)=>(e.local?.playable??true)&&seen.add(e.key)).take(80).toList();
    if(plan.isEmpty)throw const ApiError(404);
    _finish('stop');await engine.stop();
    _generation++;_resetAudiusRadio();tracks.clear();audiusTracks.clear();
    mixedTracks..clear()..addAll(plan);
    waveMode=null;preparing.clear();offlineOnly=false;_restored=false;_resumePosition=0;
    index=-1;mediaItem.add(null);_syncQueue();
    await _loadMixed(0);
  });
  Future<void> removeUpcomingLocal(int id)=>_serial(()async{
    _mixedRadio?.excludeLocal(id);
    if(mixedMode){for(var i=mixedTracks.length-1;i>index;i--){if(mixedTracks[i].local?.id==id)mixedTracks.removeAt(i);}}
    else{for(var i=tracks.length-1;i>index;i--){if(tracks[i].id==id)tracks.removeAt(i);}}
    _syncQueue();
  });
  Future<void> startMixed(List<AudiusTrack> online,{required int onlinePercent,bool radio=false})=>_serial(()async{
    final client=api;
    if(client==null)throw const ApiError(401);
    final data=await client.request('GET','/v1/wave',query:{'mode':'balanced'}) as Map;
    final local=client.rows(data['results']);
    final plan=mixTracks(local,online,onlinePercent:onlinePercent);
    if(plan.isEmpty)throw const ApiError(404);
    _finish('stop');await engine.stop();
    _generation++;_resetAudiusRadio();tracks.clear();audiusTracks.clear();
    mixedTracks..clear()..addAll(plan);
    if(radio&&onlinePercent>0&&onlinePercent<100){_mixedRadio=MixedRadio(client,onlinePercent:onlinePercent,local:local,online:online)..remember(plan);}
    waveMode=null;preparing.clear();offlineOnly=false;_restored=false;_resumePosition=0;
    index=-1;mediaItem.add(null);_syncQueue();
    await _loadMixed(0);
  });
  // A transient engine idle during source replacement must never stop the
  // Android media service while the screen is locked.
  Future<void> _switchSource(Future<void> Function() task)async{
    _switchingSource=true;_publish();
    try{await task();}catch(_){
      _finished=true;
      try{await engine.stop();}catch(_){}
      rethrow;
    }finally{_switchingSource=false;_publish();}
  }
  Future<void> _loadMixed(int next,{int position=0})=>_switchSource(()async{
    if(next<0||next>=mixedTracks.length)return;
    // At natural completion, replace the source without releasing the native player.
    if(engine.processingState!=ProcessingState.completed)await engine.stop();
    index=next;_mixedWaiting=false;_finished=false;_restored=false;_resumePosition=0;
    if(_mixedRadio!=null&&index>30){mixedTracks.removeRange(0,index-10);index=10;_syncQueue();}
    final entry=mixedTracks[index];
    if(entry.local!=null){await _loadLocalSource(entry.local!,position);}
    else{_playId='';_listened=0;_started=false;await _loadOnlineSource(entry.online!,position:position);}
    unawaited(_refillMixed());unawaited(_warm());
  });
  Future<void> _refillMixed()async{
    final radio=_mixedRadio;
    if(radio==null||identical(_mixedFetching,radio)||mixedTracks.length-index>6||_clock.elapsedMilliseconds<_mixedNextAt)return;
    _mixedFetching=radio;_mixedNextAt=_clock.elapsedMilliseconds+15000;mixedStatus=null;changed();
    final generation=_generation;
    try{
      await radio.fill();
      if(generation!=_generation||!identical(_mixedRadio,radio))return;
      await _serial(()async{
        if(generation!=_generation||!identical(_mixedRadio,radio))return;
        final fresh=radio.take(min(20,max(0,80-mixedTracks.length)));
        radio.remember(fresh);mixedTracks.addAll(fresh);_syncQueue();
        unawaited(_warm());
        if(radio.exhausted){radio.close();_mixedRadio=null;mixedStatus='Новые треки без повторов закончились.';}
        else if(radio.onlineUnavailable){mixedStatus='Audius недоступен или исчерпан; используются оставшиеся треки.';}
        if(_mixedWaiting&&_finished&&index+1<mixedTracks.length){await _loadMixed(index+1);}
        else if(_mixedRadio==null){_mixedWaiting=false;}
      });
    }catch(_){
      if(generation==_generation&&identical(_mixedRadio,radio)){
        radio.close();_mixedRadio=null;_mixedWaiting=false;mixedStatus='Не удалось пополнить смешанную волну.';
      }
    }finally{if(identical(_mixedFetching,radio))_mixedFetching=null;_publish();}
  }
  Future<void> removeUpcomingMixed(String key)=>_serial(()async{
    final pos=mixedTracks.indexWhere((e)=>e.key==key);
    if(pos>index){mixedTracks.removeAt(pos);_syncQueue();}
  });
  Future<void> startAudius(List<AudiusTrack> list,{int initial=0,bool radio=false})=>_serial(()async{
    final client=api;
    if(client==null||list.isEmpty)throw const ApiError(404);
    final planned=AudiusQueue.build(list,initial:initial);
    _finish('stop');await engine.stop();
    _generation++;_resetAudiusRadio();waveMode=null;preparing.clear();offlineOnly=false;
    _restored=false;_resumePosition=0;_playId='';_started=false;_listened=0;
    tracks.clear();mixedTracks.clear();audiusTracks..clear()..addAll(planned.tracks);
    if(radio){_radio=AudiusRadio(client)..remember(planned.tracks);}
    index=-1;mediaItem.add(null);_syncQueue();
    await _loadAudius(planned.initial);
  });
  Future<void> _loadAudius(int next,{int position=0})=>_switchSource(()async{
    if(next<0||next>=audiusTracks.length)return;
    if(engine.processingState!=ProcessingState.completed)await engine.stop();
    index=next;_radioWaiting=false;_finished=false;_restored=false;_resumePosition=0;
    if(_radio!=null&&index>30){audiusTracks.removeRange(0,index-10);index=10;_syncQueue();}
    await _loadOnlineSource(audiusTracks[index],position:position);
    unawaited(_refillAudius());
  });
  Future<void> _loadOnlineSource(AudiusTrack t,{int position=0})async{
    _playId=_newId();_listened=0;_lastProgress=0;_started=false;_lastPosition=0;_lastTick=_clock.elapsedMilliseconds;
    final tag=audiusItem(t);
    mediaItem.add(tag);
    final generation=_generation;
    final uri=await AudiusStream.resolve(t);
    try{
      await engine.setAudioSource(AudioSource.uri(uri,tag:tag),initialPosition:Duration(milliseconds:position))
        .timeout(const Duration(seconds:20));
    }catch(_){
      // A stale or unreachable content node may fail independently of the API.
      if(uri==t.streamUri)throw AudiusStreamFailure(await AudiusStream.probe(uri));
      try{
        await engine.setAudioSource(AudioSource.uri(t.streamUri,tag:tag),initialPosition:Duration(milliseconds:position))
          .timeout(const Duration(seconds:20));
      }catch(_){throw AudiusStreamFailure(await AudiusStream.probe(uri));}
    }
    _lastPosition=position;_lastTick=_clock.elapsedMilliseconds;
    unawaited(engine.play().catchError((Object _){
      if(generation==_generation&&audiusCurrent?.id==t.id){
        error='Поток Audius недоступен';changed();
      }
    }));
    _publish();
  }
  void _resetAudiusRadio(){
    _localWaiting=false;
    _radio?.close();_radio=null;_radioWaiting=false;_radioNextAt=0;radioStatus=null;
    _mixedRadio?.close();_mixedRadio=null;_mixedWaiting=false;_mixedNextAt=0;mixedStatus=null;
  }
  Future<void> _refillAudius()async{
    final radio=_radio;
    if(radio==null||identical(_radioFetching,radio)||audiusTracks.length-index>6||_clock.elapsedMilliseconds<_radioNextAt)return;
    _radioFetching=radio;_radioNextAt=_clock.elapsedMilliseconds+15000;radioStatus=null;changed();
    final generation=_generation;
    try{
      final next=await radio.next();
      if(generation!=_generation||!identical(_radio,radio))return;
      await _serial(()async{
        if(generation!=_generation||!identical(_radio,radio))return;
        final fresh=radio.fresh(next).take(max(0,80-audiusTracks.length)).toList();
        radio.remember(fresh);audiusTracks.addAll(fresh);_syncQueue();
        if(radio.exhausted){radio.close();_radio=null;radioStatus='Каталог исчерпан. Новых треков без повторов пока нет.';}
        if(_radioWaiting&&_finished&&index+1<audiusTracks.length){await _loadAudius(index+1);}
        else if(_radio==null){_radioWaiting=false;}
      });
    }catch(_){
      if(generation==_generation&&identical(_radio,radio)){
        radio.close();_radio=null;_radioWaiting=false;radioStatus='Не удалось пополнить волну Audius. Запусти её снова позже.';
      }
    }finally{if(identical(_radioFetching,radio))_radioFetching=null;_publish();}
  }
  Future<void> removeUpcomingAudius(String id)=>_serial(()async{
    _radio?.exclude(id);_mixedRadio?.excludeOnline(id);
    if(mixedMode){for(var i=mixedTracks.length-1;i>index;i--){if(mixedTracks[i].online?.id==id)mixedTracks.removeAt(i);}_syncQueue();return;}
    for(var i=audiusTracks.length-1;i>index;i--){if(audiusTracks[i].id==id)audiusTracks.removeAt(i);}
    _syncQueue();
  });
  Future<void> _load(int next,{int position=0})=>_switchSource(()async{
    if(api==null||next<0||next>=tracks.length)return;
    _localWaiting=false;
    if(engine.processingState!=ProcessingState.completed)await engine.stop();
    index=next;
    if(waveMode!=null&&index>30){tracks.removeRange(0,index-10);index=10;_syncQueue();}
    await _loadLocalSource(tracks[index],position);
  });
  Future<void> _loadLocalSource(Track t,int position)async{
    final client=api;if(client==null)return;
    _playId=_newId();_listened=0;_lastProgress=0;_started=false;_finished=false;_lastPosition=0;_lastTick=_clock.elapsedMilliseconds;
    mediaItem.add(item(t));
    final quality=cache?.quality??'original';
    final file=await cache?.find(t.id,representation:quality);
    if(offlineOnly&&(file==null||await cache?.hasOffline(t.id)!=true))throw const ApiError(404);
    if(file==null&&quality=='economy'){
      final data=await client.request('POST','/v1/media/prepare',body:{'track_ids':[t.id]}) as Map;
      final rows=data['results'] as List;
      if(rows.isEmpty||rows.first['economy_state']!='ready')throw const ApiError(425);
    }
    await engine.setAudioSource(file!=null?AudioSource.file(file.path,tag:item(t)):
      AudioSource.uri(client.uri('/v1/tracks/${t.id}/audio',{'quality':quality}),headers:client.headers,tag:item(t)),
      initialPosition:Duration(milliseconds:position)).timeout(const Duration(seconds:25));
    _restored=false;_resumePosition=0;_lastPosition=position;_lastTick=_clock.elapsedMilliseconds;
    unawaited(engine.play().catchError((Object _){error='Аудио недоступно';changed();}));
    _publish();_persist();if(!offlineOnly){unawaited(_warm());unawaited(_refill());}
  }
  /// Only skip a confirmed missing provider track. Network and access errors
  /// stop the advance; do not loop through the catalog during a provider outage.
  Future<void> _advanceAvailable({required bool mixed})async{
    var missed=0;
    while(index+1<(mixed?mixedTracks.length:audiusTracks.length)){
      final next=index+1;
      try{
        if(mixed){await _loadMixed(next);}
        else{await _loadAudius(next);}
        if(missed>0){
          if(mixed){mixedStatus='Пропущено недоступных треков Audius: $missed.';}
          else{radioStatus='Пропущено недоступных треков Audius: $missed.';}
        }
        return;
      }on AudiusHttpError catch(e){
        if(!e.missingTrack||index+1>=(mixed?mixedTracks.length:audiusTracks.length)||++missed>=3)rethrow;
      }
    }
  }
  Future<void> _advance(String outcome)async{
    if(mixedMode){
      if(outcome=='complete'&&_finished)return;
      _finish(outcome);
      if(outcome=='complete'&&_repeatOne){await _loadMixed(index);return;}
      if(index+1<mixedTracks.length){await _advanceAvailable(mixed:true);return;}
      _mixedWaiting=_mixedRadio!=null;
      if(_mixedWaiting)_publish();
      await engine.stop();
      if(_mixedWaiting)unawaited(_refillMixed());
      return;
    }
    if(audiusMode){
      if(audiusCurrent==null)return;
      if(outcome=='complete'&&_finished)return;
      _finish(outcome);
      if(outcome=='complete'&&_repeatOne){await _loadAudius(index);return;}
      if(index+1<audiusTracks.length){await _advanceAvailable(mixed:false);return;}
      _radioWaiting=_radio!=null;
      if(_radioWaiting)_publish();
      await engine.stop();
      if(_radioWaiting)unawaited(_refillAudius());
      return;
    }
    if(current==null||(outcome=='complete'&&_finished))return;
    _finish(outcome);
    if(outcome=='complete'&&_repeatOne){await _load(index);return;}
    if(index+1<tracks.length){await _load(index+1);return;}
    _localWaiting=waveMode!=null;
    if(_localWaiting)_publish();
    await engine.stop();
    if(_localWaiting){unawaited(_refill());}
  }
  @override Future<void> play()=>_serial(()async{
    if(mixedMode){if(_restored){await _resumeOnlineQueue(mixed:true);return;}if(_finished&&index+1<mixedTracks.length){await _loadMixed(index+1);return;}if(_finished&&_mixedRadio!=null){_mixedWaiting=true;unawaited(_refillMixed());changed();return;}if(_finished||engine.processingState==ProcessingState.idle){await _loadMixed(index);return;}unawaited(engine.play().catchError((Object _){error='Аудио недоступно';changed();}));return;}
    if(audiusMode){
      if(audiusCurrent==null)return;
      if(_restored){await _resumeOnlineQueue(mixed:false);return;}
      if(_finished&&index+1<audiusTracks.length){await _loadAudius(index+1);return;}
      if(_finished&&_radio!=null){_radioWaiting=true;unawaited(_refillAudius());changed();return;}
      if(_finished||engine.processingState==ProcessingState.idle){await _loadAudius(index);return;}
      unawaited(engine.play().catchError((Object _){error='Поток Audius недоступен';changed();}));return;
    }
    if(current==null&&waveMode==null)return;
    if(_restored){await _load(index,position:_resumePosition);return;}
    if(waveMode!=null&&(_finished||index<0)){
      if(index+1<tracks.length){await _load(index+1);return;}
      _localWaiting=true;unawaited(_refill());unawaited(_poll());return;
    }
    if(_finished){await _load(index);return;}
    if(engine.processingState==ProcessingState.idle){await _load(index);return;}
    unawaited(engine.play().catchError((Object _){error='Аудио недоступно';changed();}));
  });
  Future<void> _resumeOnlineQueue({required bool mixed})async{
    final position=_resumePosition;
    try{
      if(mixed){await _loadMixed(index,position:position);}
      else{await _loadAudius(index,position:position);}
    }catch(_){
      // A temporary network error must not discard the restored position.
      _restored=true;_finished=false;_resumePosition=position;
      rethrow;
    }
  }
  @override Future<void> pause()=>_serial(()async{
    _radioWaiting=false;_mixedWaiting=false;_localWaiting=false;
    await engine.pause();
    if(_started&&!_finished&&_listened>_lastProgress){_lastProgress=_listened;_report('progress');}
    if(shareProgress&&!offlineOnly&&!_restored)unawaited(publishCheckpoint(quiet:true));
  });
  @override Future<void> seek(Duration p)=>_serial(()async{
    if(_restored){_resumePosition=p.inMilliseconds;return;}
    await engine.seek(p);_lastPosition=p.inMilliseconds;_lastTick=_clock.elapsedMilliseconds;
  });
  @override Future<void> skipToNext()=>_serial(()=>_advance('skip'));
  @override Future<void> skipToPrevious()=>_serial(()async{
    if(mixedMode){_finish('stop');await _loadMixed(max(0,index-1));return;}
    if(audiusMode){_finish('stop');await _loadAudius(max(0,index-1));return;}
    if(current==null)return;
    _finish('stop');await _load(max(0,index-1));
  });
  @override Future<void> skipToQueueItem(int i)=>_serial(()async{
    if(mixedMode){if(i>=0&&i<mixedTracks.length){_finish('stop');await _loadMixed(i);}return;}
    if(audiusMode){if(i>=0&&i<audiusTracks.length){_finish('stop');await _loadAudius(i);}return;}
    if(i<0||i>=tracks.length)return;
    _finish('stop');await _load(i);
  });
  @override Future<void> stop()=>_serial(()async{
    _finish('stop');await engine.stop();
    _resetAudiusRadio();waveMode=null;preparing.clear();_generation++;offlineOnly=false;_restored=false;_resumePosition=0;
    tracks.clear();audiusTracks.clear();mixedTracks.clear();index=-1;mediaItem.add(null);_syncQueue();
    await super.stop();
  });
  Future<void> _warm() async {
    if(audiusMode||offlineOnly||_restored||_warming||busy&&!hasCurrent)return;
    _warming=true;
    final generation=_generation;
    try{
      final local=cache;
      if(local==null)return;
      // Warm only upcoming library audio, never download external Audius streams.
      final next=mixedMode
        ? mixedTracks.skip(max(0,index+1)).take(local.warmCount).map((e)=>e.local).whereType<Track>().toList()
        : tracks.skip(max(0,index+1)).take(local.warmCount).toList();
      if(local.quality=='economy'&&next.isNotEmpty){
        try{await api?.request('POST','/v1/media/prepare',body:{'track_ids':next.map((t)=>t.id).toList()});}catch(_){}
      }
      for(final t in next){
        if(generation!=_generation)break;
        await local.fetch(t,protected:{if(current!=null)current!.id,...next.map((x)=>x.id)});
      }
    }catch(_){}finally{_warming=false;}
  }
  Future<void> _refill() async {
    final client=api,mode=waveMode;
    if(client==null||mode==null||offlineOnly||_restored||_filling||tracks.length-index>5)return;
    _filling=true;
    final generation=_generation;
    try{
      final data=await client.wave(mode);
      if(generation!=_generation)return;
      final blocked=tracks.skip(max(0,index-9)).map((t)=>t.id).toSet();
      final ready=client.rows(data['results']).where((t)=>t.playable).toList();
      final next=ready.where((t)=>!blocked.contains(t.id)).toList();
      if(next.isEmpty&&_finished&&ready.isNotEmpty){next.addAll(ready);}
      for(final t in client.rows(data['preparing'])){preparing[t.id]=t;}
      if(next.isNotEmpty){
        for(final t in next){preparing.remove(t.id);}
        tracks.addAll(next);_syncQueue();
        if(_localWaiting){
          unawaited(_serial(()async{if(generation==_generation&&_localWaiting&&(_finished||index<0)&&index+1<tracks.length)await _load(index+1);}));
        }
        unawaited(_warm());
      }
    }catch(_){}finally{_filling=false;}
  }
  Future<void> _poll() async{
    final client=api;
    if(client==null||offlineOnly||_restored||_polling||preparing.isEmpty)return;
    _polling=true;final generation=_generation;
    try{
      final states=await client.prefetch(preparing.keys.take(5).toList(),status:true);
      if(generation!=_generation)return;
      for(final state in states){
        final id=state['track_id'] as int;
        final status=state['state'];
        if(status=='ready'){
          final t=preparing.remove(id);
          if(t!=null&&!tracks.skip(max(0,index-9)).any((x)=>x.id==id))tracks.add(t.ready());
        }else if(['failed','unavailable','busy','not_queued'].contains(status)){preparing.remove(id);}
      }
      _syncQueue();
      if(_localWaiting&&(_finished||index<0)&&index+1<tracks.length){
        unawaited(_serial(()async{if(generation==_generation&&_localWaiting&&(_finished||index<0)&&index+1<tracks.length)await _load(index+1);}));
      }
      unawaited(_warm());
    }catch(_){}finally{_polling=false;}
  }
  Future<void> disconnect()=>_serial(()async{
    _finish('stop');await engine.stop();_generation++;_resetAudiusRadio();
    final old=cache,j=journal;cache=null;journal=null;api=null;waveMode=null;offlineOnly=false;_restored=false;_resumePosition=0;
    shareProgress=false;_lastShared=null;syncError=null;
    try{await Sessions.storage.delete(key:shareProgressKey);}catch(_){}
    if(j!=null){try{await j.close();}catch(_){}}
    tracks.clear();audiusTracks.clear();mixedTracks.clear();preparing.clear();index=-1;mediaItem.add(null);_syncQueue();
    if(old!=null){try{await old.close();}catch(_){}}
    await super.stop();
  });
}
