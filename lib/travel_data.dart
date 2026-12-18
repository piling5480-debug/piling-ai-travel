import 'dart:convert';

/// 本機草稿不推測真實景點、價格、營業時間或交通班次。
class TripRequest {
  final String destination, pace;
  final int days;
  final double budget;
  const TripRequest({required this.destination, required this.days, required this.budget, required this.pace});

  String prompt() => '請用臺灣繁體中文規劃「$destination」$days 天旅遊，旅行步調：$pace，'
      '${budget > 0 ? '全程總預算新臺幣 ${budget.toStringAsFixed(0)} 元' : '預算尚未確定'}。'
      '請逐日列出早、中、晚時間、景點與交通，保留休息及移動時間，'
      '附上預估費用、雨天備案與官方資料來源。無法查證的景點、營業時間及交通資訊標註待確認；'
      '不要聲稱已預訂。以每一活動獨立一行的純文字輸出，方便匯入旅行管家。';

  Map<String,dynamic> localTrip() {
    Map<String,dynamic> item(String text) => {'text':text,'amount':0,'done':false};
    final relaxed = pace == '悠閒慢遊';
    final itinerary = <Map<String,dynamic>>[];
    for (var i=1;i<=days;i++) {
      itinerary.addAll([
        item('第 $i 天｜早上：${i==1 ? '抵達及確認交通、寄放行李' : '早餐、確認當日路線與第一個景點'}（自行填寫）'),
        item('第 $i 天｜中午：午餐、休息及移動緩衝（自行填寫）'),
        item('第 $i 天｜下午：${relaxed ? '一處主要景點及咖啡休息' : '主要景點及附近活動'}（自行填寫）'),
        item('第 $i 天｜晚上：${i==days ? '晚餐、確認返程交通' : '晚餐、住宿及隔日準備'}（自行填寫）'),
      ]);
    }
    return {'name':'$destination・$days 日遊','budget':budget,'data':{
      '每日行程':itinerary,
      '行李清單':['證件及票券','手機及充電器','個人用品','雨具','飲水及個人常備用品'].map(item).toList(),
      '旅行日記':[item('本機規劃草稿：尚未查證實際景點、交通及費用，請自行補充。')],
    }};
  }

  Map<String,dynamic> importedTrip(String text) {
    final lines = text.split(RegExp(r'\r?\n')).map((x)=>x.trim()).where((x)=>x.isNotEmpty).toList();
    return {'name':'$destination・$days 日遊','budget':budget,'data':{
      '每日行程':[
        for(final line in lines) {'text':line,'amount':0,'done':false}
      ],
      '旅行日記':[{'text':'外部 AI／文字匯入：請確認實際資訊及日期。','amount':0,'done':false}]
    }};
  }
}

const travelSections = ['每日行程','景點收藏','交通票券','住宿管理','旅遊記帳','行李清單','旅行日記'];

String encodeTripBackup(List<Map<String,dynamic>> trips) =>
    const JsonEncoder.withIndent('  ').convert({'format':'piling-ai-travel-trips','version':1,'trips':trips});

/// 僅接受已知旅程欄位；拒絕損壞、過大的資料。不匯入鬧鐘。
List<Map<String,dynamic>> decodeTripBackup(String raw) {
  if(raw.length > 5000000) throw const FormatException('備份過大');
  final data=jsonDecode(raw);
  if(data is! Map || data['format']!='piling-ai-travel-trips' || data['version']!=1 || data['trips'] is! List) {
    throw const FormatException('備份格式不符');
  }
  final source=data['trips'] as List;
  if(source.length>2000) throw const FormatException('旅程數量過多');
  final result=<Map<String,dynamic>>[];
  for(final t in source) {
    if(t is! Map || t['name'] is! String || (t['name'] as String).trim().isEmpty || t['data'] is! Map) {
      throw const FormatException('旅程資料不完整');
    }
    final budget=t['budget'];
    if(budget is! num || !budget.isFinite || budget<0) throw const FormatException('預算資料錯誤');
    final sections=<String,dynamic>{};
    final record=t['data'] as Map;
    for(final k in record.keys) {
      if(k is! String || !travelSections.contains(k) || record[k] is! List) throw const FormatException('旅程分類不符');
      final rows=<Map<String,dynamic>>[];
      for(final e in record[k] as List) {
        if(e is! Map || e['text'] is! String) throw const FormatException('行程項目不完整');
        final cost=e['amount']??0;
        if(cost is! num || !cost.isFinite || cost<0) throw const FormatException('金額錯誤');
        rows.add({'text':e['text'],'amount':cost,'done':e['done']==true});
      }
      sections[k]=rows;
    }
    result.add({'name':t['name'],'budget':budget,'data':sections});
  }
  return result;
}
