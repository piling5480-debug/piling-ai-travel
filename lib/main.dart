import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'travel_style.dart';
import 'travel_data.dart';
import 'travel_import_page.dart';
import 'travel_collaboration.dart';

const channel = MethodChannel('com.piling.aitravel/alarm');
const api = String.fromEnvironment('AI_ENDPOINT');
const sbUrl = String.fromEnvironment('SUPABASE_URL');
const sbKey = String.fromEnvironment('SUPABASE_ANON_KEY');
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if(sbUrl.isNotEmpty && sbKey.isNotEmpty) { await Supabase.initialize(url:sbUrl,anonKey:sbKey); }
  runApp(TravelApp(prefs:await SharedPreferences.getInstance()));
}
String clock(int seconds) { final n=seconds.abs(); return '${(n~/3600).toString().padLeft(2,'0')}:${(n~/60%60).toString().padLeft(2,'0')}:${(n%60).toString().padLeft(2,'0')}'; }
class TravelApp extends StatefulWidget { final SharedPreferences prefs; const TravelApp({super.key,required this.prefs}); @override State<TravelApp> createState()=>_TravelState(); }
class _TravelState extends State<TravelApp> {
  final navKey=GlobalKey<NavigatorState>(); final messengerKey=GlobalKey<ScaffoldMessengerState>();
  int page=0, mode=1, selected=0; Timer? ticker; bool sound=true, speech=true, vibration=true; String provider='gemini';
  final aiRequest=TextEditingController(), aiAnswer=TextEditingController(), aiName=TextEditingController();
  final aiResultKey=GlobalKey();
  Timer? draftTimer;
  StreamSubscription<dynamic>? authSub;
  bool aiBusy=false;
  String aiStatus='';
  List<Map<String,dynamic>> trips=[]; List<Map<String,dynamic>> alarms=[];
  final names=travelSections;
  final artNames=['calendar','map','flight','hotel','wallet','luggage','journal'];
  @override void initState(){super.initState(); trips=load('trips'); alarms=load('alarms'); mode=widget.prefs.getInt('mode')??1; aiRequest.text=widget.prefs.getString('aiRequest')??'';
    aiAnswer.text=widget.prefs.getString('aiAnswer')??'';
    aiName.text=widget.prefs.getString('aiName')??'';
    provider=widget.prefs.getString('aiProvider')=='openai'?'openai':'gemini';
    if(accountConfigured)authSub=Supabase.instance.client.auth.onAuthStateChange.listen((_){if(mounted)setState((){});});
    ticker=Timer.periodic(const Duration(seconds:1),(_){if(mounted&&(page==2||page==0&&alarms.isNotEmpty))setState((){});});}
  List<Map<String,dynamic>> load(String key)=> (jsonDecode(widget.prefs.getString(key)??'[]') as List).map((e)=>key=='trips'?editableTrip(Map<String,dynamic>.from(e as Map)):Map<String,dynamic>.from(e as Map)).toList();
  Future<void> save() async { await widget.prefs.setString('trips',jsonEncode(trips)); await widget.prefs.setString('alarms',jsonEncode(alarms)); await widget.prefs.setInt('mode',mode); }
  @override void dispose(){ticker?.cancel();draftTimer?.cancel();authSub?.cancel();aiRequest.dispose();aiAnswer.dispose();aiName.dispose();super.dispose();}
  void msg(String s){if(mounted)messengerKey.currentState?.showSnackBar(SnackBar(content:Text(s)));}
  Future<String?> ask(String title,{String initial='',String hint='',int lines=3}) async {String value=initial;return showDialog<String>(context:navKey.currentContext!,builder:(c)=>AlertDialog(scrollable:true,title:Text(title),content:TextFormField(initialValue:initial,decoration:InputDecoration(labelText:title,hintText:hint.isEmpty?null:hint),onChanged:(v)=>value=v,maxLines:lines),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('取消')),FilledButton(onPressed:()=>Navigator.pop(c,value.trim()),child:const Text('確認'))]));}
  Future<void> addTrip() async {final n=await ask('旅程名稱');if(n==null||n.isEmpty)return;setState((){trips.add({'name':n,'budget':0,'data':<String,dynamic>{}});selected=trips.length-1;page=1;});await save();}
  Map<String,dynamic>? get trip=>trips.isEmpty?null:trips[selected.clamp(0,trips.length-1).toInt()];
  // 匯入器及舊版備份的 Map/List 泛型不同，不能直接對窄型態 Map 使用 putIfAbsent。
  // 先統一可編輯資料形狀，再讀取或建立分類；避免存好後點入畫面發生型態例外。
  Map<String,dynamic> editableTrip(Map<String,dynamic> input) {
    final result=Map<String,dynamic>.from(input);
    final sections=<String,dynamic>{};
    for(final e in (input['data'] as Map).entries) {
      sections[e.key.toString()]=<dynamic>[for(final row in e.value as List) Map<String,dynamic>.from(row as Map)];
    }
    result['data']=sections;return result;
  }
  List<dynamic> entries(String key) {
    final current=trip!;
    final raw=current['data'] as Map;
    final found=raw[key];
    if(found is List)return found;
    final sections=Map<String,dynamic>.from(raw);
    final list=<dynamic>[];
    sections[key]=list;current['data']=sections;return list;
  }
  Future<void> addEntry(String key) async {final s=await ask(key,hint:key=='旅遊記帳'?'項目名稱':'輸入內容、日期或地址');if(s==null||s.isEmpty)return;double amount=0;if(key=='旅遊記帳'){final a=await ask('金額（新臺幣）');if(a==null)return;final v=double.tryParse(a);if(v==null||!v.isFinite||v<0){msg('請輸入有效金額');return;}amount=v;}setState(()=>entries(key).add({'text':s,'amount':amount,'done':false}));await save();}
  Future<void> openMap(String s) async {final u=Uri.https('www.google.com','/maps/search/',{'api':'1','query':s});if(!await launchUrl(u,mode:LaunchMode.externalApplication))msg('無法開啟地圖');}
  Future<void> export() async {if(trip==null)return;try{final font=await PdfGoogleFonts.notoSansTCRegular();final doc=pw.Document();doc.addPage(pw.MultiPage(theme:pw.ThemeData.withFont(base:font),build:(_)=>[pw.Header(text:trip!['name']),for(final k in names)...[pw.Header(level:1,text:k),for(final e in entries(k))pw.Text('${e['text']}${k=='旅遊記帳'?' NT\$${e['amount']}':''}')]]));await Printing.sharePdf(bytes:await doc.save(),filename:'travel.pdf');}catch(e){msg('PDF 匯出失敗，請確認網路與字型');}}
  Future<void> newAlarm() async {final s=await ask('集合地點');if(s==null||s.isEmpty)return;final m=await ask('倒數分鐘',initial:'30');final n=int.tryParse(m??'');if(n==null||n<1||n>1440){msg('請輸入 1 至 1440 分鐘');return;}final id=DateTime.now().millisecondsSinceEpoch%100000000;final end=DateTime.now().millisecondsSinceEpoch+n*60000;final a={'id':id,'end':end,'place':s,'sound':sound,'speech':speech,'vibration':vibration};try{await channel.invokeMethod('schedule',a);setState(()=>alarms.add(a));await save();msg('集合提醒已排程');}on PlatformException catch(e){msg(e.message??'無法排程提醒');}}
  Future<void> cancelAlarm(Map a) async {try{await channel.invokeMethod('cancel',{'id':a['id']});setState(()=>alarms.remove(a));await save();}catch(e){msg('取消失敗');}}
  bool get accountConfigured=>sbUrl.isNotEmpty&&sbKey.isNotEmpty;
  bool get signedIn=>accountConfigured&&Supabase.instance.client.auth.currentSession!=null;
  Future<void> persistDraft() async {
    draftTimer?.cancel();
    final request=aiRequest.text, answer=aiAnswer.text, name=aiName.text, engine=provider;
    await widget.prefs.setString('aiRequest',request);
    await widget.prefs.setString('aiAnswer',answer);
    await widget.prefs.setString('aiName',name);
    await widget.prefs.setString('aiProvider',engine);
  }
  void draftChanged(String _) {
    draftTimer?.cancel();
    draftTimer=Timer(const Duration(milliseconds:350),(){if(mounted)persistDraft();});
  }
  Future<void> storeTrip(Map<String,dynamic> data) async {
    if(!mounted)return;
    setState((){trips.add(editableTrip(data));selected=trips.length-1;page=1;});
    await save();msg('旅程已儲存，可從每日行程及景點收藏查看');
  }
  bool validRequest() {
    if(aiRequest.text.trim().isEmpty){setState(()=>aiStatus='請先輸入旅遊需求，例如「京都 3 天，想悠閒慢遊」。');return false;}
    if(aiRequest.text.length>10000){setState(()=>aiStatus='旅遊需求太長，請縮短至一萬字以內。');return false;}
    return true;
  }
  void revealResult() {
    WidgetsBinding.instance.addPostFrameCallback((_){
      final c=aiResultKey.currentContext;
      if(mounted&&page==3&&c!=null)Scrollable.ensureVisible(c,duration:const Duration(milliseconds:250),alignment:0.05);
    });
  }
  Future<void> openExternalAI({bool copyOnly=false}) async {
    if(!validRequest()||aiBusy)return;
    FocusManager.instance.primaryFocus?.unfocus();
    await persistDraft();
    try {
      await Clipboard.setData(ClipboardData(text:travelPromptFromText(aiRequest.text)));
      if(!mounted)return;
      setState(()=>aiStatus='需求已複製！請到 ${provider=='gemini'?'Gemini':'ChatGPT'} 貼上送出，複製回答後回來按「貼上 AI 回答」。');
      if(!copyOnly){
        final url=Uri.parse(provider=='gemini'?'https://gemini.google.com/':'https://chatgpt.com/');
        if(!await launchUrl(url,mode:LaunchMode.externalApplication)&&mounted)setState(()=>aiStatus='無法開啟 AI，需求已複製。請自行開啟 AI 並貼上。');
      }
    }catch(_){if(mounted)setState(()=>aiStatus='無法完成操作，請重試，或手動複製旅遊需求。');}
  }
  Future<void> runOnlineAI() async {
    if(api.isEmpty||aiBusy||!validRequest())return;
    if(accountConfigured&&!signedIn){setState(()=>aiStatus='請先到「我的」登入，或改用外部 AI。');return;}
    FocusManager.instance.primaryFocus?.unfocus();
    setState((){aiBusy=true;aiStatus='AI 正在規劃，請稍候…';});
    try {
      final session=accountConfigured?Supabase.instance.client.auth.currentSession:null;
      final r=await http.post(Uri.parse(api),headers:{'Content-Type':'application/json',if(session!=null)'Authorization':'Bearer ${session.accessToken}'},body:jsonEncode({'provider':provider,'prompt':travelPromptFromText(aiRequest.text)})).timeout(const Duration(seconds:60));
      if(r.statusCode!=200)throw Exception();
      final answer=jsonDecode(r.body)['text'];
      if(answer is! String||answer.trim().isEmpty)throw Exception();
      if(!mounted)return;
      aiAnswer.text=answer;
      await persistDraft();
      if(mounted){setState(()=>aiStatus='規劃完成，請確認內容後再儲存。');revealResult();}
    }catch(_){if(mounted)setState(()=>aiStatus='AI 連線失敗，請重試或改用外部 AI。原有文字已保留。');}
    finally{if(mounted)setState(()=>aiBusy=false);}
  }
  Future<void> pasteAIAnswer() async {
    try {
      final data=await Clipboard.getData(Clipboard.kTextPlain);
      if(!mounted)return;
      final pasted=data?.text??'';
      if(pasted.trim().isEmpty){setState(()=>aiStatus='剪貼簿沒有文字，請先複製 AI 回答。');return;}
      if(pasted==travelPromptFromText(aiRequest.text)){setState(()=>aiStatus='目前剪貼簿是旅遊需求，請先到 AI 複製回答。');return;}
      if(aiAnswer.text.trim().isNotEmpty&&aiAnswer.text!=pasted) {
        final replace=await showDialog<bool>(context:navKey.currentContext!,builder:(c)=>AlertDialog(title:const Text('更換目前回答？'),content:const Text('會以剪貼簿的新文字取代目前尚未儲存的回答。'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('取消')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('貼上新回答'))]));
        if(replace!=true||!mounted)return;
      }
      if(pasted.length>100000){setState(()=>aiStatus='回答太長，請分段儲存（每次最多十萬字）。');return;}
      aiAnswer.text=pasted;
      setState(()=>aiStatus='已貼上回答，請確認內容再儲存。');
      await persistDraft();revealResult();
    }catch(_){if(mounted)setState(()=>aiStatus='無法讀取剪貼簿，可長按回答欄手動貼上。');}
  }
  Future<void> saveAIAnswer() async {
    try{
      final t=importAITravelText(aiAnswer.text,title:aiName.text);
      final count=(t['data']['每日行程'] as List).length;
      final ok=await showDialog<bool>(context:navKey.currentContext!,builder:(c)=>AlertDialog(scrollable:true,title:const Text('確認儲存旅程'),content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text(t['name'] as String,style:const TextStyle(fontWeight:FontWeight.bold)),Text('每日行程 $count 項，仍可逐項編輯。'),for(final section in ['景點收藏','交通票券','住宿管理','行李清單','旅行日記']) if((t['data'][section] as List?)?.isNotEmpty==true) Text('$section：${(t['data'][section] as List).length} 項'),if((t['budget'] as num)>0) Text('總預算：NT\$${t['budget']}（預估，不是實際支出）'),const SizedBox(height:8),for(final x in (t['data']['每日行程'] as List).take(3))Text('• ${x['text']}',maxLines:3,overflow:TextOverflow.ellipsis),const Text('AI 建議的景點、價格與交通請自行查證。')]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('繼續編輯')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('儲存旅程'))]));
      if(ok!=true||!mounted)return;
      await storeTrip(t);
      aiAnswer.clear();aiStatus='';await persistDraft();
    }on FormatException catch(e){setState(()=>aiStatus=e.message);}
  }
  Future<void> offlinePlan() async {
    if(!validRequest())return;
    FocusManager.instance.primaryFocus?.unfocus();
    final draft=localDraftFromText(aiRequest.text,title:aiName.text);
    await persistDraft();
    await storeTrip(draft);
  }
  Future<void> backupTrips() async {
    if(trips.isEmpty){msg('目前沒有旅程可備份');return;}
    final backup=encodeReadableBackup(trips);
    final yes=await showDialog<bool>(context:navKey.currentContext!,builder:(c)=>AlertDialog(scrollable:true,
      title:const Text('旅程純文字備份'),content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('可貼到安全的記事本、文件或傳給自己。請勿公開票券及私人資料。集合提醒不包含在備份內。'),
        const SizedBox(height:8),SelectableText(backup, maxLines:10),
      ]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('取消')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('複製全部文字'))]));
    if(yes!=true)return;
    await Clipboard.setData(ClipboardData(text:backup));
    msg('純文字備份已複製，可貼到記事本');
  }
  Future<void> restoreTrips() async {
    final restored=await navKey.currentState!.push<List<Map<String,dynamic>>>(MaterialPageRoute(builder:(_)=>const TravelImportPage()));
    if(restored==null||restored.isEmpty||!mounted)return;
    final existing=trips.map((t)=>encodeReadableBackup([t])).toSet();
    final additions=restored.where((t)=>existing.add(encodeReadableBackup([t]))).toList();
    if(additions.isEmpty){final existingIndex=trips.indexWhere((t)=>encodeReadableBackup([t])==encodeReadableBackup([restored.last]));if(existingIndex>=0)setState((){selected=existingIndex;page=1;});msg('旅程已存在，已切換至旅程管理');return;}
    setState((){trips.addAll(additions.map(editableTrip));selected=trips.length-1;page=1;});
    await save();msg('已匯入 ${additions.length} 筆旅程');
  }
  int sectionCount(String key)=>trip==null?0:((trip!['data'] as Map)[key] as List?)?.length??0;
  Future<void> reclassifyTrip() async {
    if(trip==null)return;
    final original=trip!;
    final lines=(original['data'] as Map)['每日行程'] as List?;
    if(lines==null||lines.isEmpty){msg('目前沒有行程文字可整理');return;}
    final raw=lines.map((e)=>e['text'].toString()).join('\n');
    try{
      final title=original['name'] as String;
      final parsed=editableTrip(importPlainTravelText(raw));
      if(parsed['name']=='匯入旅程')parsed['name']=title;
      if((parsed['budget'] as num)==0)parsed['budget']=original['budget'];
      final data=parsed['data'] as Map;
      final prior=original['data'] as Map;
      for(final key in travelSections.where((k)=>k!='每日行程')) {
        final oldItems=prior[key] as List?;
        if(oldItems==null||oldItems.isEmpty)continue;
        final newItems=data.putIfAbsent(key,()=>[]);
        for(final item in oldItems)if(!(newItems as List).any((e)=>e['text']==item['text']))newItems.add(Map<String,dynamic>.from(item as Map));
      }
      parsed['name']='${parsed['name']}（重新分類）';
      final ok=await showDialog<bool>(context:navKey.currentContext!,builder:(c)=>AlertDialog(scrollable:true,title:const Text('重新分類旅程'),content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('會建立一趟重新分類的旅程副本，不會改動或刪除原來的旅程。'),
        for(final key in travelSections)if((data[key] as List?)?.isNotEmpty==true)Text('$key：${(data[key] as List).length} 項'),
      ]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('取消')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('建立分類副本'))]));
      if(ok==true&&mounted)await storeTrip(parsed);
    }on FormatException catch(e){msg(e.message);}
  }
  Future<void> repairImportedTrip() async {
    if(trip==null)return;
    final index=selected.clamp(0,trips.length-1).toInt();
    final original=trips[index];
    try{
      final repaired=recoverImportedTrip(original);
      int count(Map<String,dynamic> t,String key)=>((t['data'] as Map)[key] as List?)?.length??0;
      final packing=count(repaired,'行李清單')-count(original,'行李清單');
      final hotels=count(repaired,'住宿管理')-count(original,'住宿管理');
      final nameChanged=repaired['name']!=original['name'];
      final budgetChanged=repaired['budget']!=original['budget'];
      if(packing==0&&hotels==0&&!nameChanged&&!budgetChanged){msg('未找到可補回的新項目。若原文未保留，可使用 AI 頁重新匯入。');return;}
      final ok=await showDialog<bool>(context:navKey.currentContext!,builder:(c)=>AlertDialog(
        scrollable:true,title:const Text('修復匯入的旅程'),content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(packing>0)Text('新增行李清單 $packing 項'),
          if(hotels>0)Text('新增具名住宿 $hotels 間'),
          if(nameChanged)Text('旅程名稱：${repaired['name']}'),
          if(budgetChanged)Text('總預算：NT\$${repaired['budget']}'),
          const SizedBox(height:12),
          const Text('保留原有旅程、日記、手動修改及既有勾選狀態，不會建立重複旅程。'),
        ]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('取消')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('確認修復'))]));
      if(ok!=true||!mounted)return;
      setState(()=>trips[index]=editableTrip(repaired));
      await save();
      msg('已修復行李 $packing 項、住宿 $hotels 間');
    }on FormatException catch(e){msg(e.message);}
  }
  Widget homeMeeting() {
    final next=alarms.where((a)=>remaining(a)>0).toList()..sort((a,b)=>(a['end'] as int).compareTo(b['end'] as int));
    final active=next.isNotEmpty?next.first:null;
    return Material(color:TravelPalette.peach,borderRadius:BorderRadius.circular(20),clipBehavior:Clip.antiAlias,child:InkWell(
      onTap:()=>setState(()=>page=2),
      child:Padding(padding:const EdgeInsets.all(10),child:Row(children:[
        const TravelArt('alarm',size:54),const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('智慧集合計時',style:TextStyle(fontSize:17,fontWeight:FontWeight.w700)),
          Text(active==null?'尚未設定集合提醒':'${active['place']}・${meetingTime(active)}',style:const TextStyle(fontSize:13)),
          if(active!=null) Text(clock(remaining(active)),style:const TextStyle(fontSize:22,fontWeight:FontWeight.w800)),
        ])),const Icon(Icons.chevron_right),
      ])),
    ));
  }
  void detail(String key) {
    if(trip==null){addTrip();return;}
    navKey.currentState!.push(MaterialPageRoute(builder:(c)=>StatefulBuilder(builder:(c,refresh){
      final rows=entries(key);
      String? currentDay;
      final widgets=<Widget>[];
      if(key=='旅遊記帳')widgets.addAll([
        Text('已支出 NT\$${rows.fold<double>(0,(s,e)=>s+(e['amount'] as num).toDouble())}'),
        Text('預算 NT\$${trip!['budget']}'),
        OutlinedButton(onPressed:()async{final v=double.tryParse(await ask('總預算')??'');if(v!=null&&v.isFinite&&v>=0){trip!['budget']=v;await save();refresh((){});}},child:const Text('設定預算')),
        const Text('匯入的預估費用保留在行程及旅行日記，不列為實際支出。'),
      ]);
      if(key=='行李清單')widgets.add(Card(color:TravelPalette.mint,child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Text('已準備 ${rows.where((e)=>e['done']==true).length}／${rows.length} 項',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:19)),const SizedBox(height:8),LinearProgressIndicator(value:rows.isEmpty?0:rows.where((e)=>e['done']==true).length/rows.length),const SizedBox(height:8),const Text('準備完成後打勾，點選文字可編輯。')]))));
      if((key=='行李清單'||key=='住宿管理')&&sectionCount('旅行日記')>0)widgets.add(OutlinedButton.icon(onPressed:()async{await repairImportedTrip();if(c.mounted)refresh((){});},icon:const Icon(Icons.auto_fix_high),label:const Text('從日記修復住宿與行李')));
      if(key=='住宿管理')widgets.add(const Card(color:TravelPalette.lilac,child:Padding(padding:EdgeInsets.all(12),child:Text('AI 推薦為候選飯店，尚未訂房。請確認實際日期、房價、空房及位置；點選文字可修改。'))));
      if(rows.isEmpty)widgets.add(const Padding(padding:EdgeInsets.all(16),child:Text('尚無項目，可新增內容或由旅程頁匯入文字。')));
      for(final e in rows) {
        final text=e['text'].toString();
        final day=key=='每日行程'?itineraryDayLabel(text):null;
        if(day!=null&&day!=currentDay) {
          currentDay=day;
          widgets.add(Container(margin:const EdgeInsets.only(top:12,bottom:6),padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:TravelPalette.lilac,borderRadius:BorderRadius.circular(14)),child:Text(day,style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold))));
        }
        widgets.add(Card(child:ListTile(title:Text(text),subtitle:key=='旅遊記帳'?Text('NT\$${e['amount']}'):null,
          leading:key=='行李清單'?Checkbox(value:e['done']==true,onChanged:(v)async{e['done']=v;await save();refresh((){});}):null,
          onTap:()async{final v=await ask('編輯',initial:text);if(v!=null&&v.isNotEmpty){e['text']=v;await save();refresh((){});}},
          trailing:PopupMenuButton<String>(onSelected:(v)async{if(v=='map'){await openMap(key=='住宿管理'?hotelCandidateName(text):text);}else{entries(key).remove(e);await save();refresh((){});}},itemBuilder:(_)=>[const PopupMenuItem(value:'map',child:Text('開啟地圖')),const PopupMenuItem(value:'delete',child:Text('刪除'))]))));
      }
      return Scaffold(appBar:AppBar(title:Text('$key（${rows.length}）')),floatingActionButton:FloatingActionButton.extended(onPressed:()async{await addEntry(key);refresh((){});},icon:const Icon(Icons.add),label:const Text('新增')),body:ListView(padding:const EdgeInsets.fromLTRB(16,16,16,100),children:widgets));
    })));
  }
  Widget section(String text) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 12),
    child: Text(text, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
  );
  int remaining(Map a) => ((a['end'] as int)-DateTime.now().millisecondsSinceEpoch) ~/ 1000;
  String meetingTime(Map a) {
    final d=DateTime.fromMillisecondsSinceEpoch(a['end'] as int);
    return '${d.month}/${d.day} ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';
  }
  Widget alarmCard(Map a,{bool compact=false}) {
    final seconds=remaining(a);
    final expired=seconds<=0;
    final color=expired?TravelPalette.pink:seconds<=300?TravelPalette.peach:seconds<=900?TravelPalette.butter:TravelPalette.mint;
    final status=expired?'已到集合時間／逾時':seconds<=300?'請立即返回':seconds<=900?'準備集合':'距離集合';
    return Card(color:color, elevation:0, shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(24)),
      child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[const TravelArt('alarm',size:64),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(status,style:TextStyle(fontWeight:FontWeight.bold,color:expired?TravelPalette.danger:TravelPalette.ink)),
          Text(a['place'].toString()),Text('集合：${meetingTime(a)}'),
        ]))]),
        const SizedBox(height:8),
        FittedBox(fit:BoxFit.scaleDown,child:Text(clock(seconds),style:TextStyle(fontSize:48,fontWeight:FontWeight.w800,color:expired?TravelPalette.danger:TravelPalette.ink))),
        const SizedBox(height:8),
        if(compact) FilledButton(onPressed:()=>setState(()=>page=2),child:const Text('查看集合提醒'))
        else ...[
          OutlinedButton.icon(onPressed:()=>openMap(a['place']),icon:const Icon(Icons.map_outlined),label:const Text('集合地點導航')),
          const SizedBox(height:8),
          TextButton.icon(onPressed:()=>cancelAlarm(a),icon:const Icon(Icons.check_circle_outline),label:const Text('取消／完成')),
        ],
      ])));
  }
  List<Widget> homeContent() {
    return [
      TravelHero(tripName:trip?['name']?.toString(),onTrip:(){if(trip==null){addTrip();}else{setState(()=>page=1);}},onPlan:()=>setState(()=>page=3)),
      const SizedBox(height:10),
      homeMeeting(),
      section('旅行百寶箱'),
      LayoutBuilder(builder:(context, box){
        final scale=MediaQuery.textScalerOf(context).scale(16)/16;
        final cols=mode==2||scale>1.85||box.maxWidth<245?1:box.maxWidth>=740?4:2;
        final w=(box.maxWidth-(cols-1)*10)/cols;
        return Wrap(spacing:10,runSpacing:10,children:[
          for(int i=0;i<names.length;i++) SizedBox(width:w,child:TravelTile(label:names[i],image:artNames[i],color:TravelPalette.shades[i],horizontal:cols==1,dense:true,onTap:()=>detail(names[i]))),
          SizedBox(width:w,child:TravelTile(label:'AI 旅遊規劃',image:'ai',color:TravelPalette.lilac,horizontal:cols==1,dense:true,onTap:()=>setState(()=>page=3))),
        ]);
      }),
      const SizedBox(height:12),
      const Center(child:Text('碧玲のAI生活研究室')),
    ];
  }
  void openCollaboration() {
    navKey.currentState!.push(MaterialPageRoute(builder:(_)=>TravelCollaborationPage(localTrip:trip,client:signedIn?Supabase.instance.client:null,accountConfigured:accountConfigured)));
  }
  List<Widget> tripContent()=>[
    section('我的旅程'),
    FilledButton.icon(onPressed:addTrip,icon:const Icon(Icons.add),label:const Text('新增旅程')),
    const SizedBox(height:8),
    OutlinedButton.icon(onPressed:restoreTrips,icon:const Icon(Icons.content_paste),label:const Text('直接匯入旅遊文字')),
    const SizedBox(height:8),
    FilledButton.icon(onPressed:openCollaboration,icon:const Icon(Icons.groups_outlined),label:const Text('旅伴共享／加入共同旅程')),
    if(trips.isEmpty) const Padding(padding:EdgeInsets.all(16),child:Text('還沒有旅程，先建立一趟旅行吧！')),
    for(int i=0;i<trips.length;i++) Card(color:selected==i?TravelPalette.blue:Colors.white,child:ListTile(title:Text(trips[i]['name']),selected:selected==i,onTap:()=>setState(()=>selected=i),leading:const Icon(Icons.route),trailing:selected==i?const Icon(Icons.check_circle):null)),
    if(trip!=null)...[
      section('目前旅程：${trip!['name']}'),
      if((trip!['budget'] as num)>0)Text('總預算：NT\$${trip!['budget']}'),
      if(sectionCount('旅行日記')>0)Padding(padding:const EdgeInsets.only(bottom:8),child:OutlinedButton.icon(onPressed:repairImportedTrip,icon:const Icon(Icons.auto_fix_high),label:const Text('修復住宿與行李清單'))),
      if(sectionCount('每日行程')>0&&sectionCount('景點收藏')==0)Padding(padding:const EdgeInsets.only(bottom:8),child:OutlinedButton.icon(onPressed:reclassifyTrip,icon:const Icon(Icons.auto_awesome),label:const Text('重新分類已匯入的行程'))),
      for(int i=0;i<names.length;i++) Padding(padding:const EdgeInsets.only(bottom:10),child:TravelTile(label:'${names[i]}（${sectionCount(names[i])} 項）',image:artNames[i],color:TravelPalette.shades[i],horizontal:true,onTap:()=>detail(names[i]))),
      OutlinedButton.icon(onPressed:export,icon:const Icon(Icons.picture_as_pdf),label:const Text('匯出 PDF')),
    ],
  ];
  List<Widget> alarmContent()=>[
    Row(children:[const TravelArt('alarm'),const SizedBox(width:16),Expanded(child:section('智慧集合提醒'))]),
    const SizedBox(height:8),
    FilledButton.icon(onPressed:newAlarm,icon:const Icon(Icons.add_alarm),label:const Text('新增集合倒數')),
    const SizedBox(height:8),
    if(alarms.isEmpty) const Card(color:TravelPalette.mint,child:Padding(padding:EdgeInsets.all(20),child:Text('目前沒有集合提醒。新增一組倒數，就能提醒自己準時集合。'))),
    for(final a in alarms) alarmCard(a),
    section('提醒方式'),
    Card(color:TravelPalette.lilac,child:Column(children:[
      SwitchListTile(title:const Text('鈴聲提醒'),secondary:const Icon(Icons.notifications_active_outlined),value:sound,onChanged:(v)=>setState(()=>sound=v)),
      SwitchListTile(title:const Text('語音播報'),secondary:const Icon(Icons.record_voice_over_outlined),value:speech,onChanged:(v)=>setState(()=>speech=v)),
      SwitchListTile(title:const Text('手機震動'),secondary:const Icon(Icons.vibration),value:vibration,onChanged:(v)=>setState(()=>vibration=v)),
      const ListTile(leading:Icon(Icons.message_outlined),title:Text('文字通知'),subtitle:Text('固定開啟，需允許手機通知權限')),
    ])),
    const SizedBox(height:8),
    OutlinedButton.icon(onPressed:()async{try{await channel.invokeMethod('test',{'sound':sound,'speech':speech,'vibration':vibration});}catch(e){msg('測試失敗');}},icon:const Icon(Icons.volume_up),label:const Text('測試提醒')),
  ];
  List<Widget> aiContent()=>[
    Row(children:[const TravelArt('ai',size:54),const SizedBox(width:12),Expanded(child:section('AI 旅遊規劃'))]),
    const Text('輸入一次需求，AI 規劃每日行程、具名住宿推薦、景點、交通與行李清單，確認後一併儲存。'),
    TextButton.icon(onPressed:restoreTrips,icon:const Icon(Icons.content_paste),label:const Text('已有旅遊文字？直接匯入')),
    const SizedBox(height:10),
    Card(color:TravelPalette.lilac,child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      TextField(key:const ValueKey('ai-name'),controller:aiName,onChanged:draftChanged,decoration:const InputDecoration(labelText:'旅程名稱（選填）',hintText:'例如：京都賞櫻')),
      const SizedBox(height:10),
      TextField(key:const ValueKey('ai-request'),controller:aiRequest,minLines:3,maxLines:6,onChanged:draftChanged,decoration:const InputDecoration(labelText:'你想去哪裡玩？',hintText:'例如：京都 3 天 2 夜，兩人，預算 3 萬，少走路，想看櫻花。',alignLabelWithHint:true)),
      const SizedBox(height:12),
      const Text('選擇 AI 助手',style:TextStyle(fontWeight:FontWeight.bold)),
      Wrap(spacing:8,runSpacing:4,children:[for(final engine in ['gemini','openai']) ChoiceChip(label:Text(engine=='gemini'?'Gemini':'ChatGPT'),selected:provider==engine,onSelected:aiBusy?null:(_){setState(()=>provider=engine);persistDraft();},padding:const EdgeInsets.symmetric(horizontal:12,vertical:8))]),
      if(api.isNotEmpty)...[
        FilledButton.icon(onPressed:aiBusy?null:runOnlineAI,icon:aiBusy?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.auto_awesome),label:Text(aiBusy?'規劃中…':'直接在 APP 產生行程')),
        const SizedBox(height:8),
      ]else const Text('目前使用外部 AI：會自動複製需求，請到 AI 對話貼上送出。'),
      const SizedBox(height:8),
      FilledButton.icon(onPressed:aiBusy?null:()=>openExternalAI(),icon:const Icon(Icons.open_in_new),label:Text('複製需求並開啟 ${provider=='gemini'?'Gemini':'ChatGPT'}')),
      TextButton.icon(onPressed:aiBusy?null:()=>openExternalAI(copyOnly:true),icon:const Icon(Icons.copy),label:const Text('只複製旅遊需求')),
      OutlinedButton.icon(onPressed:aiBusy?null:pasteAIAnswer,icon:const Icon(Icons.content_paste),label:const Text('貼上 AI 回答')),
      if(aiStatus.isNotEmpty) Semantics(liveRegion:true,child:Padding(padding:const EdgeInsets.only(top:8),child:Text(aiStatus,style:const TextStyle(fontWeight:FontWeight.w600)))),
    ]))),
    const SizedBox(height:12),
    Card(key:aiResultKey,color:TravelPalette.mint,child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('行程內容',style:TextStyle(fontWeight:FontWeight.bold,fontSize:20)),
      const Text('可貼上任何一般文字，也可直接修改。'),
      const SizedBox(height:10),
      TextField(key:const ValueKey('ai-answer'),controller:aiAnswer,minLines:5,maxLines:10,onChanged:draftChanged,decoration:const InputDecoration(labelText:'AI 回答或自訂行程',hintText:'第一天：抵達與散步\n第二天：景點與午餐',alignLabelWithHint:true)),
      if(aiStatus.isNotEmpty) Padding(padding:const EdgeInsets.only(top:8),child:Text(aiStatus)),
      const SizedBox(height:10),
      FilledButton.icon(onPressed:aiBusy?null:saveAIAnswer,icon:const Icon(Icons.save_outlined),label:const Text('預覽並儲存旅程')),
      const SizedBox(height:8),
      OutlinedButton.icon(onPressed:aiBusy?null:pasteAIAnswer,icon:const Icon(Icons.content_paste),label:const Text('從剪貼簿貼上')),
    ]))),
    const SizedBox(height:10),
    OutlinedButton.icon(onPressed:aiBusy?null:offlinePlan,icon:const Icon(Icons.calendar_month),label:const Text('免網路建立本機草稿')),
    const Padding(padding:EdgeInsets.all(8),child:Text('本機草稿依需求中的數字天數建立基本安排，景點和交通須自行填寫。')),
  ];
  List<Widget> settingsContent()=>[
    Row(children:[
      ClipRRect(borderRadius:BorderRadius.circular(16),child:Image.asset('assets/brand/mascot.webp',width:62,height:62,semanticLabel:'碧玲Q版人物')),
      const SizedBox(width:12),Expanded(child:section('我的旅行管家')),
    ]),
    section('字體大小'),
    Card(color:TravelPalette.lilac,child:Column(children:[
      for(final item in ['標準','舒適大字','特大字'])
        RadioListTile<int>(title:Text(item),value:['標準','舒適大字','特大字'].indexOf(item),groupValue:mode,onChanged:(v){if(v!=null){setState(()=>mode=v);save();}}),
    ])),
    const SizedBox(height:10),
    section('帳號與旅程資料'),
    Card(color:TravelPalette.mint,child:ListTile(leading:const Icon(Icons.phone_android),title:Text(signedIn?'已登入 Google 帳號':'訪客模式'),subtitle:const Text('目前旅程仍儲存於本機，請定期備份。'))),
    if(accountConfigured)...[
      const SizedBox(height:8),
      FilledButton.icon(onPressed:()async{try{if(signedIn){await Supabase.instance.client.auth.signOut();if(mounted)setState((){});}else{await Supabase.instance.client.auth.signInWithOAuth(OAuthProvider.google,redirectTo:'com.piling.aitravel://login-callback');}}catch(e){msg('登入／登出失敗');}},icon:Icon(signedIn?Icons.logout:Icons.login),label:Text(signedIn?'登出':'Google 登入')),
    ]else const Padding(padding:EdgeInsets.all(10),child:Text('Google 登入尚未完成雲端服務設定。訪客模式可正常使用，不需要登入。')),
    section('旅伴共享'),
    OutlinedButton.icon(onPressed:openCollaboration,icon:const Icon(Icons.groups_outlined),label:const Text('共同旅程與邀請碼')),
    section('旅程備份與還原'),
    OutlinedButton.icon(onPressed:backupTrips,icon:const Icon(Icons.content_copy),label:const Text('複製旅程純文字備份')),
    const SizedBox(height:8),
    OutlinedButton.icon(onPressed:restoreTrips,icon:const Icon(Icons.restore),label:const Text('貼上文字／匯入旅程')),
    const Padding(padding:EdgeInsets.all(8),child:Text('可直接貼一般旅遊文字或完整備份。匯入不覆蓋原有旅程；集合提醒需重新設定。')),
    const SizedBox(height:16),
    const Center(child:Text('V1.0.6・智慧匯入修復版')),
    const Center(child:Text('碧玲のAI生活研究室')),
  ];
  @override Widget build(BuildContext context)=>MaterialApp(
    navigatorKey:navKey,scaffoldMessengerKey:messengerKey,debugShowCheckedModeBanner:false,
    title:'碧玲のAI旅行管家',theme:TravelPalette.theme(mode),themeMode:ThemeMode.light,
    builder:(context,child){
      final media=MediaQuery.of(context);
      final scale=media.textScaler.scale(16)/16*[1.0,1.18,1.36][mode];
      return MediaQuery(data:media.copyWith(textScaler:TextScaler.linear(scale)),child:child!);
    },
    home:Scaffold(
      appBar:AppBar(title:const Text('碧玲のAI旅行管家',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),toolbarHeight:56),
      body:SafeArea(child:page==3?SingleChildScrollView(key:const PageStorageKey<String>('ai-flow'),padding:const EdgeInsets.fromLTRB(12,6,12,20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:aiContent())):ListView(key:PageStorageKey<int>(page),padding:const EdgeInsets.fromLTRB(12,6,12,20),
        children:page==0?homeContent():page==1?tripContent():page==2?alarmContent():settingsContent())),
      bottomNavigationBar:NavigationBar(selectedIndex:page,onDestinationSelected:(v)=>setState(()=>page=v),destinations:const [
        NavigationDestination(icon:TravelArt('hotel',size:30),label:'首頁'),
        NavigationDestination(icon:TravelArt('map',size:30),label:'旅程'),
        NavigationDestination(icon:TravelArt('alarm',size:30),label:'集合'),
        NavigationDestination(icon:TravelArt('ai',size:30),label:'AI'),
        NavigationDestination(icon:CircleAvatar(radius:15,backgroundImage:AssetImage('assets/brand/mascot.webp')),label:'我的'),
      ]),
    ),
  );
}
