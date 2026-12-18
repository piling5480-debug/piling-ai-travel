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
  List<Map<String,dynamic>> trips=[]; List<Map<String,dynamic>> alarms=[];
  final names=travelSections;
  final artNames=['calendar','map','flight','hotel','wallet','luggage','journal'];
  @override void initState(){super.initState(); trips=load('trips'); alarms=load('alarms'); mode=widget.prefs.getInt('mode')??1; ticker=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState((){});});}
  List<Map<String,dynamic>> load(String key)=> (jsonDecode(widget.prefs.getString(key)??'[]') as List).map((e)=>Map<String,dynamic>.from(e as Map)).toList();
  Future<void> save() async { await widget.prefs.setString('trips',jsonEncode(trips)); await widget.prefs.setString('alarms',jsonEncode(alarms)); await widget.prefs.setInt('mode',mode); }
  @override void dispose(){ticker?.cancel();super.dispose();}
  void msg(String s){if(mounted)messengerKey.currentState?.showSnackBar(SnackBar(content:Text(s)));}
  Future<String?> ask(String title,{String initial='',String hint='',int lines=3}) async {String value=initial;return showDialog<String>(context:navKey.currentContext!,builder:(c)=>AlertDialog(scrollable:true,title:Text(title),content:TextFormField(initialValue:initial,decoration:InputDecoration(labelText:title,hintText:hint.isEmpty?null:hint),onChanged:(v)=>value=v,maxLines:lines),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('取消')),FilledButton(onPressed:()=>Navigator.pop(c,value.trim()),child:const Text('確認'))]));}
  Future<void> addTrip() async {final n=await ask('旅程名稱');if(n==null||n.isEmpty)return;setState((){trips.add({'name':n,'budget':0,'data':<String,dynamic>{}});selected=trips.length-1;page=1;});await save();}
  Map<String,dynamic>? get trip=>trips.isEmpty?null:trips[selected.clamp(0,trips.length-1).toInt()];
  List<dynamic> entries(String key)=>((trip!['data'] as Map).putIfAbsent(key,()=>[]) as List);
  Future<void> addEntry(String key) async {final s=await ask(key,hint:key=='旅遊記帳'?'項目名稱':'輸入內容、日期或地址');if(s==null||s.isEmpty)return;double amount=0;if(key=='旅遊記帳'){final a=await ask('金額（新臺幣）');if(a==null)return;final v=double.tryParse(a);if(v==null||!v.isFinite||v<0){msg('請輸入有效金額');return;}amount=v;}setState(()=>entries(key).add({'text':s,'amount':amount,'done':false}));await save();}
  Future<void> openMap(String s) async {final u=Uri.https('www.google.com','/maps/search/',{'api':'1','query':s});if(!await launchUrl(u,mode:LaunchMode.externalApplication))msg('無法開啟地圖');}
  Future<void> export() async {if(trip==null)return;try{final font=await PdfGoogleFonts.notoSansTCRegular();final doc=pw.Document();doc.addPage(pw.MultiPage(theme:pw.ThemeData.withFont(base:font),build:(_)=>[pw.Header(text:trip!['name']),for(final k in names)...[pw.Header(level:1,text:k),for(final e in entries(k))pw.Text('${e['text']}${k=='旅遊記帳'?' NT\$${e['amount']}':''}')]]));await Printing.sharePdf(bytes:await doc.save(),filename:'travel.pdf');}catch(e){msg('PDF 匯出失敗，請確認網路與字型');}}
  Future<void> newAlarm() async {final s=await ask('集合地點');if(s==null||s.isEmpty)return;final m=await ask('倒數分鐘',initial:'30');final n=int.tryParse(m??'');if(n==null||n<1||n>1440){msg('請輸入 1 至 1440 分鐘');return;}final id=DateTime.now().millisecondsSinceEpoch%100000000;final end=DateTime.now().millisecondsSinceEpoch+n*60000;final a={'id':id,'end':end,'place':s,'sound':sound,'speech':speech,'vibration':vibration};try{await channel.invokeMethod('schedule',a);setState(()=>alarms.add(a));await save();msg('集合提醒已排程');}on PlatformException catch(e){msg(e.message??'無法排程提醒');}}
  Future<void> cancelAlarm(Map a) async {try{await channel.invokeMethod('cancel',{'id':a['id']});setState(()=>alarms.remove(a));await save();}catch(e){msg('取消失敗');}}
  bool get accountConfigured=>sbUrl.isNotEmpty&&sbKey.isNotEmpty;
  bool get signedIn=>accountConfigured&&Supabase.instance.client.auth.currentSession!=null;
  Future<TripRequest?> requestTrip() async {
    final formKey=GlobalKey<FormState>();
    String destination='',days='3',budget='',pace='悠閒慢遊';
    return showDialog<TripRequest>(context:navKey.currentContext!,builder:(c)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
      title:const Text('設定旅遊需求'),
      content:SingleChildScrollView(child:Form(key:formKey,child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextFormField(decoration:const InputDecoration(labelText:'目的地',hintText:'例如：京都'),onChanged:(v)=>destination=v,validator:(v)=>v==null||v.trim().isEmpty?'請輸入目的地':null),
        const SizedBox(height:12),
        TextFormField(initialValue:days,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'旅遊天數（1～30 天）'),onChanged:(v)=>days=v,validator:(v){final n=int.tryParse(v??'');return n==null||n<1||n>30?'請輸入 1～30 天':null;}),
        const SizedBox(height:12),
        TextFormField(keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'全程總預算（NT\$，選填）'),onChanged:(v)=>budget=v,validator:(v){if(v==null||v.trim().isEmpty)return null;final n=double.tryParse(v);return n==null||!n.isFinite||n<0?'請輸入有效金額':null;}),
        const SizedBox(height:12),
        DropdownButtonFormField<String>(value:pace,isExpanded:true,decoration:const InputDecoration(labelText:'旅行步調'),items:const [
          DropdownMenuItem(value:'悠閒慢遊',child:Text('悠閒慢遊')),
          DropdownMenuItem(value:'經典景點',child:Text('經典景點')),
          DropdownMenuItem(value:'充實探索',child:Text('充實探索'))
        ],onChanged:(v)=>refresh(()=>pace=v!)),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('取消')),
        FilledButton(onPressed:(){if(formKey.currentState!.validate())Navigator.pop(c,TripRequest(destination:destination.trim(),days:int.parse(days),budget:double.tryParse(budget)??0,pace:pace));},child:const Text('確認需求'))],
    )));
  }
  Future<void> storeTrip(Map<String,dynamic> data) async {
    if(!mounted)return;
    setState((){trips.add(data);selected=trips.length-1;page=1;});
    await save();msg('旅程已儲存於本機');
  }
  Future<void> offlinePlan() async {
    final request=await requestTrip();
    if(request==null)return;
    await storeTrip(request.localTrip());
  }
  Future<void> externalPlan() async {
    final request=await requestTrip();
    if(request==null||!mounted)return;
    final result=await showDialog<String>(context:navKey.currentContext!,builder:(c)=>AlertDialog(
      title:const Text('使用外部 AI 規劃'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('會先複製提示詞，再開啟外部 AI。請自行貼上送出，並查證結果。資料不會自動傳送。'),
        const SizedBox(height:12),SelectableText(request.prompt()),
        const SizedBox(height:12),
        FilledButton(onPressed:()=>Navigator.pop(c,'gemini'),child:const Text('複製並開啟 Gemini')),
        const SizedBox(height:8),
        OutlinedButton(onPressed:()=>Navigator.pop(c,'openai'),child:const Text('複製並開啟 ChatGPT')),
        TextButton(onPressed:()=>Navigator.pop(c,'copy'),child:const Text('只複製提示詞')),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('取消'))]));
    if(result==null)return;
    await Clipboard.setData(ClipboardData(text:request.prompt()));
    msg('已複製提示詞，請貼到 AI 對話框');
    if(result!='copy') {
      try { final url=Uri.parse(result=='gemini'?'https://gemini.google.com/':'https://chatgpt.com/');
        if(!await launchUrl(url,mode:LaunchMode.externalApplication))msg('無法開啟外部 AI，提示詞已複製');
      }catch(e){msg('無法開啟外部 AI，提示詞已複製');}
    }
  }
  Future<void> importPlan() async {
    final request=await requestTrip();
    if(request==null)return;
    final raw=await ask('貼上行程文字',hint:'將 AI 或旅行社提供的行程文字貼在這裡，每行會變成可編輯的行程項目。',lines:9);
    if(raw==null||raw.trim().isEmpty)return;
    if(raw.length>100000){msg('行程文字太長，請分段匯入');return;}
    await storeTrip(request.importedTrip(raw));
  }
  Future<void> backupTrips() async {
    if(trips.isEmpty){msg('目前沒有旅程可備份');return;}
    final yes=await showDialog<bool>(context:navKey.currentContext!,builder:(c)=>AlertDialog(
      title:const Text('備份旅程'),content:const Text('備份會複製所有旅程文字至剪貼簿。請貼到自己的安全筆記或本機文件，避免公開分享票券與私人資料。集合提醒不包含在備份內。'),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('取消')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('複製備份'))]));
    if(yes!=true)return;
    await Clipboard.setData(ClipboardData(text:encodeTripBackup(trips)));
    msg('備份已複製，請貼到自己的安全筆記');
  }
  Future<void> restoreTrips() async {
    final raw=await ask('貼上旅程備份',hint:'貼上先前複製的完整備份文字（JSON）',lines:8);
    if(raw==null||raw.isEmpty)return;
    try{
      final restored=decodeTripBackup(raw);
      final existing=trips.map((t)=>jsonEncode(t)).toSet();
      final additions=restored.where((t)=>existing.add(jsonEncode(t))).toList();
      if(additions.isEmpty){msg('沒有新的旅程可匯入');return;}
      if(!mounted)return;
      final yes=await showDialog<bool>(context:navKey.currentContext!,builder:(c)=>AlertDialog(
        title:const Text('確認匯入旅程'),content:Text('將新增 ${additions.length} 筆旅程，不覆蓋現有資料。集合提醒需重新設定。'),
        actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('取消')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('確認匯入'))]));
      if(yes!=true||!mounted)return;
      setState(()=>trips.addAll(additions));await save();msg('已匯入 ${additions.length} 筆旅程');
    }catch(e){msg('備份格式無法辨識，原有旅程未變更');}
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
  Future<void> plan() async {if(api.isEmpty){await externalPlan();return;}if(accountConfigured&&!signedIn){msg('請先登入，或使用外部 AI');return;}final prompt=await ask('旅遊需求',hint:'目的地、日期、人數、預算、步行限制');if(prompt==null||prompt.isEmpty)return;try{final r=await http.post(Uri.parse(api),headers:{'Content-Type':'application/json',if(sbUrl.isNotEmpty&&sbKey.isNotEmpty&&Supabase.instance.client.auth.currentSession!=null)'Authorization':'Bearer ${Supabase.instance.client.auth.currentSession!.accessToken}'},body:jsonEncode({'provider':provider,'prompt':prompt})).timeout(const Duration(seconds:60));if(r.statusCode!=200)throw Exception();final result=jsonDecode(r.body)['text'] as String;if(!mounted)return;final ok=await showDialog<bool>(context:navKey.currentContext!,builder:(c)=>AlertDialog(title:const Text('AI 建議（請查證）'),content:SingleChildScrollView(child:Text(result)),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('關閉')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('儲存為旅程'))]));if(ok==true){setState((){trips.add({'name':prompt,'budget':0,'data':{'每日行程':[{'text':result,'done':false}]}});selected=trips.length-1;page=1;});await save();}}catch(e){msg('AI 連線失敗，請稍後再試');}}
  void detail(String key){if(trip==null){addTrip();return;}navKey.currentState!.push(MaterialPageRoute(builder:(c)=>StatefulBuilder(builder:(c,refresh)=>Scaffold(appBar:AppBar(title:Text(key)),floatingActionButton:FloatingActionButton.extended(onPressed:()async{await addEntry(key);refresh((){});},icon:const Icon(Icons.add),label:const Text('新增')),body:ListView(padding:const EdgeInsets.all(16),children:[if(key=='旅遊記帳')... [Text('已支出 NT\$${entries(key).fold<double>(0,(s,e)=>s+(e['amount'] as num).toDouble())}'),Text('預算 NT\$${trip!['budget']}'),OutlinedButton(onPressed:()async{final v=double.tryParse(await ask('總預算')??'');if(v!=null&&v.isFinite&&v>=0){trip!['budget']=v;await save();refresh((){});}},child:const Text('設定預算'))],for(final e in entries(key))Card(child:ListTile(title:Text(e['text']),subtitle:key=='旅遊記帳'?Text('NT\$${e['amount']}'):null,leading:key=='行李清單'?Checkbox(value:e['done']==true,onChanged:(v)async{e['done']=v;await save();refresh((){});}):null,onTap:()async{final v=await ask('編輯',initial:e['text']);if(v!=null&&v.isNotEmpty){e['text']=v;await save();refresh((){});}},trailing:PopupMenuButton<String>(onSelected:(v)async{if(v=='map'){await openMap(e['text']);}else{entries(key).remove(e);await save();refresh((){});}},itemBuilder:(_)=>[const PopupMenuItem(value:'map',child:Text('開啟地圖')),const PopupMenuItem(value:'delete',child:Text('刪除'))])))])) )));}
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
  List<Widget> tripContent()=>[
    section('我的旅程'),
    FilledButton.icon(onPressed:addTrip,icon:const Icon(Icons.add),label:const Text('新增旅程')),
    if(trips.isEmpty) const Padding(padding:EdgeInsets.all(16),child:Text('還沒有旅程，先建立一趟旅行吧！')),
    for(int i=0;i<trips.length;i++) Card(color:selected==i?TravelPalette.blue:Colors.white,child:ListTile(title:Text(trips[i]['name']),selected:selected==i,onTap:()=>setState(()=>selected=i),leading:const Icon(Icons.route),trailing:selected==i?const Icon(Icons.check_circle):null)),
    if(trip!=null)...[
      section('目前旅程：${trip!['name']}'),
      for(int i=0;i<names.length;i++) Padding(padding:const EdgeInsets.only(bottom:10),child:TravelTile(label:names[i],image:artNames[i],color:TravelPalette.shades[i],horizontal:true,onTap:()=>detail(names[i]))),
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
    Row(children:[const TravelArt('ai',size:60),const SizedBox(width:12),Expanded(child:section('AI 旅遊規劃'))]),
    const SizedBox(height:8),
    Card(color:TravelPalette.mint,child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('本機快速規劃',style:TextStyle(fontWeight:FontWeight.bold,fontSize:19)),
      const SizedBox(height:6),
      const Text('不用登入或 API 金鑰。先建立可編輯的每日行程與行李清單草稿；景點、交通、費用需自行確認。'),
      const SizedBox(height:10),
      FilledButton.icon(onPressed:offlinePlan,icon:const Icon(Icons.calendar_month),label:const Text('建立本機行程')),
    ]))),
    const SizedBox(height:8),
    Card(color:TravelPalette.lilac,child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('外部 AI 協助',style:TextStyle(fontWeight:FontWeight.bold,fontSize:19)),
      const SizedBox(height:6),
      const Text('用 Gemini 或 ChatGPT 規劃。複製需求、開啟外部服務，完成後再貼回 APP。各平台的登入及使用額度依其規定。'),
      const SizedBox(height:10),
      FilledButton.icon(onPressed:externalPlan,icon:const Icon(Icons.auto_awesome),label:const Text('製作 AI 旅遊提示詞')),
      const SizedBox(height:8),
      OutlinedButton.icon(onPressed:importPlan,icon:const Icon(Icons.content_paste),label:const Text('匯入 AI／文字行程')),
    ]))),
    const SizedBox(height:8),
    Card(color:TravelPalette.blue,child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('APP 內建 AI 連線',style:TextStyle(fontWeight:FontWeight.bold,fontSize:19)),
      const SizedBox(height:6),
      Text(api.isEmpty?'尚未部署 AI 後端；可先使用上方兩種方式。':'已設定服務端點，實際連線仍需驗證。'),
      if(api.isNotEmpty)...[
        DropdownButton<String>(isExpanded:true,value:provider,items:const [DropdownMenuItem(value:'gemini',child:Text('Gemini')),DropdownMenuItem(value:'openai',child:Text('OpenAI'))],onChanged:(v)=>setState(()=>provider=v!)),
        FilledButton.icon(onPressed:plan,icon:const Icon(Icons.cloud),label:const Text('連線規劃')),
      ],
    ]))),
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
    section('旅程備份與還原'),
    OutlinedButton.icon(onPressed:backupTrips,icon:const Icon(Icons.content_copy),label:const Text('複製所有旅程備份')),
    const SizedBox(height:8),
    OutlinedButton.icon(onPressed:restoreTrips,icon:const Icon(Icons.restore),label:const Text('貼上備份並匯入')),
    const Padding(padding:EdgeInsets.all(8),child:Text('匯入會保留現有旅程。集合提醒需重新設定。')),
    const SizedBox(height:16),
    const Center(child:Text('V1.0.2・馬卡龍精緻預覽版')),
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
      body:SafeArea(child:ListView(key:PageStorageKey<int>(page),padding:const EdgeInsets.fromLTRB(12,6,12,20),
        children:page==0?homeContent():page==1?tripContent():page==2?alarmContent():page==3?aiContent():settingsContent())),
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
