import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:piling_ai_travel/travel_data.dart';

const kyotoPacking=[
  '護照','電子機票及住宿確認單','旅遊平安保險','日圓現金','海外刷卡信用卡','手機及充電器',
  '行動電源','日本網路SIM卡或eSIM','輕便保暖外套','舒適防滑步行鞋','摺疊雨傘','個人常備藥品','保溫瓶','輕便隨身背包',
];
const kyotoHeader='旅遊名稱：京都三日・櫻花悠閒雙人之旅 總預算：新臺幣30,000元 旅遊天數：3天2夜 旅遊人數：2人 建議日期：2027年3月29日至4月8日之間擇3天 旅行步調：悠閒慢遊、少走路 交通方式：JR電車、機場巴士、計程車 每日步行目標：3,000至5,000步以內，依體力調整 費用計算：以下均為兩人合計的新臺幣預估費用，實際價格待確認。';
const kyotoHotel='''【推薦住宿】
飯店名稱：京都八條口艾爾森特飯店（HOTEL ELCIENT KYŌTO）
住宿天數：2晚
房型：雙人房或雙床房
飯店地址：日本京都市南區東九條東山王町13-13
交通優勢：鄰近京都車站八條東口，步行約2分鐘。
飯店特色：設有大浴場，方便每日行程結束後放鬆休息。
住宿預算：每晚2,800元，兩晚5,600元。
訂房狀態：尚未預訂，櫻花季房價、空房及住宿稅待確認。''';
String kyotoChecklist()=>'【建議行李清單】\n${kyotoPacking.map((e)=>'☐ $e').join('\n\n')}\n【雨天備案】\n第1天：改為室內商場\n【官方資料來源】\n京都市官方旅遊指南：https://kyoto.travel/\n【旅遊注意事項】\n尚未預訂。';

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
  test('京都三日格式：名稱、三日活動、景點、交通、住宿各自入庫，估價不算支出',(){
    const raw='''
這是旅行規劃的測試範例。
旅遊名稱：京都三日・古都慢旅
旅遊天數：3天2夜
總預算：新臺幣80,000元
【第1天｜抵達京都・祇園】
08:00－12:00｜早上｜搭機前往關西機場｜預估來回機票NT\$22,000
13:00－14:45｜下午｜關西機場前往京都車站｜交通：JR HARUKA
14:45－16:00｜下午｜飯店入住、整理行李｜第一晚住宿預估NT\$12,000
16:40－17:30｜下午｜八坂神社參拜及攝影｜交通：步行
17:30－18:30｜傍晚｜祇園花見小路周邊公共道路散策｜交通：步行
第1天雨天備案｜取消戶外散策，改為室內商場
第1天預估費用：NT\$40,400。
【第2天｜嵐山】
09:30－10:15｜早上｜嵐山竹林小徑散策、自然風景攝影｜免費
10:15－10:30｜早上｜步行前往天龍寺，保留休息時間
10:30－11:45｜早上｜天龍寺、曹源池庭園及日式建築欣賞｜預估NT\$180
14:00－14:45｜下午｜渡月橋及桂川河畔散策、風景攝影
16:45－18:00｜傍晚｜飯店休息｜第二晚住宿預估NT\$12,000
【第3天｜清水寺】
08:00－08:40｜早上｜前往清水寺周邊｜交通：計程車
08:40－10:00｜早上｜清水寺參拜、清水舞台及古都風景攝影
10:00－11:00｜早上｜三年坂、二年坂古街散策及日式町家攝影
12:30－13:30｜中午｜錦市場美食巡禮、京都特色小吃
15:15－17:00｜下午｜京都車站前往關西機場｜交通：JR HARUKA
【全程預算統計】
全程預算合計：NT\$80,000。
【京都三日景點路線】
第1天主要步行路線｜八坂神社至花見小路｜約660公尺
第2天主要步行路線｜竹林小徑、天龍寺、渡月橋｜約1.17公里
第3天主要步行路線｜清水寺至三年坂｜約570公尺
【官方資料來源】
京都官方旅遊資訊：https://kyoto.travel/tw/
【出發前注意事項】
所有行程尚未預訂。
''';
    final t=importPlainTravelText(raw);
    final data=t['data'] as Map;
    expect(t['name'],'京都三日・古都慢旅');
    expect(t['budget'],80000);
    final rows=data['每日行程'] as List;
    expect(rows,hasLength(15));
    expect(rows.map((e)=>itineraryDayLabel(e['text'] as String)).toSet(),{'第1天','第2天','第3天'});
    final spots=(data['景點收藏'] as List).map((e)=>e['text']).toList();
    expect(spots,containsAll(['八坂神社','祇園花見小路','嵐山竹林小徑','天龍寺','曹源池庭園','渡月橋','清水寺','清水舞台','三年坂','二年坂','錦市場']));
    expect(spots.where((e)=>e.toString().endsWith('花見小路')),hasLength(1));
    expect(data['交通票券'],isNotEmpty);
    expect(data['住宿管理'],hasLength(2));
    expect(data['旅遊記帳'],isNull);
    expect((data['旅行日記'] as List).any((e)=>e['text'].toString().contains('官方旅遊資訊')),isTrue);
    expect(parseTravelText(encodeReadableBackup([t])).single,t);
  });
  test('舊版行程可重新辨識，不把已帶日期的時間行誤認為標題',(){
    final t=importPlainTravelText('第1天｜08:00－09:00｜早上｜八坂神社參拜\n第2天｜09:00－10:00｜早上｜清水寺參觀');
    expect(t['data']['每日行程'],hasLength(2));
    expect(t['data']['景點收藏'],hasLength(2));
  });
  test('AI 具名住宿推薦優先、完整行李逐項匯入且不自動勾選',(){
    const raw='''
旅遊名稱：測試兩日遊
總預算：新臺幣30,000元
【住宿管理】
首選：測試甲飯店｜京都車站周邊｜2晚｜房價及空房待確認｜尚未預訂
備選：測試乙飯店｜交通便利｜待確認｜尚未預訂
【第1天｜抵達】
15:00－16:00｜下午｜飯店入住、休息
【行李清單】
- [ ] 護照
- [x] 充電器
- 雨具
【官方資料來源】
待確認
''';
    final trip=importAITravelText(raw);
    final data=trip['data'] as Map;
    expect((data['住宿管理'] as List).first['text'],contains('測試甲飯店'));
    expect(data['住宿管理'],hasLength(3));
    expect((data['行李清單'] as List).map((e)=>e['text']),['護照','充電器','雨具']);
    expect((data['行李清單'] as List).every((e)=>e['done']==false),isTrue);
    expect(hotelCandidateName('首選：測試甲飯店｜地址'),'測試甲飯店');
    expect(parseTravelText(encodeReadableBackup([trip])).single,trip);
    expect(travelPromptFromText('京都'),contains('【住宿管理】'));
    expect(travelPromptFromText('京都'),contains('【行李清單】'));
  });
  test('缺少行李或飯店的 AI 回答保留基本清單並清楚標示未取得推薦',(){
    final t=importAITravelText('我的旅程\n早上：出發');
    expect(t['data']['行李清單'],hasLength(basicPackingItems.length));
    expect(t['data']['住宿管理'].first['text'],contains('尚未取得'));
  });

  test('使用者京都賞櫻原始格式：14 件行李、同一間具名飯店、合併欄位標題及總預算',(){
    final raw='''$kyotoHeader
【第1天｜抵達京都・祇園浪漫賞櫻】
06:00－08:00｜早上｜抵達桃園機場、辦理登機｜機場接駁交通費預估400元
14:30－15:30｜下午｜飯店寄放行李、辦理入住及休息｜第一晚住宿預估2,800元
【第2天｜嵐山櫻花山水・岡崎遊船】
09:30－10:30｜早上｜嵐山渡月橋賞櫻及山水攝影｜免費景點
【第3天｜京都悠閒早晨・返回臺灣】
08:30－09:30｜早上｜飯店休息、整理行李及退房｜免費
$kyotoHotel
【景點收藏】
圓山公園
【全程預算統計】
兩人來回機票：12,000元
調整後預估總支出：29,750元
${kyotoChecklist()}''';
    for(final t in [parseTravelText(raw).single,importAITravelText(raw)]) {
      final d=t['data'] as Map;
      expect(t['name'],'京都三日・櫻花悠閒雙人之旅');
      expect(t['budget'],30000);
      expect(d['每日行程'],hasLength(4));
      final packing=d['行李清單'] as List;
      expect(packing.map((e)=>e['text']),kyotoPacking);
      expect(packing.every((e)=>e['done']==false),isTrue);
      final hotels=d['住宿管理'] as List;
      expect(hotels,hasLength(2));
      expect(hotelCandidateName(hotels.first['text'] as String),'京都八條口艾爾森特飯店（HOTEL ELCIENT KYŌTO）');
      expect(hotels.first['text'],contains('兩晚5,600元'));
      expect(hotels.first['text'],contains('尚未預訂'));
      expect(d['旅遊記帳'],isNull);
    }
  });
  test('舊日記 14 件行李可修復，保留既有清單打勾、原日記與手動飯店；重複修復不增加項目',(){
    Map<String,dynamic> row(String text,{bool done=false})=>{'text':text,'amount':0,'done':done};
    final original=<String,dynamic>{'name':kyotoHeader.substring(5),'budget':0,'data':<String,dynamic>{
      '每日行程':[row('第1天｜08:00－09:00｜早上｜出發')],
      '住宿管理':[row('手動編輯的原住宿')],
      '行李清單':[row('護照',done:true),row('自訂物品')],
      '旅行日記':[for(final line in '$kyotoHeader\n$kyotoHotel\n${kyotoChecklist()}'.split('\n'))if(line.isNotEmpty)row(line)],
    }};
    final before=encodeTripBackup([original]);
    final fixed=recoverImportedTrip(original);
    final data=fixed['data'] as Map;
    expect(fixed['name'],'京都三日・櫻花悠閒雙人之旅');
    expect(fixed['budget'],30000);
    expect(data['行李清單'],hasLength(15));
    expect((data['行李清單'] as List).first['done'],isTrue);
    expect((data['行李清單'] as List).map((e)=>e['text']),containsAll(kyotoPacking));
    expect(data['住宿管理'],hasLength(2));
    expect(data['旅行日記'],original['data']['旅行日記']);
    expect(encodeTripBackup([original]),before);
    expect(recoverImportedTrip(fixed),fixed);
  });
  test('不帶括號的標題與不同核取符號也能匯入',(){
    final t=importPlainTravelText('旅遊名稱：測試\n## 建議行李清單：\n- [ ] 護照\n- ☑ 雨具\n・充電器\n【雨天備案】\n備案');
    final packing=t['data']['行李清單'] as List;
    expect(packing.map((e)=>e['text']),['護照','雨具','充電器']);
    expect(packing.every((e)=>e['done']==false),isTrue);
  });
}
