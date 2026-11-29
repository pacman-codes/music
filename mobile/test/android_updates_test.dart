import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lain/api.dart';
import 'package:lain/android_updates.dart';

AndroidRelease releaseFor(List<int> bytes)=>AndroidRelease.parse({
  'package':'ink.soodoo.lain','version':'0.2.0','version_code':2,
  'size':bytes.length,'sha256':sha256.convert(bytes).toString(),'notes':'Test','signer_sha256':List.filled(64,'b').join(),
});

void main(){
  test('release validates package, size, version and digest',(){
    final base={'package':'ink.soodoo.lain','version':'0.2.0','version_code':2,
      'size':123,'sha256':List.filled(64,'a').join(),'notes':'','signer_sha256':List.filled(64,'b').join()};
    expect(AndroidRelease.parse(base).code,2);
    expect(AndroidRelease.parse(base).compatibleWith(List.filled(64,'b').join()),true);
    expect(AndroidRelease.parse(base).compatibleWith(List.filled(64,'a').join()),false);
    expect(AndroidRelease.parse(base).compatibleWith(null),false);
    for(final invalid in [
      {...base,'package':'evil.app'},
      {...base,'version_code':0},
      {...base,'size':200*1024*1024+1},
      {...base,'sha256':'../bad'},
      {...base,'signer_sha256':'invalid'},
    ]){expect(()=>AndroidRelease.parse(invalid),throwsFormatException);}
  });
  test('foreground discovery is throttled and failures remain nonblocking',()async{
    final gate=UpdateCheckGate();
    final now=DateTime.utc(2026,1,1);
    var calls=0;
    Future<AndroidUpdateCheck> check()async{
      calls++;
      return const AndroidUpdateCheck({'version_code':1},null);
    }
    expect(await gate.run(check,now:now),isNotNull);
    expect(await gate.run(check,now:now.add(const Duration(hours:1))),isNull);
    expect(calls,1);
    expect(await gate.run(check,now:now.add(const Duration(hours:6))),isNotNull);
    expect(calls,2);
    expect(await gate.run(()async=>throw StateError('offline'),now:now.add(const Duration(hours:12))),isNull);
    expect(await gate.run(check,now:now.add(const Duration(hours:13))),isNull);
  });
  test('download validates same-origin authenticated APK and digest',()async{
    final bytes=utf8.encode('fixture');
    final release=releaseFor(bytes);
    final root=await Directory.systemTemp.createTemp('lain-update-test');
    final api=LainApi(Uri.https('lain.invalid'),'test','device');
    final client=MockClient((request)async{
      expect(request.url.host,'lain.invalid');
      expect(request.url.path,release.path);
      expect(request.followRedirects,false);
      expect(request.headers['authorization'],'Bearer test');
      return http.Response.bytes(bytes,200,headers:{
        'content-type':'application/vnd.android.package-archive','content-length':bytes.length.toString()});
    });
    addTearDown(()async{client.close();api.client.close();await root.delete(recursive:true);});
    await downloadAndroidRelease(api,release,root,client);
    expect(await File(root.path+'/update.apk').readAsBytes(),bytes);
    expect(await File(root.path+'/update.part').exists(),false);
    final bad=MockClient((_)async=>http.Response.bytes(utf8.encode('corrupt'),200,headers:{
        'content-type':'application/vnd.android.package-archive','content-length':bytes.length.toString()}));
    addTearDown(bad.close);
    await expectLater(downloadAndroidRelease(api,release,root,bad),throwsFormatException);
    expect(await File(root.path+'/update.apk').exists(),false);
    expect(await File(root.path+'/update.part').exists(),false);
  });
}
