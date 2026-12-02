import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:lain/api.dart';
import 'package:lain/audius.dart';
import 'package:lain/lain_design.dart';
import 'package:lain/main.dart';
import 'package:lain/mixed_queue.dart';
import 'package:lain/player.dart';

const tracksFixture = [
  Track(1,'Soma','Skrillex & Nitepunk',true,false,null,null),
  Track(2,'So U Kno','Overmono',true,false,null,null),
  Track(3,'Lunar Eclipse','Visages',true,false,null,null),
  Track(4,'Tranki','Skrillex',true,false,null,null),
];

class PreviewApi extends LainApi {
  PreviewApi():super(Uri.parse('https://preview.invalid'),'','preview');
  @override Future<Map<String,dynamic>> library({String query='',int? before}) async =>
    {'results':tracksFixture.map((t)=>t.toJson()).toList(),'next_before':null};
  @override Future<List<dynamic>> playlists() async => [
    {'id':1,'name':'Мне нравится','count':3,'kind':'custom'},
    {'id':2,'name':'Ночная волна','count':4,'kind':'custom'},
  ];
  @override Future<Map<String,dynamic>> settings() async =>
    {'preset':'balanced','diversity':50,'repeat_window':20};
  @override Future<List<dynamic>> history() async => [];
  @override Future<dynamic> request(String method,String path,{Map<String,String>? query,Object? body}) async {
    if(path.endsWith('/cover'))return {'cover_urls':[]};
    if(path=='/v1/smart-playlists')return {'results':[{'key':'recent','title':'Недавно добавленные','count':4,'available_count':4}]};
    if(path=='/v1/taste/profile')return {'available_count':4,'liked_count':3,'rated_count':2,'artists':[]};
    throw StateError('Unexpected preview request: $path');
  }
}
class PreviewEngine implements AudioPlayer {
  @override Duration? get duration=>const Duration(minutes:4,seconds:12);
  @override Stream<Duration> get positionStream=>const Stream.empty();
  @override ProcessingState get processingState=>ProcessingState.ready;
  @override dynamic noSuchMethod(Invocation invocation)=>super.noSuchMethod(invocation);
}
class PreviewPlayer implements LainPlayer {
  @override final changes=ValueNotifier<int>(0);
  @override final AudioPlayer engine=PreviewEngine();
  @override LainApi? get api=>null;
  @override final tracks=List<Track>.of(tracksFixture);
  @override final mixedTracks=<MixedEntry>[];
  @override final audiusTracks=<AudiusTrack>[];
  @override final preparing=<int,Track>{};
  @override int get index=>0;
  @override Track get current=>tracks.first;
  @override AudiusTrack? get audiusCurrent=>null;
  @override bool get mixedMode=>false;
  @override bool get audiusMode=>false;
  @override bool get mixedLoading=>false;
  @override bool get radioLoading=>false;
  @override bool get hasCurrent=>true;
  @override bool get busy=>false;
  @override bool get playbackRequested=>true;
  @override bool get offlineOnly=>false;
  @override bool get repeatOne=>false;
  @override int get displayedPosition=>92000;
  @override double get volume=>.7;
  @override String? get error=>null;
  @override String? get mixedStatus=>null;
  @override String? get radioStatus=>null;
  @override dynamic noSuchMethod(Invocation invocation) {
    // Optional cache/journal getters are null in the offline preview.
    if(invocation.isGetter && (invocation.memberName==#cache||invocation.memberName==#journal))return null;
    return super.noSuchMethod(invocation);
  }
  @override Future<void> play()=>Future.value();
  @override Future<void> pause()=>Future.value();
  @override Future<void> skipToNext()=>Future.value();
  @override Future<void> skipToPrevious()=>Future.value();
  @override Future<void> seek(Duration position)=>Future.value();
  @override Future<void> toggleRepeat()=>Future.value();
  @override Future<void> setVolume(double value)=>Future.value();
}

void main(){
  final render=Platform.environment['LAIN_RENDER_UI']=='1';
  const surface=ValueKey('ui-preview');
  setUpAll(()async{
    if(!render)return;
    final font=File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
    if(!await font.exists())throw StateError('Missing preview font: ${font.path}');
    {
      final loader=FontLoader('PreviewSans')..addFont(Future.value(ByteData.sublistView(await font.readAsBytes())));
      await loader.load();
    }
    final iconPath=Platform.environment['LAIN_ICON_FONT'];
    if(iconPath==null)throw StateError('LAIN_ICON_FONT not configured');
    final icons=FontLoader('MaterialIcons')..addFont(Future.value(
      ByteData.sublistView(await File(iconPath).readAsBytes())));
    await icons.load();
  });
  Future<void> capture(WidgetTester tester,String name)async{
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
    if(!render)return;
    await tester.runAsync(()async{
      final boundary=tester.renderObject<RenderRepaintBoundary>(find.byKey(surface));
      final image=await boundary.toImage(pixelRatio:2);
      try{
        final bytes=await image.toByteData(format:ui.ImageByteFormat.png);
        final dir=Directory('build/ui-preview')..createSync(recursive:true);
        File('${dir.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List(bytes.offsetInBytes,bytes.lengthInBytes));
      }finally{image.dispose();}
    });
  }
  testWidgets('actual home, library, playlists, discovery, profile and player fit a phone', (tester)async{
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    tester.view.padding=const FakeViewPadding(top:24,bottom:20);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api=PreviewApi(),player=PreviewPlayer();
    final theme=LainDesign.theme();
    await tester.pumpWidget(RepaintBoundary(key:surface,child:MaterialApp(
      debugShowCheckedModeBanner:false,
      theme:render?theme.copyWith(textTheme:theme.textTheme.apply(fontFamily:'PreviewSans'),
        chipTheme:theme.chipTheme.copyWith(labelStyle:theme.chipTheme.labelStyle?.copyWith(fontFamily:'PreviewSans'))):theme,
      home:Home(api:api,player:player,onLogout:()async{}),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Моя\nволна'),findsOneWidget);
    await capture(tester,'01-home');
    Future<void> tab(String label,String name)async{
      await tester.tap(find.byKey(ValueKey('nav-${AuroraNavigation.labels.indexOf(label)}')));
      await capture(tester,name);
    }
    await tab('Музыка','02-library');
    await tab('Плейлисты','03-playlists');
    await tab('Открытия','04-discovery');
    await tester.tap(find.byTooltip('Профиль'));
    await capture(tester,'05-profile');
    await tester.tap(find.descendant(of:find.byType(LainSwipeSurface),matching:find.text('Soma')));
    await capture(tester,'06-player');
    expect(find.text('Сейчас играет'),findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Очередь'));
    await tester.tap(find.byTooltip('Очередь'));
    await capture(tester,'07-queue');
    expect(find.text('Следующие треки'),findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    player.changes.dispose();
    api.client.close();
  },skip:!render);
}
