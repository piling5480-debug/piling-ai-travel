import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'travel_data.dart';
import 'travel_style.dart';

String roleLabel(String role)=>switch(role){'owner'=>'團主','editor'=>'協作者','viewer'=>'唯讀旅伴',_=>'未授權'};
bool canEditSharedTrip(String role)=>role=='owner'||role=='editor';
bool canManageSharedTrip(String role)=>role=='owner';
String? invitationCode(String raw)=>RegExp(r'\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b').firstMatch(raw)?.group(0)?.toLowerCase();
Map<String,dynamic> sharePayload(Map<String,dynamic> trip)=>decodeTripBackup(encodeTripBackup([trip])).single;

String shareError(Object error) {
  final text=error.toString();
  if(text.contains('REVISION_CONFLICT'))return '其他旅伴已更新旅程。你的修改尚未送出，請先複製目前內容，再重新整理。';
  if(text.contains('INVALID_INVITE'))return '邀請碼無效、已使用或已到期，請向團主索取新邀請碼。';
  if(text.contains('OWNER_REQUIRED')||text.contains('MEMBER_REQUIRED')||text.contains('EDITOR_REQUIRED')||text.contains('42501'))return '你目前沒有這項操作權限，請重新整理或聯繫團主。';
  if(text.contains('PGRST202')||text.contains('does not exist'))return '雲端共享資料庫尚未啟用。請先完成伺服器設定，仍可分享旅程文字。';
  return '雲端操作未完成，請確認網路和登入狀態後重試。';
}
Future<bool> confirmShareAction(BuildContext context,String title,String message,String label) async =>
  await showDialog<bool>(context:context,builder:(c)=>AlertDialog(scrollable:true,title:Text(title),content:Text(message),
    actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('取消')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text(label))]))==true;

/// 文字副本和登入後的真正雲端旅程分開；不把複製文字描述成同步權限。
class TravelCollaborationPage extends StatefulWidget {
  final Map<String,dynamic>? localTrip;
  final SupabaseClient? client;
  final bool accountConfigured;
  const TravelCollaborationPage({super.key,required this.localTrip,required this.client,required this.accountConfigured});
  @override State<TravelCollaborationPage> createState()=>_TravelCollaborationPageState();
}
class _TravelCollaborationPageState extends State<TravelCollaborationPage> {
  final codeController=TextEditingController();
  List<Map<String,dynamic>> trips=[];
  bool busy=false;String status='';
  @override void initState(){super.initState();if(widget.client!=null)refresh();}
  @override void dispose(){codeController.dispose();super.dispose();}
  Future<void> run(Future<void> Function() action) async {
    if(busy)return;
    setState((){busy=true;status='';});
    try{await action();}catch(e){if(mounted)setState(()=>status=shareError(e));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> list() async {
    final rows=await widget.client!.rpc('travel_list') as List;
    if(mounted)setState(()=>trips=rows.map((r)=>Map<String,dynamic>.from(r as Map)).toList());
  }
  Future<void> refresh()=>run(list);
  Future<void> copyLocal() async {
    final local=widget.localTrip;if(local==null)return;
    if(!await confirmShareAction(context,'分享旅程文字','文字副本含有此旅程的住宿、票券、記帳和日記等內容。請先確認沒有敏感資訊。接收者可匯入成自己的獨立旅程，不會與你同步。','複製文字'))return;
    await Clipboard.setData(ClipboardData(text:encodeReadableBackup([sharePayload(local)])));
    if(mounted)setState(()=>status='已複製旅程文字；請貼到 LINE 或其他訊息傳給旅伴。');
  }
  Future<void> publish() async {
    final local=widget.localTrip;if(local==null||widget.client==null)return;
    if(!await confirmShareAction(context,'建立雲端共享旅程','會將這趟旅程的行程、飯店、票券、記帳、行李與日記上傳到你的雲端專案。原本手機資料不會被覆蓋。請確認內容適合分享；提醒鬧鐘不會上傳。','建立共享'))return;
    await run(()async {
      final id=await widget.client!.rpc('travel_create',params:{'p_payload':sharePayload(local)});
      await list();if(mounted)setState(()=>status='已建立共享旅程，請開啟旅程並產生邀請碼。');
      if(id==null)throw StateError('missing id');
    });
  }
  Future<void> join() async {
    final code=invitationCode(codeController.text);
    if(code==null){setState(()=>status='請貼上完整邀請碼。');return;}
    await run(()async {
      await widget.client!.rpc('travel_join',params:{'p_code':code});
      if(!mounted)return;
      codeController.clear();await list();
      if(mounted)setState(()=>status='已加入旅程，請點選下方旅程。');
    });
  }
  Future<void> pasteCode() async {
    final data=await Clipboard.getData(Clipboard.kTextPlain);
    if(!mounted)return;
    codeController.text=data?.text??'';
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('旅伴共享')),
    body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
      Card(color:TravelPalette.mint,child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('分享文字副本',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
        Text(widget.localTrip==null?'請先建立或選擇一趟旅程。':widget.localTrip!['name'].toString()),
        const Text('不用登入。旅伴收到後可匯入自己的 APP；各自編輯，不會互相同步。'),
        const SizedBox(height:8),OutlinedButton.icon(onPressed:widget.localTrip==null?null:copyLocal,icon:const Icon(Icons.copy),label:const Text('複製此旅程文字')),
      ]))),
      const SizedBox(height:12),
      Card(color:TravelPalette.lilac,child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('雲端共同旅程',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
        const Text('團主：邀請、調整權限、移除旅伴、編輯及停止共享。'),
        const Text('協作者：閱讀、編輯共同旅程及勾選共同清單。'),
        const Text('唯讀旅伴：閱讀，可複製個人副本，不能修改共同資料。'),
        const SizedBox(height:10),
        if(widget.client==null) Text(widget.accountConfigured?'請先由「我的」登入 Google 帳號。':'雲端服務尚未設定。登入和共用資料庫啟用後才可以使用邀請碼與權限。'),
        if(widget.client!=null)...[
          FilledButton.icon(onPressed:busy||widget.localTrip==null?null:publish,icon:const Icon(Icons.cloud_upload_outlined),label:const Text('將目前旅程建立共享副本')),
          const SizedBox(height:10),
          TextField(controller:codeController,decoration:const InputDecoration(labelText:'旅伴邀請碼',hintText:'貼上團主提供的邀請碼')),
          const SizedBox(height:8),
          OutlinedButton.icon(onPressed:busy?null:pasteCode,icon:const Icon(Icons.content_paste),label:const Text('貼上邀請碼')),
          FilledButton.icon(onPressed:busy?null:join,icon:const Icon(Icons.group_add_outlined),label:const Text('加入共同旅程')),
        ],
      ]))),
      if(status.isNotEmpty) Padding(padding:const EdgeInsets.all(10),child:Semantics(liveRegion:true,child:Text(status))),
      if(busy)const LinearProgressIndicator(),
      if(widget.client!=null)...[
        const SizedBox(height:12),OutlinedButton.icon(onPressed:busy?null:refresh,icon:const Icon(Icons.refresh),label:const Text('更新共同旅程清單')),
        for(final t in trips) Card(child:ListTile(title:Text(t['name'].toString()),subtitle:Text(roleLabel(t['role'].toString())),trailing:const Icon(Icons.chevron_right),onTap:busy?null:()async{
          await Navigator.push(context,MaterialPageRoute(builder:(_)=>CloudTripPage(client:widget.client!,tripId:t['id'].toString())));
          if(mounted)refresh();
        })),
      ],
    ])),
  );
}

class CloudTripPage extends StatefulWidget {
  final SupabaseClient client;final String tripId;
  const CloudTripPage({super.key,required this.client,required this.tripId});
  @override State<CloudTripPage> createState()=>_CloudTripPageState();
}
class _CloudTripPageState extends State<CloudTripPage> {
  Map<String,dynamic>? trip;
  List<Map<String,dynamic>> members=[];
  String role='',status='';int revision=0;
  bool busy=false,dirty=false;
  Map<String,dynamic> get id=>{'p_id':widget.tripId};
  @override void initState(){super.initState();refresh();}
  Future<void> run(Future<void> Function() action) async {
    if(busy)return;
    setState((){busy=true;status='';});
    try{await action();}catch(e){
      if(mounted)setState((){
        status=shareError(e);
        if(e.toString().contains('MEMBER_REQUIRED')){trip=null;role='';dirty=false;}
      });
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> load() async {
    final result=Map<String,dynamic>.from(await widget.client.rpc('travel_get',params:id) as Map);
    final next=sharePayload(Map<String,dynamic>.from(result['payload'] as Map));
    final currentRole=result['role'].toString();
    List<Map<String,dynamic>> m=[];
    if(canManageSharedTrip(currentRole)){
      final raw=await widget.client.rpc('travel_members',params:id) as List;
      m=raw.map((e)=>Map<String,dynamic>.from(e as Map)).toList();
    }
    if(mounted)setState((){trip=next;role=currentRole;revision=(result['revision'] as num).toInt();members=m;dirty=false;});
  }
  Future<void> refresh() async {
    if(dirty&&!await confirmShareAction(context,'重新整理？','未送出的修改會被雲端最新版本取代。請先複製文字備份。','重新整理'))return;
    await run(load);
  }
  Future<void> save() async {
    if(trip==null||!canEditSharedTrip(role)||!dirty)return;
    await run(()async {
      final value=await widget.client.rpc('travel_save',params:{...id,'p_revision':revision,'p_payload':sharePayload(trip!)});
      if(mounted)setState((){revision=(value as num).toInt();dirty=false;status='共同旅程已更新。旅伴重新整理後即可查看。';});
    });
  }
  Future<void> editSection(String key) async {
    if(trip==null)return;
    final editable=canEditSharedTrip(role);
    final old=(trip!['data'] as Map)[key] as List? ?? [];
    final result=await Navigator.push<List<Map<String,dynamic>>>(context,MaterialPageRoute(builder:(_)=>CloudSectionPage(section:key,rows:old,editable:editable)));
    if(result!=null&&editable&&mounted)setState((){(trip!['data'] as Map)[key]=result;dirty=true;});
  }
  Future<void> invite() async {
    if(!canManageSharedTrip(role))return;
    final choice=await showDialog<String>(context:context,builder:(c)=>SimpleDialog(title:const Text('設定旅伴權限'),children:[
      SimpleDialogOption(onPressed:()=>Navigator.pop(c,'viewer'),child:const Text('唯讀旅伴｜只能查看')),
      SimpleDialogOption(onPressed:()=>Navigator.pop(c,'editor'),child:const Text('協作者｜可修改共同旅程')),
    ]));
    if(choice==null)return;
    await run(()async {
      final code=await widget.client.rpc('travel_invite',params:{...id,'p_role':choice});
      if(!mounted)return;
      await showDialog<void>(context:context,builder:(c)=>AlertDialog(scrollable:true,title:Text('${roleLabel(choice)}邀請碼'),content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('一次性邀請碼，24 小時有效。接收者須登入後使用。請只傳給指定旅伴。'),const SizedBox(height:8),SelectableText(code.toString()),
      ]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('關閉')),FilledButton(onPressed:()async{await Clipboard.setData(ClipboardData(text:code.toString()));if(c.mounted)Navigator.pop(c);},child:const Text('複製邀請碼'))]));
    });
  }
  Future<void> memberAction(Map<String,dynamic> member,String action) async {
    if(!canManageSharedTrip(role))return;
    if(action=='remove'&&!await confirmShareAction(context,'移除旅伴','此旅伴將無法繼續讀取或更新雲端共同旅程。先前已複製的資料無法收回。','移除'))return;
    await run(()async {
      if(action=='remove'){await widget.client.rpc('travel_remove_member',params:{...id,'p_user':member['user_id']});}
      else{await widget.client.rpc('travel_set_role',params:{...id,'p_user':member['user_id'],'p_role':action});}
      final result=await widget.client.rpc('travel_members',params:id) as List;
      if(mounted)setState(()=>members=result.map((m)=>Map<String,dynamic>.from(m as Map)).toList());
    });
  }
  Future<void> revoke() async {
    if(await confirmShareAction(context,'撤銷未使用邀請碼','撤銷所有尚未兌換的邀請碼，不影響已加入旅伴。','撤銷'))await run(()async{await widget.client.rpc('travel_revoke_invites',params:id);if(mounted)setState(()=>status='未使用邀請碼已撤銷。');});
  }
  Future<void> leaveOrStop() async {
    final owner=canManageSharedTrip(role);
    if(!await confirmShareAction(context,owner?'停止共享':'退出共同旅程',owner?'雲端共同旅程會刪除，旅伴將失去存取權。原本手機上的旅程不受影響。':'你將失去此共同旅程的存取權，團主及其他旅伴不受影響。',owner?'停止共享':'退出'))return;
    await run(()async{await widget.client.rpc(owner?'travel_stop':'travel_leave',params:id);if(mounted)Navigator.pop(context);});
  }
  Future<void> copySnapshot()async{
    if(trip==null)return;
    await Clipboard.setData(ClipboardData(text:encodeReadableBackup([trip!])));
    if(mounted)setState(()=>status='共同旅程文字已複製，可匯入為個人副本。');
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('共同旅程'),leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:()async{if(!dirty||await confirmShareAction(context,'離開？','未送出的共同旅程修改將不會儲存。','離開')){if(context.mounted)Navigator.pop(context);}})),
    body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
      if(busy)const LinearProgressIndicator(),
      if(status.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Semantics(liveRegion:true,child:Text(status))),
      if(trip!=null)...[
        Text(trip!['name'].toString(),style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
        Text('權限：${roleLabel(role)}　版本：$revision'),
        const Text('這是獨立的雲端共同旅程，與個人本機旅程分開。更新後請旅伴按重新整理。'),
        if(dirty)const Text('尚有修改未送出',style:TextStyle(color:TravelPalette.danger,fontWeight:FontWeight.bold)),
        if(canEditSharedTrip(role))FilledButton.icon(onPressed:busy||!dirty?null:save,icon:const Icon(Icons.cloud_upload_outlined),label:const Text('儲存共同旅程')),
        const SizedBox(height:8),
        for(final section in travelSections) Card(color:TravelPalette.blue,child:ListTile(title:Text(section),subtitle:Text('${((trip!['data'] as Map)[section] as List?)?.length??0} 項'),trailing:const Icon(Icons.chevron_right),onTap:busy?null:()=>editSection(section))),
        OutlinedButton.icon(onPressed:copySnapshot,icon:const Icon(Icons.copy),label:const Text('複製共同旅程文字')),
        if(canManageSharedTrip(role))...[
          const SizedBox(height:12),const Text('旅伴與權限',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
          FilledButton.icon(onPressed:busy?null:invite,icon:const Icon(Icons.person_add_alt_1),label:const Text('邀請旅伴')),
          OutlinedButton.icon(onPressed:busy?null:revoke,icon:const Icon(Icons.link_off),label:const Text('撤銷未使用的邀請碼')),
          for(final m in members) Card(child:ListTile(title:Text(m['display_name'].toString()),subtitle:Text(roleLabel(m['role'].toString())),trailing:PopupMenuButton<String>(enabled:!busy,onSelected:(a)=>memberAction(m,a),itemBuilder:(_)=>const [
            PopupMenuItem(value:'viewer',child:Text('設為唯讀旅伴')),PopupMenuItem(value:'editor',child:Text('設為協作者')),PopupMenuItem(value:'remove',child:Text('移除旅伴')),
          ]))),
        ],
        TextButton(onPressed:busy?null:leaveOrStop,child:Text(canManageSharedTrip(role)?'停止共享':'退出共同旅程')),
      ],
      const SizedBox(height:10),
      OutlinedButton.icon(onPressed:busy?null:refresh,icon:const Icon(Icons.refresh),label:const Text('重新整理雲端資料')),
    ])),
  );
}

/// Shared section edits are returned only on explicit confirmation.
class CloudSectionPage extends StatefulWidget {
  final String section;final List rows;final bool editable;
  const CloudSectionPage({super.key,required this.section,required this.rows,required this.editable});
  @override State<CloudSectionPage> createState()=>_CloudSectionPageState();
}
class _CloudSectionPageState extends State<CloudSectionPage> {
  late List<Map<String,dynamic>> rows;bool changed=false;
  @override void initState(){super.initState();rows=widget.rows.map((e)=>Map<String,dynamic>.from(jsonDecode(jsonEncode(e)) as Map)).toList();}
  Future<void> edit(int? index) async {
    if(!widget.editable)return;
    final form=GlobalKey<FormState>();
    String value=index==null?'':rows[index]['text'].toString();
    String amount=index==null?'0':(rows[index]['amount']??0).toString();
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(c)=>AlertDialog(scrollable:true,title:Text(index==null?'新增項目':'編輯項目'),content:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextFormField(initialValue:value,maxLines:4,decoration:const InputDecoration(labelText:'內容'),onChanged:(v)=>value=v,validator:(v)=>v==null||v.trim().isEmpty?'請填寫內容':null),
      if(widget.section=='旅遊記帳')TextFormField(initialValue:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'實際金額（新臺幣）'),onChanged:(v)=>amount=v,validator:(v){final a=double.tryParse(v??'');return a==null||!a.isFinite||a<0?'請填寫有效金額':null;}),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('取消')),FilledButton(onPressed:(){if(form.currentState!.validate())Navigator.pop(c,{'text':value.trim(),'amount':double.tryParse(amount)??0,'done':index!=null&&rows[index]['done']==true});},child:const Text('確認'))]));
    if(result==null||!mounted)return;
    setState((){if(index==null){rows.add(result);}else{rows[index]=result;}changed=true;});
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(widget.section)),
    bottomNavigationBar:widget.editable?SafeArea(child:Padding(padding:const EdgeInsets.all(12),child:FilledButton(onPressed:changed?()=>Navigator.pop(context,rows):null,child:const Text('確認分類修改')))):null,
    body:SafeArea(child:ListView(padding:const EdgeInsets.all(14),children:[
      if(!widget.editable)const Text('唯讀旅伴：可查看內容，無法修改共同資料。'),
      if(widget.section=='行李清單')Text('共同清單已準備 ${rows.where((r)=>r['done']==true).length}／${rows.length} 項'),
      if(widget.editable)OutlinedButton.icon(onPressed:()=>edit(null),icon:const Icon(Icons.add),label:const Text('新增項目')),
      for(final (i,row) in rows.indexed) Card(child:ListTile(title:Text(row['text'].toString()),subtitle:widget.section=='旅遊記帳'?Text('NT\$${row['amount']}'):null,
        leading:widget.section=='行李清單'?Checkbox(value:row['done']==true,onChanged:widget.editable?(v)=>setState((){row['done']=v==true;changed=true;}):null):null,
        onTap:widget.editable?()=>edit(i):null,trailing:widget.editable?IconButton(icon:const Icon(Icons.delete_outline),tooltip:'刪除項目',onPressed:()async{if(await confirmShareAction(context,'刪除此項目','儲存共同旅程後，所有旅伴都會看到變更。','刪除')&&mounted)setState((){rows.removeAt(i);changed=true;});}):null)),
    ])),
  );
}
