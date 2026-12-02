import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lain/artwork_urls.dart';
import 'package:lain/api.dart';
import 'package:lain/track_artwork.dart';
import 'package:lain/audius.dart';
import 'package:lain/mixed_queue.dart';
import 'package:lain/online_queue_snapshot.dart';

const image='https://creatornode2.audius.co/content/abcdefghijk123456/480x480.jpg';
const mirror='https://cn0.mainnet.audiusindex.org/content/abcdefghijk123456/480x480.jpg';
const album='https://coverartarchive.org/release/12345678-1234-1234-1234-123456789abc/front-250';

void main(){
  test('local cover lookup stays on LAIN origin and deduplicates requests',()async{
    final gate=Completer<http.Response>();
    var calls=0;
    final client=MockClient((req)async{
      calls++;
      expect(req.url.toString(),'https://lain.example/v1/tracks/12/cover');
      expect(req.headers['authorization'],'Bearer private-session');
      expect(req.followRedirects,false);
      return gate.future;
    });
    addTearDown(client.close);
    final api=LainApi(Uri.parse('https://lain.example'),'private-session','test',client:client);
    final lookup=LocalCoverLookup(api);
    final first=lookup.get(12),second=lookup.get(12);
    expect(identical(first,second),true);
    gate.complete(http.Response('{"cover_urls":["$album","https://evil.example/x"]}',200));
    expect(await first,[album]);
    expect(await second,[album]);
    expect(await lookup.get(12),[album]);
    expect(calls,1);
  });

  test('selects size and valid mirrors without arbitrary hosts or credentials',(){
    final art={'480x480':image,'150x150':image.replaceAll('480x480','150x150'),
      'mirrors':['https://cn0.mainnet.audiusindex.org','https://evil.example','https://user:pw@creatornode2.audius.co']};
    expect(ArtworkUrls.fromAudius(art),[image,mirror]);
    expect(ArtworkUrls.fromAudius(art,small:true).first,contains('150x150'));
    expect(ArtworkUrls.audius(image.replaceAll('creatornode2.audius.co','audius.co.evil.example')),isNull);
    expect(ArtworkUrls.audius(image+'?secret=1'),isNull);
    expect(ArtworkUrls.audius(image.replaceFirst('https:','http:')),isNull);
    expect(ArtworkUrls.album(album),isNotNull);
  });
  test('mirror fallback uses public requests and rejects unsafe redirects',()async{
    final calls=<String>[];
    final client=MockClient((req)async{
      expect(req.headers['authorization'],isNull);
      expect(req.followRedirects,false);
      calls.add(req.url.toString());
      if(req.url.toString()==image)return http.Response('',302,headers:{'location':'https://evil.example/test'});
      return http.Response.bytes([1,2,3],200,headers:{'content-type':'image/jpeg'});
    });
    addTearDown(client.close);
    expect(await fetchArtwork(client,[image,mirror],online:true),Uint8List.fromList([1,2,3]));
    expect(calls,[image,mirror]);
  });
  test('rejects large or nonimage payload and permits archive storage redirect',()async{
    final client=MockClient((req)async{
      if(req.url.toString()==album)return http.Response('',302,headers:{'location':'https://ia800000.archive.org/cover.jpg'});
      return http.Response.bytes([1,2,3],200,headers:{'content-type':'image/png'});
    });
    addTearDown(client.close);
    expect(await fetchArtwork(client,[album],online:false),isNotNull);
    final bad=MockClient((_)async=>http.Response('html',200,headers:{'content-type':'text/html'}));
    addTearDown(bad.close);
    expect(await fetchArtwork(bad,[image],online:true),isNull);
    final large=MockClient((_)async=>http.Response.bytes(Uint8List(1536*1024+1),200,headers:{'content-type':'image/png'}));
    addTearDown(large.close);
    expect(await fetchArtwork(large,[image],online:true),isNull);
  });
  test('shared artwork loader deduplicates, bounds and caches requests',()async{
    final gates=<Completer<http.Response>>[];
    final loader=ArtworkLoader(maxActive:1,maxPending:1,createClient:()=>MockClient((_)async{
      final gate=Completer<http.Response>();gates.add(gate);return gate.future;
    }));
    final first=loader.load([image],online:true);
    final duplicate=loader.load([image],online:true);
    expect(identical(first,duplicate),true);
    final second=loader.load([mirror],online:true);
    expect(await loader.load([album],online:false),isNull);
    await Future<void>.delayed(Duration.zero);
    expect(gates.length,1);
    gates.first.complete(http.Response.bytes([1,2,3],200,headers:{'content-type':'image/jpeg'}));
    expect(await first,Uint8List.fromList([1,2,3]));
    expect(await duplicate,Uint8List.fromList([1,2,3]));
    await Future<void>.delayed(Duration.zero);
    expect(gates.length,2);
    gates.last.complete(http.Response.bytes([4,5,6],200,headers:{'content-type':'image/jpeg'}));
    expect(await second,Uint8List.fromList([4,5,6]));
    expect(await loader.load([image],online:true),Uint8List.fromList([1,2,3]));
    expect(gates.length,2);
  });
  test('restored artwork metadata is validated again',(){
    final track=AudiusDiscovery.parse({'data':[{'id':'abc','title':'Song','user':{'name':'Artist'},'genre':'Jungle','is_streamable':true,'artwork':{'480x480':image}}]},'Jungle').single;
    final snapshot=OnlineQueueSnapshot.encode('audius',[MixedEntry.online(track)],0,0,finished:false);
    final restored=OnlineQueueSnapshot.decode(snapshot).entries.single.online!;
    expect(restored.artwork,[image]);
    expect(track.withSavedArtwork(['https://evil.example/a.jpg'],[]).artwork,isEmpty);
  });
}
