import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lain/api.dart';
import 'package:lain/audius.dart';
import 'package:lain/audius_collections.dart';

void main(){
  test('saved metadata is filtered and collections are private',()async{
    final api=LainApi(Uri.https('lain.invalid'),'token','device',client:MockClient((request)async{
      expect(request.headers['authorization'],'Bearer token');
      if(request.url.path=='/v1/audius/collections'){
        return http.Response(jsonEncode({'results':[{'status':'add','count':3}]}),200);
      }
      expect(request.url.path,'/v1/audius/collections/add');
      expect(request.url.queryParameters['offset'],'0');
      final row={'id':'abc','title':'Song','artist':'Artist','genre':'Jungle','status':'add'};
      return http.Response(jsonEncode({'results':[row,row,{...row,'id':'../bad'},{...row,'status':'never'}],
        'has_more':true,'next_offset':20}),200);
    }));
    addTearDown(api.client.close);
    final client=AudiusCollections(api);
    expect((await client.counts())['never'],0);
    final page=await client.page('add');
    expect(page.tracks.single.id,'abc');
    expect(page.nextOffset,20);
    expect(await client.counts(),{'add':3,'maybe':0,'later':0,'interesting':0,'never':0});
  });
  test('saved ID lookup accepts exact currently public record only',()async{
    var data=<String,dynamic>{'id':'abc','title':'Song','user':{'name':'Artist'},'genre':'Jungle','is_streamable':true};
    final provider=AudiusDiscovery(client:MockClient((request)async{
      expect(request.url.path,'/v1/tracks/abc');
      expect(request.headers['authorization'],isNull);
      return http.Response(jsonEncode({'data':data}),200);
    }));
    addTearDown(provider.close);
    expect((await provider.byId('abc'))!.id,'abc');
    data={...data,'is_stream_gated':true};
    expect(await provider.byId('abc'),isNull);
    data={...data,'is_stream_gated':false,'id':'other'};
    expect(await provider.byId('abc'),isNull);
    await expectLater(provider.byId('../bad'),throwsArgumentError);
  });
}
