package com.piling.aitravel
import android.app.*
import android.content.*
import android.os.*
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
class MainActivity: FlutterActivity() {
 override fun configureFlutterEngine(engine: FlutterEngine) {
  super.configureFlutterEngine(engine)
  MethodChannel(engine.dartExecutor.binaryMessenger,"com.piling.aitravel/alarm").setMethodCallHandler { call, result ->
   val am=getSystemService(ALARM_SERVICE) as AlarmManager
   val id=call.argument<Int>("id")?:0
   fun intent(i:Int)=Intent(this,AlarmReceiver::class.java).putExtra("place",call.argument<String>("place")?:"測試集合").putExtra("sound",call.argument<Boolean>("sound")?:true).putExtra("speech",call.argument<Boolean>("speech")?:true).putExtra("vibration",call.argument<Boolean>("vibration")?:true).putExtra("minutes",i).putExtra("id",id)
   fun pending(i:Int)=PendingIntent.getBroadcast(this,id*32+i,intent(i),PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
   when(call.method){
    "schedule" -> {
     if(Build.VERSION.SDK_INT>=33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=android.content.pm.PackageManager.PERMISSION_GRANTED){requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),42);result.error("permission","請允許通知後再設定",null)}
     else if(Build.VERSION.SDK_INT>=31 && !am.canScheduleExactAlarms()){startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM));result.error("permission","請允許精確鬧鐘後再設定",null)}
     else {val end=call.argument<Number>("end")!!.toLong();try{for(i in listOf(15,10,5,1,0)){val at=end-i*60000L;if(at>System.currentTimeMillis())am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,pending(i))};result.success(null)}catch(e:Exception){result.error("alarm",e.message,null)}}
    }
    "cancel" -> {for(i in listOf(15,10,5,1,0))am.cancel(pending(i));result.success(null)}
    "test" -> {sendBroadcast(intent(0));result.success(null)}
    else -> result.notImplemented()
   }
  }
 }
}
