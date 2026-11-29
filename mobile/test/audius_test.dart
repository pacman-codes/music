import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lain/audius.dart';
import 'package:lain/audius_taste.dart';
import 'dart:convert';

Map<String,dynamic> row(String id, {String title='Track', String genre='Jungle'}) =>
  {'id':id,'title':title,'user':{'name':'Artist'},'genre':genre,'is_streamable':true};

void main() {
  test('online queue is bounded, deduplicated and preserves selected source ID', () {
    final rows=<AudiusTrack>[];
    for(var block=0;block<5;block++){
      rows.addAll(AudiusDiscovery.parse({'data':[
        for(var i=0;i<20;i++)row('a${block}b$i',title:'Track $block $i'),
      ]},'Jungle'));
    }
    final plan=AudiusQueue.build([rows.first,...rows],initial:100);
    expect(plan.tracks.length,80);
    expect(plan.tracks.map((t)=>t.id).toSet().length,80);
    expect(plan.tracks[plan.initial].id,rows.last.id);
    expect(()=>AudiusQueue.build([]),throwsArgumentError);
    final second=AudiusQueue.build([rows.first,rows.first,rows[1]],initial:2);
    expect(second.initial,1);
    expect(second.tracks.length,2);
  });

  test('taste ranking hides rejected tracks and preserves unknown ordering', () {
    final rows=AudiusDiscovery.parse({'data':[
      row('abc',title:'One'),row('def',title:'Two'),row('ghi',title:'Three'),
      row('jkl',title:'Four'),row('mno',title:'Five'),row('pqr',title:'Six'),
      row('stu',title:'Seven'),
    ]},'Jungle');
    final ranked=AudiusTaste.rank(rows,{'abc':'later','def':'never','ghi':'add','mno':'maybe','pqr':'interesting'});
    expect(ranked.map((r)=>r.id),['ghi','mno','jkl','stu','abc']);
    expect(rows.length,7);
  });

  test('public genre only, validates IDs, deduplicates, excludes gated', () {
    final results=AudiusDiscovery.parse({'data':[
      row('abc'),row('def',title:' track '),row('ghi',genre:'Pop'),
      {...row('jkl',title:'gated'),'is_stream_gated':true},
      {...row('mno',title:'purchase'),'stream_conditions':{'purchase':{}}},
      {...row('pqr',title:'unknown'),'is_streamable':null},
      row('../x',title:'bad'),row('xyz',title:'Second'),
    ]},'Jungle');
    expect(results.map((r)=>r.id),['abc','xyz']);
    expect(results.first.streamUri.toString(),'https://api.audius.co/v1/tracks/abc/stream');
  });

  test('fixed public endpoint and no authorization header', () async {
    final discovery=AudiusDiscovery(client:MockClient((request) async {
      expect(request.url.host,'api.audius.co');
      expect(request.url.path,'/v1/tracks/trending');
      expect(request.url.queryParameters['genre'],'Jungle');
      expect(request.headers.containsKey('authorization'),false);
      expect(request.followRedirects,false);
      return http.Response(jsonEncode({'data':[row('abc')]}),200);
    }));
    addTearDown(discovery.close);
    expect((await discovery.trending('Jungle')).single.id,'abc');
  });

  test('search supports multiple music genres and excludes gated/nonmusic results',()async{
    final discovery=AudiusDiscovery(client:MockClient((request)async{
      expect(request.url.host,'api.audius.co');
      expect(request.url.path,'/v1/tracks/search');
      expect(request.url.queryParameters['query'],'Joy Orbison');
      expect(request.url.queryParameters['offset'],'20');
      expect(request.followRedirects,false);
      expect(request.headers.containsKey('authorization'),false);
      return http.Response(jsonEncode({'data':[
        row('a',title:'One',genre:'Electronic'),
        row('b',title:'Two',genre:'Hip-Hop/Rap'),
        row('c',title:'Podcast',genre:'Podcasts'),
        {...row('d',title:'Private',genre:'Techno'),'is_stream_gated':true},
      ]}),200);
    }));
    addTearDown(discovery.close);
    final found=await discovery.search(' Joy Orbison ',offset:20);
    expect(found.map((t)=>t.genre),['Electronic','Hip-Hop/Rap']);
    await expectLater(discovery.search('x'),throwsArgumentError);
    await expectLater(discovery.search('test',offset:100),throwsArgumentError);
  });

  test('reject malformed payload and unsupported genre', () {
    expect(()=>AudiusDiscovery.parse({'data':null},'Jungle'),throwsFormatException);
    expect(()=>AudiusDiscovery.parse({'data':[]},'UnsupportedGenre'),throwsFormatException);
  });
}
