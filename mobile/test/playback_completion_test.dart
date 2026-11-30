import 'package:flutter_test/flutter_test.dart';
import 'package:lain/playback_completion.dart';

void main(){
  const PlaybackAttempt current=(1,3,'play-a');
  PlaybackAttempt? schedule(PlaybackCompletion guard,{PlaybackAttempt attempt=current,
      bool busy=false,bool finished=false,bool playing=true,bool completed=true,bool hasCurrent=true})=>
    guard.schedule(attempt,busy:busy,finished:finished,playing:playing,completed:completed,hasCurrent:hasCurrent);
  bool claim(PlaybackCompletion guard,PlaybackAttempt pending,{PlaybackAttempt attempt=current,
      bool finished=false,bool playing=true,bool completed=true})=>
    guard.claim(pending,attempt,finished:finished,playing:playing,completed:completed);

  test('multiple native events queue only one transition',(){
    final guard=PlaybackCompletion();
    final pending=schedule(guard)!;
    expect(schedule(guard),isNull);
    expect(claim(guard,pending),true);
    expect(claim(guard,pending),false);
    expect(schedule(guard,finished:true),isNull);
  });
  test('completion observed during a serialized operation is retried when idle',(){
    final guard=PlaybackCompletion();
    expect(schedule(guard,busy:true),isNull);
    final pending=schedule(guard)!;
    expect(claim(guard,pending),true);
  });
  test('pause or seek before dispatch prevents automatic advance',(){
    final guard=PlaybackCompletion();
    expect(claim(guard,schedule(guard)!,playing:false),false);
    expect(schedule(guard,playing:false),isNull);
    expect(claim(guard,schedule(guard)!,completed:false),false);
    expect(schedule(guard,completed:false),isNull);
  });
  test('new session and repeat of the same queue index invalidate stale events',(){
    final guard=PlaybackCompletion();
    expect(claim(guard,schedule(guard)!,attempt:(2,3,'play-a')),false);
    expect(claim(guard,schedule(guard)!,attempt:(1,3,'play-b')),false);
    expect(claim(guard,schedule(guard)!,attempt:(1,4,'play-a')),false);
    expect(schedule(guard,hasCurrent:false),isNull);
    expect(claim(guard,schedule(guard)!),true);
  });
}
