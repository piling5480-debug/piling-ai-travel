import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'travel_style.dart';
import 'travel_data.dart';

/// 旅遊文字、AI 回答及完整備份共用；不要求使用者了解技術格式。
class TravelImportPage extends StatefulWidget {
  const TravelImportPage({super.key});
  @override State<TravelImportPage> createState()=>_TravelImportPageState();
}
class _TravelImportPageState extends State<TravelImportPage> {
  final textController=TextEditingController(), titleController=TextEditingController();
  final previewKey=GlobalKey();
  List<Map<String,dynamic>>? preview;
  String? error;
  @override void dispose(){textController.dispose();titleController.dispose();super.dispose();}
  void changed(){if(preview!=null||error!=null)setState((){preview=null;error=null;});}
  Future<void> paste() async {
    try {
      final data=await Clipboard.getData(Clipboard.kTextPlain);
      if(!mounted)return;
      if(data?.text?.trim().isNotEmpty!=true){setState(()=>error='剪貼簿沒有文字，請先複製旅遊行程。');return;}
      textController.text=data!.text!;
      setState((){preview=null;error=null;});
    }catch(_){if(mounted)setState(()=>error='無法讀取剪貼簿，請長按文字框手動貼上。');}
  }
  void parse() {
    FocusScope.of(context).unfocus();
    try { final result=parseTravelText(textController.text,title:titleController.text);setState((){preview=result;error=null;});WidgetsBinding.instance.addPostFrameCallback((_){final c=previewKey.currentContext;if(mounted&&c!=null)Scrollable.ensureVisible(c,duration:const Duration(milliseconds:250),alignment:0.05);}); }
    on FormatException catch(e){setState((){preview=null;error=e.message;});}
    catch(_){setState((){preview=null;error='無法辨識這段文字，請確認內容後重試。';});}
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('匯入旅程文字')),
    bottomNavigationBar:preview==null?null:SafeArea(child:Padding(padding:const EdgeInsets.all(12),child:FilledButton.icon(onPressed:()=>Navigator.pop(context,preview),icon:const Icon(Icons.save_outlined),label:const Text('確認匯入並儲存')))),
    body:SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('貼上旅遊行程、旅行社文字、AI 回答或先前的完整備份。會辨識每日行程、景點、交通、住宿、行李清單及預算，供你確認。原有旅程不會被覆蓋。'),
      const SizedBox(height:12),
      OutlinedButton.icon(onPressed:paste,icon:const Icon(Icons.content_paste),label:const Text('從剪貼簿貼上')),
      const SizedBox(height:12),
      TextField(key:const ValueKey('import-text'),controller:textController, minLines:5,maxLines:9,onChanged:(_)=>changed(),decoration:const InputDecoration(labelText:'旅遊文字',hintText:'京都三日遊\n第一天：搭車抵達\n下午：散步與用餐',alignLabelWithHint:true)),
      const SizedBox(height:10),
      TextField(controller:titleController,onChanged:(_)=>changed(),decoration:const InputDecoration(labelText:'旅程名稱（選填）',hintText:'不填則辨識旅遊名稱')),
      if(error!=null) Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text(error!,style:const TextStyle(color:TravelPalette.danger))),
      const SizedBox(height:12),
      FilledButton.icon(onPressed:parse,icon:const Icon(Icons.visibility_outlined),label:const Text('預覽匯入結果')),
      if(preview!=null)...[
        const SizedBox(height:16),
        Text('辨識到 ${preview!.length} 趟旅程',key:previewKey,style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
        for(final trip in preview!.take(20)) Card(color:TravelPalette.mint,child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(trip['name'] as String,style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
          if((trip['budget'] as num)>0)Text('總預算：NT\$${trip['budget']}'),
          if(((trip['data']['行李清單'] as List?)??[]).isEmpty) const Text('行李清單：0 項（未辨識到清單，請確認原文）'),
          for(final entry in (trip['data'] as Map).entries) ...[
            Text('${entry.key}：${(entry.value as List).length} 項'),
            for(final item in (entry.value as List).take(2)) Text('• ${item['text']}',maxLines:3,overflow:TextOverflow.ellipsis),
          ],
        ]))),
        if(preview!.length>20) Text('另有 ${preview!.length-20} 趟旅程將一併匯入。'),
        const SizedBox(height:8),
        const Text('預估費用不會算成實際支出。請確認自動辨識的景點及交通內容。'),
      ],
    ]))),
  );
}
