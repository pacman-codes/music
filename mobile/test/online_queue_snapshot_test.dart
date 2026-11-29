import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/api.dart';
import 'package:lain/audius.dart';
import 'package:lain/mixed_queue.dart';
import 'package:lain/journal.dart';
import 'package:lain/online_queue_snapshot.dart';

AudiusTrack online()=>AudiusDiscovery.parse({'data':[{
  'id':'abc','title':'Online','user':{'name':'Artist'},'genre':'Jungle','is_streamable':true,
}]},'Jungle').single;
const local=Track(1,'Local','Artist',true,false,null,null);

void main(){
  test('mixed snapshot restores identity and position without source URLs',(){
    final raw=OnlineQueueSnapshot.encode('mixed',[MixedEntry.local(local),MixedEntry.online(online())],1,42000,finished:false);
    final decoded=OnlineQueueSnapshot.decode(raw);
    expect(decoded.entries.map((e)=>e.key),['local:1','audius:abc']);
    expect(decoded.index,1);
    expect(decoded.position,42000);
    expect(decoded.entries[1].online!.streamUri.toString(),'https://api.audius.co/v1/tracks/abc/stream');
    expect(raw.toString().contains('https://'),false);
    expect(OnlineQueueSnapshot.decode(OnlineQueueSnapshot.encode('audius',[MixedEntry.online(online())],0,42000,finished:true)).position,0);
  });

  test('reject invalid bounds, wrong source, duplicate and injected ID',(){
    final valid=OnlineQueueSnapshot.encode('mixed',[MixedEntry.local(local),MixedEntry.online(online())],1,0,finished:false);
    for(final invalid in [
      {...valid,'index':2},
      {...valid,'position_ms':-1},
      {...valid,'mode':'audius'},
      {...valid,'entries':[...(valid['entries'] as List),...(valid['entries'] as List)]},
      {...valid,'entries':[{'source':'audius','track':{'id':'../evil','title':'T','artist':'A','genre':'Jungle'}}],'index':0},
    ]){
      expect(()=>OnlineQueueSnapshot.decode(invalid),throwsFormatException);
    }
  });

  test('durable journal round trip and legacy queue overwrite',()async{
    final root=await Directory.systemTemp.createTemp('lain-queue-test');
    final api=LainApi(Uri.https('lain.invalid'),'test','device');
    addTearDown(()async{api.client.close();await root.delete(recursive:true);});
    var journal=await SessionJournal.open(root,api);
    await journal.saveOnlineQueue('mixed',[MixedEntry.local(local),MixedEntry.online(online())],1,12345,finished:false);
    await journal.close();
    journal=await SessionJournal.open(root,api);
    final snapshot=OnlineQueueSnapshot.decode((await journal.readQueue())!);
    expect(snapshot.position,12345);
    expect(snapshot.entries.length,2);
    await journal.saveQueue([local],0,500,null,offline:false,finished:false);
    expect((await journal.readQueue())!['version'],1);
    await journal.close();
  });
}
