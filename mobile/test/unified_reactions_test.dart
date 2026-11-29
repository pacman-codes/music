import 'package:flutter_test/flutter_test.dart';
import 'package:lain/unified_reactions_page.dart';

void main(){
  test('source-native IDs remain distinct and malformed rows are rejected',(){
    final local=ReactionItem.parse({'source':'local','status':'add','title':'Song','artist':'Artist',
      'track':{'id':1,'title':'Song','artist':'Artist','playable':true}},'add')!;
    final online=ReactionItem.parse({'source':'audius','status':'add','title':'Song','artist':'Artist',
      'provider_id':'1','genre':'Jungle'},'add')!;
    expect(local.key,'local:1');
    expect(online.key,'audius:1');
    expect(local.track!.playable,true);
    expect(ReactionItem.parse({'source':'local','status':'add','title':'Song','artist':'Artist'},'add'),isNull);
    expect(ReactionItem.parse({'source':'audius','status':'never','title':'Song','artist':'Artist','provider_id':'1','genre':'Jungle'},'add'),isNull);
    expect(ReactionItem.parse({'source':'catalog','status':'add','title':'Song','artist':'Artist','mbid':'bad'},'add'),isNull);
    final catalog=ReactionItem.parse({'source':'catalog','status':'add','title':'Song','artist':'Artist',
      'mbid':'00000000-0000-0000-0000-000000000001'},'add')!;
    expect(catalog.track,isNull);
    expect(catalog.key,'catalog:00000000-0000-0000-0000-000000000001');
  });
}
