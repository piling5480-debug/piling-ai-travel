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
  final names=['每日行程','景點收藏','交通票券','住宿管理','旅遊記帳','行李清單','旅行日記'];
  final artNames=['calendar','map','flight','hotel','wallet','luggage','journal'];
  @override void initState(){super.initState(); trips=load('trips'); alarms=load('alarms'); mode=widget.prefs.getInt('mode')??1; ticker=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState((){});});}
  List<Map<String,dynamic>> load(String key)=> (jsonDecode(widget.prefs.getString(key)??'[]') as List).map((e)=>Map<String,dynamic>.from(e as Map)).toList();
  Future<void> save() async { await widget.prefs.setString('trips',jsonEncode(trips)); await widget.prefs.setString('alarms',jsonEncode(alarms)); await widget.prefs.setInt('mode',mode); }
  @override void dispose(){ticker?.cancel();super.dispose();}
  void msg(String s){if(mounted)messengerKey.currentState?.showSnackBar(SnackBar(content:Text(s)));}
  Future<String?> ask(String title,{String initial='',String hint=''}) async {String value=initial;return showDialog<String>(context:navKey.currentContext!,builder:(c)=>AlertDialog(title:Text(title),content:TextFormField(initialValue:initial,decoration:InputDecoration(labelText:title,hintText:hint.isEmpty?null:hint),onChanged:(v)=>value=v,maxLines:3),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('取消')),FilledButton(onPressed:()=>Navigator.pop(c,value.trim()),child:const Text('確認'))]));}
  Future<void> addTrip() async {final n=await ask('旅程名稱');if(n==null||n.isEmpty)return;setState((){trips.add({'name':n,'budget':0,'data':<String,dynamic>{}});selected=trips.length-1;page=1;});await save();}
  Map<String,dynamic>? get trip=>trips.isEmpty?null:trips[selected.clamp(0,trips.length-1).toInt()];
  List<dynamic> entries(String key)=>((trip!['data'] as Map).putIfAbsent(key,()=>[]) as List);
  Future<void> addEntry(String key) async {final s=await ask(key,hint:key=='旅遊記帳'?'項目名稱':'輸入內容、日期或地址');if(s==null||s.isEmpty)return;double amount=0;if(key=='旅遊記帳'){final a=await ask('金額（新臺幣）');if(a==null)return;final v=double.tryParse(a);if(v==null||!v.isFinite||v<0){msg('請輸入有效金額');return;}amount=v;}setState(()=>entries(key).add({'text':s,'amount':amount,'done':false}));await save();}
  Future<void> openMap(String s) async {final u=Uri.https('www.google.com','/maps/search/',{'api':'1','query':s});if(!await launchUrl(u,mode:LaunchMode.externalApplication))msg('無法開啟地圖');}
  Future<void> export() async {if(trip==null)return;try{final font=await PdfGoogleFonts.notoSansTCRegular();final doc=pw.Document();doc.addPage(pw.MultiPage(theme:pw.ThemeData.withFont(base:font),build:(_)=>[pw.Header(text:trip!['name']),for(final k in names)...[pw.Header(level:1,text:k),for(final e in entries(k))pw.Text('${e['text']}${k=='旅遊記帳'?' NT\$${e['amount']}':''}')]]));await Printing.sharePdf(bytes:await doc.save(),filename:'travel.pdf');}catch(e){msg('PDF 匯出失敗，請確認網路與字型');}}
  Future<void> newAlarm() async {final s=await ask('集合地點');if(s==null||s.isEmpty)return;final m=await ask('倒數分鐘',initial:'30');final n=int.tryParse(m??'');if(n==null||n<1||n>1440){msg('請輸入 1 至 1440 分鐘');return;}final id=DateTime.now().millisecondsSinceEpoch%100000000;final end=DateTime.now().millisecondsSinceEpoch+n*60000;final a={'id':id,'end':end,'place':s,'sound':sound,'speech':speech,'vibration':vibration};try{await channel.invokeMethod('schedule',a);setState(()=>alarms.add(a));await save();msg('集合提醒已排程');}on PlatformException catch(e){msg(e.message??'無法排程提醒');}}
  Future<void> cancelAlarm(Map a) async {try{await channel.invokeMethod('cancel',{'id':a['id']});setState(()=>alarms.remove(a));await save();}catch(e){msg('取消失敗');}}
  Future<void> plan() async {if(api.isEmpty){msg('AI 尚未設定伺服器端點');return;}final prompt=await ask('旅遊需求',hint:'目的地、日期、人數、預算、步行限制');if(prompt==null||prompt.isEmpty)return;try{final r=await http.post(Uri.parse(api),headers:{'Content-Type':'application/json',if(sbUrl.isNotEmpty&&sbKey.isNotEmpty&&Supabase.instance.client.auth.currentSession!=null)'Authorization':'Bearer ${Supabase.instance.client.auth.currentSession!.accessToken}'},body:jsonEncode({'provider':provider,'prompt':prompt})).timeout(const Duration(seconds:60));if(r.statusCode!=200)throw Exception();final result=jsonDecode(r.body)['text'] as String;if(!mounted)return;final ok=await showDialog<bool>(context:navKey.currentContext!,builder:(c)=>AlertDialog(title:const Text('AI 建議（請查證）'),content:SingleChildScrollView(child:Text(result)),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('關閉')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('儲存為旅程'))]));if(ok==true){setState((){trips.add({'name':prompt,'budget':0,'data':{'每日行程':[{'text':result,'done':false}]}});selected=trips.length-1;page=1;});await save();}}catch(e){msg('AI 連線失敗，請稍後再試');}}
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
    final next=alarms.where((a)=>remaining(a)>0).toList()..sort((a,b)=>(a['end'] as int).compareTo(b['end'] as int));
    return [
      TravelHero(tripName:trip?['name']?.toString(),onTrip:(){if(trip==null){addTrip();}else{setState(()=>page=1);}},onPlan:()=>setState(()=>page=3)),
      const SizedBox(height:12),
      if(next.isNotEmpty) alarmCard(next.first,compact:true),
      TravelTile(label:'智慧集合計時',image:'alarm',color:TravelPalette.peach,horizontal:true,onTap:()=>setState(()=>page=2)),
      section('旅行百寶箱'),
      LayoutBuilder(builder:(context, box){
        final scale=MediaQuery.textScalerOf(context).scale(16)/16;
        final cols=mode==2||scale>1.65||box.maxWidth<310?1:box.maxWidth>=720?4:2;
        final w=(box.maxWidth-(cols-1)*12)/cols;
        return Wrap(spacing:12,runSpacing:12,children:[
          for(int i=0;i<names.length;i++) SizedBox(width:w,child:TravelTile(label:names[i],image:artNames[i],color:TravelPalette.shades[i],horizontal:cols==1,onTap:()=>detail(names[i]))),
          SizedBox(width:w,child:TravelTile(label:'AI 旅遊規劃',image:'ai',color:TravelPalette.lilac,horizontal:cols==1,onTap:()=>setState(()=>page=3))),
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
    Row(children:[const TravelArt('ai'),const SizedBox(width:16),Expanded(child:section('AI 旅遊規劃'))]),
    const SizedBox(height:16),
    Card(color:TravelPalette.lilac,child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('選擇 AI 引擎'),
      DropdownButton<String>(isExpanded:true,value:provider,items:const [DropdownMenuItem(value:'gemini',child:Text('Gemini')),DropdownMenuItem(value:'openai',child:Text('OpenAI'))],onChanged:(v)=>setState(()=>provider=v!)),
      Text(api.isEmpty?'尚未設定 AI 服務':'AI 建議須自行查證'),
      const SizedBox(height:12),FilledButton.icon(onPressed:plan,icon:const Icon(Icons.auto_awesome),label:const Text('輸入旅遊需求')),
    ]))),
  ];
  List<Widget> settingsContent()=>[
    Row(children:[
      ClipRRect(borderRadius:BorderRadius.circular(20),child:Image.asset('assets/brand/mascot.webp',width:84,height:84,semanticLabel:'碧玲Q版人物')),
      const SizedBox(width:16),Expanded(child:section('我的旅行管家')),
    ]),
    const SizedBox(height:16),
    section('字體大小'),
    for(final item in ['標準','舒適大字','特大字'])
      RadioListTile<int>(title:Text(item),value:['標準','舒適大字','特大字'].indexOf(item),groupValue:mode,onChanged:(v){if(v!=null){setState(()=>mode=v);save();}}),
    const SizedBox(height:12),
    const Card(color:TravelPalette.mint,child:ListTile(leading:Icon(Icons.phone_android),title:Text('訪客模式'),subtitle:Text('旅程資料儲存於本機'))),
    const SizedBox(height:12),
    FilledButton.icon(onPressed:()async{if(sbUrl.isEmpty||sbKey.isEmpty){msg('尚未設定 Google 登入');return;}try{await Supabase.instance.client.auth.signInWithOAuth(OAuthProvider.google,redirectTo:'com.piling.aitravel://login-callback');}catch(e){msg('登入失敗');}},icon:const Icon(Icons.login),label:const Text('Google 登入')),
    const SizedBox(height:20),
    const Center(child:Text('V1.0.1・馬卡龍預覽版')),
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
      appBar:AppBar(title:const Text('碧玲のAI旅行管家',style:TextStyle(fontWeight:FontWeight.bold))),
      body:SafeArea(child:ListView(key:PageStorageKey<int>(page),padding:const EdgeInsets.fromLTRB(16,8,16,24),
        children:page==0?homeContent():page==1?tripContent():page==2?alarmContent():page==3?aiContent():settingsContent())),
      bottomNavigationBar:NavigationBar(selectedIndex:page,onDestinationSelected:(v)=>setState(()=>page=v),destinations:const [
        NavigationDestination(icon:Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home),label:'首頁'),
        NavigationDestination(icon:Icon(Icons.map_outlined),label:'旅程'),
        NavigationDestination(icon:Icon(Icons.alarm),label:'集合'),
        NavigationDestination(icon:Icon(Icons.auto_awesome),label:'AI'),
        NavigationDestination(icon:Icon(Icons.person_outline),label:'我的'),
      ]),
    ),
  );
}
