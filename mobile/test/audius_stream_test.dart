import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lain/audius.dart';
import 'package:lain/audius_stream.dart';

void main(){
  final track=AudiusDiscovery.parse({'data':[
    {'id':'abc','title':'Song','user':{'name':'Artist'},'genre':'Jungle','is_streamable':true}
  ]},'Jungle').single;
  const direct='https://creatornode2.audius.co/content/abcdefghijk123456?token=temporary';

  test('documented JSON lookup resolves a trusted HTTPS stream without credentials',()async{
    final client=MockClient((request)async{
      expect(request.url.host,'api.audius.co');
      expect(request.url.path,'/v1/tracks/abc/stream');
      expect(request.url.queryParameters['no_redirect'],'true');
      expect(request.followRedirects,false);
      expect(request.headers['authorization'],isNull);
      return http.Response(jsonEncode({'data':direct}),200,headers:{'content-type':'application/json'});
    });
    addTearDown(client.close);
    expect(await AudiusStream.resolve(track,client:client),Uri.parse(direct));
  });
  test('unsafe or malformed destinations use only the original API endpoint',()async{
    for(final value in ['http://creatornode2.audius.co/audio',
      'https://audius.co.evil.example/audio','https://user:pass@audius.co/audio',
      'https://audius.co:8080/audio','https://127.0.0.1/audio']){
      final client=MockClient((_)async=>http.Response(jsonEncode({'data':value}),200,
        headers:{'content-type':'application/json'}));
      try{expect(await AudiusStream.resolve(track,client:client),track.streamUri);}
      finally{client.close();}
    }
  });
  test('legacy redirect and unsupported lookup preserve the original endpoint',()async{
    for(final status in [302,400,503]){
      final client=MockClient((_)async=>http.Response('',status));
      try{expect(await AudiusStream.resolve(track,client:client),track.streamUri);}
      finally{client.close();}
    }
  });
  test('gated, missing or rate limited tracks are not retried through another node',()async{
    for(final status in [401,403,404,429,451]){
      final client=MockClient((_)async=>http.Response('',status));
      try{await expectLater(AudiusStream.resolve(track,client:client),
        throwsA(isA<AudiusHttpError>().having((e)=>e.status,'status',status)));}
      finally{client.close();}
    }
  });
}
