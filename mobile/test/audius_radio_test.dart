import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lain/api.dart';
import 'package:lain/audius.dart';
import 'package:lain/audius_radio.dart';

Map<String,dynamic> row(String id,String genre,{String title='Track',String artist='Artist'})=>
  {'id':id,'title':title,'user':{'name':artist},'genre':genre,'is_streamable':true};

void main(){
  test('cursor traverses later weekly pages then other periods and stops',(){
    final cursor=AudiusRadioCursor();
    final pages=<AudiusRadioPage>[];
    while(!cursor.exhausted){pages.add(cursor.take()!);}
    expect(pages.length,19);
    expect(pages.first.period,'week');
    expect(pages.first.offset,20);
    expect(pages[4].period,'month');
    expect(pages[4].offset,0);
    expect(pages.last.period,'allTime');
    expect(pages.last.offset,80);
    expect(cursor.take(),isNull);
  });

  test('radio remembers source ID and artist-title across genre pages',(){
    final api=LainApi(Uri.https('lain.invalid'),'test','device');
    final radio=AudiusRadio(api);
    addTearDown((){radio.close();api.client.close();});
    final old=AudiusDiscovery.parse({'data':[row('abc','Jungle')]},'Jungle');
    final next=AudiusDiscovery.parse({'data':[
      row('abc','Dubstep',title:'Changed'),
      row('def','Dubstep',title:' track ',artist:'ARTIST'),
      row('ghi','Dubstep',title:'New'),
    ]},'Dubstep');
    radio.remember(old);
    expect(radio.fresh(next).map((t)=>t.id),['ghi']);
    radio.remember(radio.fresh(next));
    expect(radio.fresh(next),isEmpty);
  });

  test('explicit exclusion filters a result that was not queued yet',(){
    final api=LainApi(Uri.https('lain.invalid'),'test','device');
    final radio=AudiusRadio(api);
    addTearDown((){radio.close();api.client.close();});
    final fetched=AudiusDiscovery.parse({'data':[
      row('blocked','Jungle',title:'Blocked'),
      row('allowed','Jungle',title:'Allowed'),
    ]},'Jungle');
    radio.exclude('blocked');
    expect(radio.fresh(fetched).map((t)=>t.id),['allowed']);
  });

  test('provider 429 stops further catalog requests',()async{
    var providerCalls=0,privateCalls=0;
    final api=LainApi(Uri.https('lain.invalid'),'test','device',client:MockClient((_)async{
      privateCalls++;return http.Response('{}',500);
    }));
    final discovery=AudiusDiscovery(client:MockClient((request)async{
      providerCalls++;
      expect(request.url.queryParameters['offset'],'20');
      expect(request.url.queryParameters['time'],'week');
      expect(request.headers.containsKey('authorization'),false);
      return http.Response('{}',429);
    }));
    final radio=AudiusRadio(api,discovery:discovery);
    addTearDown((){radio.close();api.client.close();});
    await expectLater(radio.next(),throwsA(isA<AudiusHttpError>().having((e)=>e.status,'status',429)));
    expect(providerCalls,1);
    expect(privateCalls,0);
    radio.close();
    expect(await radio.next(),isEmpty);
  });

  test('radio uses private ranker and retains only actual public candidates',()async{
    final api=LainApi(Uri.https('lain.invalid'),'test','device',client:MockClient((request)async{
      expect(request.url.path,'/v1/audius/recommend');
      expect(request.headers['authorization'],'Bearer test');
      final payload=jsonDecode(request.body) as Map;
      expect((payload['candidates'] as List).length,4);
      return http.Response(jsonEncode({'method':'metadata_affinity_v1','results':[
        {'id':'notfromprovider','reasons':[]},{'id':'id3','reasons':[]},{'id':'id3','reasons':[]},
      ],'decisions':{},'reaction_count':0}),200);
    }));
    var calls=0;
    final discovery=AudiusDiscovery(client:MockClient((request)async{
      final genre=request.url.queryParameters['genre']!;
      calls++;
      return http.Response(jsonEncode({'data':[row('id$calls',genre,title:'Track $calls')]}),200);
    }));
    final radio=AudiusRadio(api,discovery:discovery);
    addTearDown((){radio.close();api.client.close();});
    expect((await radio.next()).map((t)=>t.id),['id3']);
    expect(calls,4);
  });
}
