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
  test('純文字備份可還原多旅程、分類、金額、勾選與多行文字',(){
    final t=req.localTrip();
    t['data']['旅遊記帳']=[{'text':'午餐\n詳細備註','amount':120.5,'done':true}];
    final backup=encodeReadableBackup([t,req.localTrip()]);
    expect(backup,startsWith(readableBackupHeader));
    expect(backup,contains('金額：120.5 元'));
    expect(parseTravelText(backup),[t,req.localTrip()]);
  });
  test('普通文字一行一項，無需技術格式',(){
    final t=parseTravelText('台北一日遊\n早上：出發\n\n下午：休息').single;
    expect(t['name'],'台北一日遊');
    expect(t['data']['每日行程'],hasLength(3));
    expect(parseTravelText('任意旅遊內容',title:'自訂旅程').single['name'],'自訂旅程');
  });
  test('舊版備份相容，損壞備份不匯入',(){
    final t=req.localTrip();
    expect(parseTravelText(encodeTripBackup([t])).single,t);
    expect(()=>parseTravelText(encodeReadableBackup([t]).replaceAll('── 旅程結束 ──','')),throwsFormatException);
  });
  test('本機草稿不冒充 AI，保留原始需求',(){
    final t=localDraftFromText('京都 3 天，少走路',title:'京都之旅');
    expect(t['name'],'京都之旅');
    expect(t['data']['每日行程'],hasLength(12));
    expect(t['data']['旅行日記'].last['text'],contains('京都 3 天'));
    expect(travelPromptFromText('京都'),contains('純文字'));
  });
}
