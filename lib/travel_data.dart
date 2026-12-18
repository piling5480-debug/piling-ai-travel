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

const readableBackupHeader = '碧玲のAI旅行管家｜旅程文字備份';
String _money(num value) => value.toString().replaceFirst(RegExp(r'\.0$'), '');
String _continuation(String value) => value.replaceAll('\r\n','\n').replaceAll('\n','\n    ');

/// 人類可閱讀、可貼進記事本的完整旅程備份；舊 JSON 仍可還原。
String encodeReadableBackup(List<Map<String,dynamic>> trips) {
  final out=StringBuffer('$readableBackupHeader\n');
  for(final trip in trips) {
    out.writeln('\n旅程：${_continuation(trip['name'] as String)}');
    out.writeln('總預算：${_money(trip['budget'] as num)} 元');
    final data=trip['data'] as Map;
    for(final section in travelSections) {
      if(!data.containsKey(section)) continue;
      out.writeln('【$section】');
      for(final item in data[section] as List) {
        out.writeln("- [${item['done']==true?'x':' '}] ${_continuation(item['text'] as String)}");
        final amount=item['amount']??0;
        if(amount!=0||section=='旅遊記帳') out.writeln('  金額：${_money(amount as num)} 元');
      }
    }
    out.writeln('── 旅程結束 ──');
  }
  return out.toString();
}

/// 一般行程文字保留每個非空白行，包含日次標題；不捏造景點或時間。
Map<String,dynamic> importPlainTravelText(String raw,{String title=''}) {
  if(raw.trim().isEmpty||raw.length>100000) throw const FormatException('請輸入 1 至 100000 字的旅遊文字');
  final lines=raw.split(RegExp(r'\r?\n')).map((line)=>line.trim()).where((line)=>line.isNotEmpty).toList();
  if(lines.isEmpty) throw const FormatException('沒有可匯入的文字');
  final headline=lines.first.replaceFirst(RegExp(r'^#+\s*'),'');
  final name=title.trim().isNotEmpty?title.trim():headline.length<=50&&headline.isNotEmpty?headline:'匯入旅程';
  return {'name':name,'budget':0,'data':{'每日行程':[for(final line in lines) {'text':line,'amount':0,'done':false}]}};
}

List<Map<String,dynamic>> parseTravelText(String raw,{String title=''}) {
  if(raw.length>5000000) throw const FormatException('備份過大');
  final text=raw.replaceAll('\r\n','\n').trimLeft();
  if(text.startsWith('{')) return decodeTripBackup(text);
  if(!text.startsWith(readableBackupHeader)) return [importPlainTravelText(raw,title:title)];
  final lines=text.split('\n');
  if(lines.first!=readableBackupHeader) throw const FormatException('備份標題不符');
  final result=<Map<String,dynamic>>[];
  Map<String,dynamic>? trip;
  List<Map<String,dynamic>>? section;
  Map<String,dynamic>? item;
  bool nameContinuation=false;
  bool budgetSeen=false;
  for(final line in lines.skip(1)) {
    if(line.startsWith('    ')) {
      if(trip==null) throw const FormatException('備份格式不完整');
      if(nameContinuation){trip['name']='${trip['name']}\n${line.substring(4)}';}
      else if(item!=null){item['text']='${item['text']}\n${line.substring(4)}';}
      else{throw const FormatException('備份文字位置不正確');}
    } else if(line.startsWith('旅程：')) {
      if(trip!=null) throw const FormatException('上一趟旅程缺少結尾');
      trip={'name':line.substring(3),'budget':0,'data':<String,dynamic>{}};
      section=null;item=null;nameContinuation=true;budgetSeen=false;
    } else if(line.startsWith('總預算：')) {
      if(trip==null||!nameContinuation||budgetSeen||!line.endsWith(' 元')) throw const FormatException('預算欄位錯誤');
      final amount=num.tryParse(line.substring(4,line.length-2));
      if(amount==null||!amount.isFinite||amount<0) throw const FormatException('預算金額錯誤');
      trip['budget']=amount;nameContinuation=false;budgetSeen=true;
    } else if(line.startsWith('【')&&line.endsWith('】')) {
      if(trip==null||!budgetSeen) throw const FormatException('缺少旅程名稱或預算');
      final key=line.substring(1,line.length-1);
      final data=trip['data'] as Map;
      if(!travelSections.contains(key)||data.containsKey(key)) throw const FormatException('旅程分類錯誤');
      section=<Map<String,dynamic>>[];data[key]=section;item=null;nameContinuation=false;
    } else if(line.startsWith('- [ ] ')||line.startsWith('- [x] ')) {
      if(section==null) throw const FormatException('缺少旅程分類');
      item={'text':line.substring(6),'amount':0,'done':line[3]=='x'};
      section.add(item);nameContinuation=false;
    } else if(line.startsWith('  金額：')) {
      if(item==null||!line.endsWith(' 元')) throw const FormatException('支出金額錯誤');
      final amount=num.tryParse(line.substring(5,line.length-2));
      if(amount==null||!amount.isFinite||amount<0) throw const FormatException('支出金額錯誤');
      item['amount']=amount;
    } else if(line=='── 旅程結束 ──') {
      if(trip==null||!budgetSeen||(trip['name'] as String).trim().isEmpty) throw const FormatException('旅程備份不完整');
      result.add(trip);trip=null;section=null;item=null;nameContinuation=false;budgetSeen=false;
    } else if(line.trim().isNotEmpty) {
      throw const FormatException('備份文字格式不完整');
    }
  }
  if(trip!=null||result.isEmpty) throw const FormatException('備份缺少完整旅程');
  return decodeTripBackup(encodeTripBackup(result));
}

String travelPromptFromText(String request) =>
  '請依下列旅遊需求，用臺灣繁體中文規劃適合的行程。逐日列出早上、中午、下午及晚上的活動、交通、休息時間與預估費用，每個項目獨立一行，使用純文字，不要用 JSON 或表格。請提供可查證的資料來源，無法確認的景點、價格、營業時間或班次寫「待確認」，不要聲稱已預訂。\n\n旅遊需求：\n${request.trim()}';

/// 本機草稿使用同一份自然語言需求；天數不明時先產生一天。
Map<String,dynamic> localDraftFromText(String request,{String title=''}) {
  final m=RegExp(r'(\d{1,2})\s*(?:天|日)').firstMatch(request);
  final days=(int.tryParse(m?.group(1)??'')??1).clamp(1,30).toInt();
  final name=title.trim().isNotEmpty?title.trim():'旅行草稿・$days 日';
  final budgetMatch=RegExp(r'預算\s*[:：]?\s*(?:NT\$|新臺幣|台幣)?\s*([0-9,]+(?:\.[0-9]+)?)\s*(萬)?').firstMatch(request);
  final base=double.tryParse((budgetMatch?.group(1)??'').replaceAll(',',''))??0;
  final budget=base*(budgetMatch?.group(2)=='萬'?10000:1);
  final pace=request.contains('充實')||request.contains('緊湊')?'充實探索':request.contains('經典')?'經典景點':'悠閒慢遊';
  final t=TripRequest(destination:name,days:days,budget:budget.isFinite?budget:0,pace:pace).localTrip();
  t['name']=name;
  (t['data']['旅行日記'] as List).add({'text':'原始旅行需求：$request','amount':0,'done':false});
  return t;
}
