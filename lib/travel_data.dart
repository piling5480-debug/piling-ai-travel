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

/// 解析每日標題和時間活動，將明確景點、交通、住宿與附註分流。
/// 只從原文取材，不查詢或杜撰地點，也不把預估支出當作實際消費。
String? itineraryDayLabel(String text) {
  final m=RegExp(r'^第\s*([0-9一二三四五六七八九十兩]+)\s*[天日](?:\s*[｜|：:]|\b)').firstMatch(text);
  if(m==null)return null;
  return '第${m.group(1)}天';
}
String _cleanLine(String value) {
  var line=value.trim().replaceFirst(RegExp(r'^#{1,6}\s*'),'').replaceFirst(RegExp(r'^(?:[-*•]\s+)'),'').trim();
  if(line.startsWith('**')&&line.endsWith('**')&&line.length>4)line=line.substring(2,line.length-2).trim();
  return line;
}
const basicPackingItems=['證件與身分證明','交通票券／訂房資料','手機、充電器與行動電源','換洗衣物','盥洗用品','個人常備藥品','雨具','飲水與隨身用品'];
String packingItemText(String line) {
  var result=line.trim();
  final marker=RegExp(r'^(?:\[[ xX]\]|(?:✅|🔲|◻️)|[☐☑☒□■✓✔]|\d+[.、)]|[-*•・])\s*');
  while(marker.hasMatch(result)) { result=result.replaceFirst(marker,'').trim(); }
  return result;
}
final _packingHeading=RegExp(r'^(?:(?:建議|推薦|旅行|旅遊|行前|必備|AI\s*)?行李(?:清單|檢查表)|打包清單|必帶物品)(?:[：:]|[（(].*[）)])?$');
final _hotelStart=RegExp(r'^(?:首選|備選[一二三123]?|推薦飯店|飯店名稱|住宿名稱|旅館名稱|酒店名稱)\s*[:：]\s*');
final _metaLabels=r'旅遊名稱|旅程名稱|行程名稱|旅行名稱|全程總預算|總預算|旅遊天數|旅遊人數|建議日期|旅行步調|交通方式|每日步行目標|費用計算|旅遊日期|規劃假設|費用換算';
final _metadata=RegExp('^(?:$_metaLabels)\\s*[:：]');
final _joinedMetadata=RegExp('\\s+(?=(?:$_metaLabels)\\s*[:：])');
Iterable<String> _travelLines(String raw) sync* {
  for(final line in raw.split(RegExp(r'\r?\n')).map(_cleanLine)) {
    if(line.isEmpty)continue;
    if(_metadata.hasMatch(line)) { yield* line.split(_joinedMetadata); }
    else if(_packingHeading.hasMatch(line)) { yield '【行李清單】'; }
    else { yield line; }
  }
}
List<String> _groupHotelLines(List<String> lines) {
  final result=<String>[];
  for(final line in lines) {
    final field=RegExp(r'^[^｜|：:]{1,18}\s*[:：]').hasMatch(line);
    if(result.isNotEmpty&&field&&!_hotelStart.hasMatch(line)&&_hotelStart.hasMatch(result.last)) {
      result[result.length-1]='${result.last}｜$line';
    } else { result.add(line); }
  }
  return result;
}
String hotelCandidateName(String line) {
  final first=line.split(RegExp(r'[｜|\n]')).first.trim();
  return first.replaceFirst(RegExp(r'^(?:首選|備選[一二三123]?|推薦飯店|推薦|飯店名稱|住宿名稱|旅館名稱|酒店名稱)\s*[:：]\s*'),'').trim();
}
final _timeStart=RegExp(r'^\d{1,2}[:：]\d{2}');
final _dayHeading=RegExp(r'^【?\s*第\s*([0-9一二三四五六七八九十兩]+)\s*[天日]\s*(?:[｜|：:]\s*.*)?】?$');
bool _isDayHeading(String l)=>_dayHeading.hasMatch(l)&&!RegExp(r'[｜|：:]\s*\d{1,2}[:：]\d{2}').hasMatch(l)&&(l.startsWith('【')||l.contains('｜')||l.contains('|')||RegExp(r'^第\s*[0-9一二三四五六七八九十兩]+\s*[天日]$').hasMatch(l));
final _titleField=RegExp(r'^(?:旅遊名稱|旅程名稱|行程名稱|旅行名稱)\s*[:：]\s*(.+)$');
final _budgetField=RegExp(r'^(?:全程總預算|全程預算合計|總預算)\s*[:：]\s*(?:新[臺台]幣|[臺台]幣|NT\$|TWD|\$)?\s*([0-9,]+(?:\.[0-9]+)?)\s*(萬)?');
final _placePattern=RegExp(r'(三年坂|二年坂|[\u3400-\u9fffA-Za-z0-9・]{1,30}?(?:神社|寺廟|寺院|寺|竹林小徑|小徑|庭園|森林公園|公園|博物館|美術館|紀念館|古街|老街|市場|商店街|河畔|小路|橋|三年坂|二年坂|舞台|瀑布|城堡|海灘|海岸|教堂|廣場|步道|展望台|溫泉))');
final _placeAction=RegExp(r'參拜|參觀|散策|散步|欣賞|攝影|美食巡禮|體驗|遊覽|選購|漫遊|探索|觀景|逛|走訪|拜訪');
String _activityText(String line) {
  final cleaned=line.replaceFirst(RegExp(r'^第\s*[0-9一二三四五六七八九十兩]+\s*[天日]\s*[｜|]'),'');
  final pieces=cleaned.split(RegExp(r'[｜|]')).map((x)=>x.trim()).toList();
  if(pieces.length>=3&&_timeStart.hasMatch(pieces.first))return pieces[2];
  return line.replaceFirst(RegExp(r'^(?:早上|中午|下午|晚上|傍晚|上午|清晨)\s*[:：]\s*'),'');
}
Iterable<String> _placesFrom(String activity,{bool route=false}) sync* {
  if(!route&&RegExp(r'^(?:步行前往|前往|返回|抵達|搭車|搭機|轉乘|乘車)').hasMatch(activity))return;
  for(var part in activity.split(RegExp(r'[、，,；;]|至|→'))) {
    part=part.trim().replaceFirst(RegExp(r'^(?:參觀|遊覽|走訪|拜訪|漫遊|逛逛|到訪|前往|到|遊覽京都的|在)\s*'),'');
    final match=_placePattern.firstMatch(part);
    if(match==null)continue;
    final name=match.group(1)!.replaceFirst(RegExp(r'^(?:參觀|參拜|遊覽|拜訪|散步|散策|走訪|欣賞|逛)'),'');
    if(name.length<2||name.length>32||RegExp(r'^(?:飯店|機場|店家|主要|附近|自然風景|日式建築|室內|周邊|交通|搭車|步行)').hasMatch(name))continue;
    // 不把「前往景點」的交通活動誤當景點，也不猜測名稱缺失的泛稱。
    if(route||_placeAction.hasMatch(activity)||name==part)yield name;
  }
}

Map<String,dynamic> importPlainTravelText(String raw,{String title=''}) {
  if(raw.trim().isEmpty||raw.length>100000) throw const FormatException('請輸入 1 至 100000 字的旅遊文字');
  final lines=_travelLines(raw).toList();
  if(lines.isEmpty) throw const FormatException('沒有可匯入的文字');
  final hasDayHeaders=lines.any(_isDayHeading);
  String? named;
  for(final line in lines){final match=_titleField.firstMatch(line);if(match!=null){named=match.group(1);break;}}
  final headline=lines.first;
  final name=title.trim().isNotEmpty?title.trim():named??(headline.length<=50&&headline.isNotEmpty?headline:'匯入旅程');
  num budget=0;
  final data=<String,dynamic>{};
  final placeNames=<String>[];
  final explicitHotels=<String>[];
  void add(String key,String text) {
    final rows=data.putIfAbsent(key,()=> <Map<String,dynamic>>[]) as List;
    if(!rows.any((item)=>item['text']==text))rows.add({'text':text,'amount':0,'done':false});
  }
  void addPlace(String place) {
    // 路線與活動中的同名地點只收藏一次；保留較完整的原文名稱。
    final idx=placeNames.indexWhere((old)=>old==place||(old.length>=3&&place.endsWith(old))||(place.length>=3&&old.endsWith(place)));
    if(idx<0){placeNames.add(place);}
    else if(place.length>placeNames[idx].length){placeNames[idx]=place;}
  }
  String? day;
  String phase=hasDayHeaders?'intro':'daily';
  for(final line in lines) {
    final budgetMatch=_budgetField.firstMatch(line);
    if(budgetMatch!=null) {
      final value=num.tryParse(budgetMatch.group(1)!.replaceAll(',',''))??0;
      final amount=value*(budgetMatch.group(2)=='萬'?10000:1);
      if(amount.isFinite&&amount>=0)budget=amount;
    }
    if(_titleField.hasMatch(line)){add('旅行日記',line);continue;}
    final header=_dayHeading.firstMatch(line);
    if(header!=null&&_isDayHeading(line)) {
      day='第${header.group(1)}天';phase='daily';continue;
    }
    if(line.startsWith('【')&&line.endsWith('】')) {
      final content=line.substring(1,line.length-1);
      if(content.contains('景點路線')||content.contains('主要路線'))phase='routes';
      else if(content.contains('景點收藏')||content=='景點')phase='attractions';
      else if(content=='每日行程')phase='daily';
      else if(content=='交通票券')phase='transport';
      else if(RegExp(r'住宿|飯店|旅館|酒店').hasMatch(content)&&!content.contains('費用'))phase='hotel';
      else if(RegExp(r'行李|打包|必帶物品').hasMatch(content))phase='packing';
      else phase='notes';
      if(phase=='notes'||phase=='routes')add('旅行日記',line);
      continue;
    }
    if(_metadata.hasMatch(line)||_budgetField.hasMatch(line)
        ||RegExp(r'^第\s*[0-9一二三四五六七八九十兩]+\s*[天日](?:雨天備案|預估費用|行程費用)').hasMatch(line)) {
      add('旅行日記',line);continue;
    }
    if(phase=='routes') {
      add('旅行日記',line);
      final columns=line.split(RegExp(r'[｜|]'));
      if(columns.length>=2)for(final place in _placesFrom(columns[1],route:true))addPlace(place);
      continue;
    }
    if(phase=='attractions'){final places=_placesFrom(line,route:true).toList();if(places.isEmpty){add('景點收藏',line);}else{for(final p in places)addPlace(p);}continue;}
    if(phase=='transport'){add('交通票券',line);continue;}
    if(phase=='hotel'){if(!explicitHotels.contains(line))explicitHotels.add(line);continue;}
    if(phase=='packing'){
      final item=packingItemText(line);
      if(item.isNotEmpty&&!RegExp(r'^(?:必備|證件類|衣物類|用品類|電子類|盥洗類|藥品類)[：:]?$').hasMatch(item))add('行李清單',item);
      continue;
    }
    if(phase=='notes'||phase=='intro'){add('旅行日記',line);continue;}
    final detected=itineraryDayLabel(line);
    if(detected!=null)day=detected;
    final row=day!=null&&detected==null?'$day｜$line':line;
    add('每日行程',row);
    final act=_activityText(line);
    for(final place in _placesFrom(act))addPlace(place);
    if(RegExp(r'(?:搭機|航班|機場接送|HARUKA|JR\s*|計程車|搭乘|高鐵|火車|捷運|地鐵|巴士|公車)').hasMatch(line))add('交通票券',row);
    if(RegExp(r'飯店入住|辦理退房|住宿預估|旅館入住|酒店入住|住宿費').hasMatch(line))add('住宿管理',row);
  }
  for(final place in placeNames)add('景點收藏',place);
  // 明確飯店推薦優先，行程內的入住／退房時間仍保留以便編輯。
  if(explicitHotels.isNotEmpty) {
    final rows=(data['住宿管理'] as List?)??[];
    final groupedHotels=_groupHotelLines(explicitHotels);
    data['住宿管理']=<Map<String,dynamic>>[
      for(final line in groupedHotels) {'text':line,'amount':0,'done':false},
      for(final row in rows) if(!groupedHotels.contains(row['text']))Map<String,dynamic>.from(row as Map),
    ];
  }
  data.putIfAbsent('每日行程',()=>[]);
  // 若只有非結構化的資料，仍保留可編輯原文，不擅自捏造行程。
  if(data['每日行程']!.isEmpty&&data.length<=2&&!hasDayHeaders) {
    for(final line in lines)add('每日行程',line);
  }
  return {'name':name,'budget':budget,'data':data};
}


/// 非破壞式修復舊版誤分類：只從已儲存的旅行日記尋找明確住宿與行李清單，
/// 不刪除原文、不同步覆蓋別人的資料，保留既有項目及勾選狀態。
Map<String,dynamic> recoverImportedTrip(Map<String,dynamic> original) {
  final repaired=decodeTripBackup(encodeTripBackup([original])).single;
  final data=repaired['data'] as Map;
  final notes=(data['旅行日記'] as List?)??[];
  final raw=notes.map((e)=>e['text'] as String).join('\n');
  if(raw.trim().isEmpty)return repaired;
  // 舊版日記包含備份標題或超長內容時不強制截斷。
  final parsed=importPlainTravelText(raw);
  final source=parsed['data'] as Map;
  final packing=(source['行李清單'] as List?)??[];
  final candidates=(source['住宿管理'] as List?)??[];
  final existingPacking=data.putIfAbsent('行李清單',()=> <Map<String,dynamic>>[]) as List;
  final seen=existingPacking.map((e)=>packingItemText(e['text'] as String)).toSet();
  for(final item in packing) {
    if(seen.add(packingItemText(item['text'] as String)))existingPacking.add(Map<String,dynamic>.from(item as Map));
  }
  final existingHotels=data.putIfAbsent('住宿管理',()=> <Map<String,dynamic>>[]) as List;
  final hotelNames=existingHotels.map((e)=>hotelCandidateName(e['text'] as String)).toSet();
  final additions=<Map<String,dynamic>>[];
  for(final item in candidates) {
    final text=item['text'] as String;
    // 只補具名候選，不將入住活動或泛稱當作新的飯店。
    if(_hotelStart.hasMatch(text)&&hotelCandidateName(text).isNotEmpty&&hotelNames.add(hotelCandidateName(text))) {
      additions.add(Map<String,dynamic>.from(item as Map));
    }
  }
  existingHotels.insertAll(0,additions);
  // 僅修正舊版將整行欄位當成名稱的情形，不改自訂名稱。
  final oldName=original['name'] as String;
  if(_joinedMetadata.hasMatch(oldName)&&_travelLines(raw).any(_titleField.hasMatch))repaired['name']=parsed['name'];
  if(original['budget']==0&&(parsed['budget'] as num)>0)repaired['budget']=parsed['budget'];
  return repaired;
}

/// AI 回答匯入時補上基本行李項目（旅行區域、季節專屬項目由 AI 提供）。
Map<String,dynamic> importAITravelText(String raw,{String title=''}) {
  final trip=importPlainTravelText(raw,title:title);
  final data=trip['data'] as Map;
  if((data['行李清單'] as List?)?.isNotEmpty!=true) {
    data['行李清單']=[for(final item in basicPackingItems) {'text':item,'done':false,'amount':0}];
  }
  if((data['住宿管理'] as List?)?.isNotEmpty!=true) {
    data['住宿管理']=[{'text':'尚未取得具名住宿推薦，請向 AI 補充或自行新增（未預訂）。','done':false,'amount':0}];
  }
  return trip;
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
  '請依下列旅遊需求，用臺灣繁體中文規劃適合的行程。第一行「旅遊名稱：…」，第二行「總預算：新臺幣…元」。'
  '先根據目的地、日期、人數、預算、交通便利性及步行限制搜尋並推薦住宿。'
  '使用「【住宿管理】」標題，每行一間飯店，格式「首選：飯店完整名稱（當地語／英文名）｜地區與地址｜入住及退房日期（未指定寫待確認）｜房型及晚數｜每晚及全程預估費用｜最近車站與步行條件｜推薦理由｜官方網站或可信來源｜尚未預訂」。再列1至2間備選；未能查證的名稱、價格、空房、距離及網址不要編造，寫待確認；若沒有搜尋能力，誠實標示未查證。'
  '每日以「【第1天｜主題】」標題開頭，每個活動獨立一行「08:00－09:00｜早上｜景點或活動｜交通及預估費用」，保留休息時間，住宿以首選飯店作為行程起點。'
  '另列「【景點收藏】」每行一個確切景點名稱、「【交通票券】」、「【行李清單】」每行一件可勾選物品，依目的地天候、季節、天數、人數、交通、住宿及旅行活動規劃，含證件、充電設備、衣物、鞋、盥洗用品、個人常備用品及特殊需求。所有行李狀態留空，不代替旅客勾選。'
  '最後列「【全程預算統計】」、「【官方資料來源】」、「【出發前注意事項】」。住宿首選納入總預算，備選不重複計價。使用純文字，不要用 JSON 或表格；未確認資訊寫待確認，絕不聲稱已訂房或預訂。\n\n旅遊需求：\n${request.trim()}';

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
