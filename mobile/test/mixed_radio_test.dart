import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lain/api.dart';
import 'package:lain/audius.dart';
import 'package:lain/audius_radio.dart';
import 'package:lain/mixed_queue.dart';
import 'package:lain/mixed_radio.dart';

Track local(int id)=>Track(id,'Local $id','Local',true,false,null,null);
List<AudiusTrack> online(int count)=>AudiusDiscovery.parse({'data':[
  for(var i=1;i<=count;i++){'id':'a$i','title':'Online $i','user':{'name':'Online'},'genre':'Jungle','is_streamable':true},
]},'Jungle');

class FakeRadio extends AudiusRadio{
  int calls=0;
  bool fail=false;
  FakeRadio(LainApi api):super(api);
  @override bool get exhausted=>calls>=1;
  @override Future<List<AudiusTrack>> next()async{
    calls++;
    if(fail)throw const AudiusHttpError(429);
    return [];
  }
}

void main(){
  test('retains unused candidates and excludes consumed tracks across refills',()async{
    var rankCalls=0;
    final api=LainApi(Uri.https('lain.invalid'),'test','device',client:MockClient((req)async{
      if(req.url.path=='/v1/wave')return http.Response(jsonEncode({'results':[local(1).toJson(),local(2).toJson(),local(3).toJson()]}),200);
      expect(req.url.path,'/v1/audius/recommend');
      rankCalls++;
      final rows=(jsonDecode(req.body) as Map)['candidates'] as List;
      return http.Response(jsonEncode({'method':'metadata_affinity_v1','results':[
        for(final row in rows){'id':row['id'],'reasons':[]}
      ],'decisions':{},'reaction_count':0}),200);
    }));
    final provider=FakeRadio(api);
    final radio=MixedRadio(api,onlinePercent:50,local:[local(1),local(2)],online:online(4),provider:provider);
    addTearDown((){radio.close();api.client.close();});
    final initial=radio.take(2);
    expect(initial.map((e)=>e.key),['local:1','audius:a1']);
    radio.remember(initial);
    await radio.fill();
    final next=radio.take(4);
    expect(next.map((e)=>e.key),['local:2','audius:a2','local:3','audius:a3']);
    expect(rankCalls,1);
    radio.remember(next);
    await radio.fill();
    expect(radio.take(20).single.key,'audius:a4');
    expect(provider.calls,1);
  });

  test('round budget stops fetching but drains remaining candidates',()async{
    final api=LainApi(Uri.https('lain.invalid'),'test','device',client:MockClient((_)async{
      fail('No request expected while local pool is full and provider is exhausted');
    }));
    final provider=FakeRadio(api);
    final radio=MixedRadio(api,onlinePercent:50,
      local:List.generate(12,(i)=>local(i+1)),online:[],provider:provider);
    addTearDown((){radio.close();api.client.close();});
    for(var i=0;i<MixedRadio.maxRounds+2;i++){await radio.fill();}
    expect(radio.exhausted,false);
    expect(provider.calls,1);
    final remaining=radio.take(20);
    expect(remaining.length,12);
    radio.remember(remaining);
    expect(radio.exhausted,true);
  });

  test('exclusion during pending ranking removes candidates from the returned batch',()async{
    final requested=Completer<void>();
    final response=Completer<http.Response>();
    final api=LainApi(Uri.https('lain.invalid'),'test','device',client:MockClient((req)async{
      if(req.url.path=='/v1/wave')return http.Response(jsonEncode({'results':[]}),200);
      requested.complete();
      return response.future;
    }));
    final radio=MixedRadio(api,onlinePercent:50,local:[local(1)],online:online(2),provider:FakeRadio(api));
    addTearDown((){radio.close();api.client.close();});
    final filling=radio.fill();
    await requested.future;
    radio.excludeOnline('a1');
    radio.excludeLocal(1);
    response.complete(http.Response(jsonEncode({'method':'metadata_affinity_v1','results':[
      {'id':'a1','reasons':[]},{'id':'a2','reasons':[]}
    ],'decisions':{},'reaction_count':0}),200));
    await filling;
    expect(radio.take(20).map((e)=>e.key),['audius:a2']);
  });

  test('provider failure permits local continuation and bounded exhaustion',()async{
    final api=LainApi(Uri.https('lain.invalid'),'test','device',client:MockClient((req)async{
      expect(req.url.path,'/v1/wave');
      return http.Response(jsonEncode({'results':[local(1).toJson(),local(2).toJson()]}),200);
    }));
    final provider=FakeRadio(api)..fail=true;
    final radio=MixedRadio(api,onlinePercent:50,local:[local(1)],online:[],provider:provider);
    addTearDown((){radio.close();api.client.close();});
    radio.remember([MixedEntry.local(local(1))]);
    await radio.fill();
    expect(radio.onlineUnavailable,true);
    final next=radio.take(20);
    expect(next.single.key,'local:2');
    radio.remember(next);
    for(var i=0;i<3;i++){await radio.fill();}
    expect(radio.exhausted,true);
    expect(radio.take(20),isEmpty);
    expect(provider.calls,1);
    radio.close();
    expect(radio.take(20),isEmpty);
  });
}
