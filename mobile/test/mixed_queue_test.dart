import 'package:flutter_test/flutter_test.dart';
import 'package:lain/api.dart';
import 'package:lain/audius.dart';
import 'package:lain/mixed_queue.dart';

Track local(int id,{String? title,String artist='Local',bool ready=true})=>
  Track(id,title??'Local $id',artist,ready,false,null,null);
List<AudiusTrack> online(int count)=>AudiusDiscovery.parse({'data':[
  for(var i=1;i<=count;i++){'id':'$i','title':'Online $i','user':{'name':'Online'},'genre':'Jungle','is_streamable':true},
]},'Jungle');

void main(){
  test('50/50 alternates source-native IDs without collisions',(){
    final rows=mixTracks(List.generate(4,(i)=>local(i+1)),online(4),onlinePercent:50);
    expect(rows.length,8);
    expect(rows.map((e)=>e.isOnline),[false,true,false,true,false,true,false,true]);
    expect(rows.first.key,'local:1');
    expect(rows[1].key,'audius:1');
    expect(rows.map((e)=>e.key).toSet().length,8);
  });
  test('limits mix to preserve requested ratio when both sources are available',(){
    final rows=mixTracks(List.generate(3,(i)=>local(i+1)),online(20),onlinePercent:75);
    expect(rows.length,12);
    expect(rows.where((e)=>e.isOnline).length,9);
    final quarter=mixTracks(List.generate(20,(i)=>local(i+1)),online(3),onlinePercent:25);
    expect(quarter.length,12);
    expect(quarter.where((e)=>e.isOnline).length,3);
  });
  test('filters nonplayable local rows, cross-source duplicates and excluded identities',(){
    final rows=mixTracks([
      local(1,title:' online 1 ',artist:'ONLINE'),
      local(2,ready:false),
      local(3),
    ],online(3),onlinePercent:50,exclude:[MixedEntry.local(local(3))]);
    expect(rows.map((e)=>e.key),['local:1','audius:2']);
    expect(rows.any((e)=>e.key=='audius:1'),false);
  });
  test('handles empty sources, pure ratios and invalid bounds',(){
    expect(mixTracks([],online(3),onlinePercent:50).length,3);
    expect(mixTracks([local(1)],[],onlinePercent:50).single.isOnline,false);
    expect(mixTracks([local(1)],online(3),onlinePercent:100).every((e)=>e.isOnline),true);
    expect(mixTracks([local(1)],online(3),onlinePercent:0).every((e)=>!e.isOnline),true);
    expect(()=>mixTracks([],[],onlinePercent:-1),throwsArgumentError);
  });
}
