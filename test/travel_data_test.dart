import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:piling_ai_travel/travel_data.dart';

void main(){
  const req=TripRequest(destination:'京都',days:3,budget:30000,pace:'悠閒慢遊');
  test('本機草稿包含每一天的可編輯活動與行李清單',(){
    final t=req.localTrip();
    expect(t['name'],'京都・3 日遊');
    expect(t['budget'],30000);
    final d=t['data'] as Map;
    expect((d['每日行程'] as List).length,12);
    expect((d['行李清單'] as List).length,5);
    expect((d['旅行日記'] as List).first['text'],contains('尚未查證'));
  });
  test('外部文字匯入拆分行程且提示查證',(){
    final t=req.importedTrip('第一天：抵達\n\n午餐\r\n第二天：參觀');
    expect(((t['data'] as Map)['每日行程'] as List).length,3);
    expect(req.prompt(),contains('資料來源'));
  });
  test('旅程備份格式可往返，不含提醒',(){
    final t=req.localTrip();
    final encoded=encodeTripBackup([t]);
    expect(decodeTripBackup(encoded).single,t);
    expect((jsonDecode(encoded) as Map).containsKey('alarms'),isFalse);
  });
  test('拒絕無效備份而非載入任意資料',(){
    expect(()=>decodeTripBackup('不合法的資料'),throwsFormatException);
    expect(()=>decodeTripBackup('{"format":"piling-ai-travel-trips","version":1,"trips":[{"name":"壞資料","budget":-1,"data":{}}]}'),throwsFormatException);
  });
}
