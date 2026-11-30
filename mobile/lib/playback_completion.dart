/// Serializes natural track endings without binding them to a UI lifecycle.
/// A completion belongs to one playback attempt, not merely a queue index.
typedef PlaybackAttempt = (int generation,int index,String playId);

class PlaybackCompletion {
  PlaybackAttempt? _pending;

  PlaybackAttempt? schedule(PlaybackAttempt attempt,{
    required bool busy,required bool finished,required bool playing,
    required bool completed,required bool hasCurrent,
  }){
    if(_pending!=null||busy||finished||!playing||!completed||!hasCurrent)return null;
    _pending=attempt;
    return attempt;
  }

  bool claim(PlaybackAttempt scheduled,PlaybackAttempt current,{
    required bool finished,required bool playing,required bool completed,
  }){
    if(_pending!=scheduled)return false;
    _pending=null;
    return scheduled==current&&!finished&&playing&&completed;
  }
}
