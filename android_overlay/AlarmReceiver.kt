package com.piling.aitravel
import android.app.*
import android.content.*
import android.os.*
import android.media.*
import android.speech.tts.TextToSpeech
import java.util.Locale
class AlarmReceiver: BroadcastReceiver(){
 override fun onReceive(c:Context,i:Intent){
  val m=i.getIntExtra("minutes",0);val place=i.getStringExtra("place")?:"集合地點";val text=if(m==0) "集合時間到了，請前往$place" else "距離集合還有${m}分鐘，請前往$place"
  val sound=i.getBooleanExtra("sound",true);val vibration=i.getBooleanExtra("vibration",true)
  val nm=c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
  val key="meeting_${sound}_${vibration}"
  if(Build.VERSION.SDK_INT>=26){val ch=NotificationChannel(key,"集合提醒",NotificationManager.IMPORTANCE_HIGH);ch.enableVibration(vibration);ch.setSound(if(sound) RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION) else null,AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).build());nm.createNotificationChannel(ch)}
  val open=PendingIntent.getActivity(c,0,Intent(c,MainActivity::class.java),PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
  val b=if(Build.VERSION.SDK_INT>=26)Notification.Builder(c,key) else Notification.Builder(c)
  b.setSmallIcon(android.R.drawable.ic_lock_idle_alarm).setContentTitle("集合提醒").setContentText(text).setStyle(Notification.BigTextStyle().bigText(text)).setContentIntent(open).setAutoCancel(true)
  if(Build.VERSION.SDK_INT<26){if(sound)b.setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION));if(vibration)b.setVibrate(longArrayOf(0,500,200,500))}
  nm.notify(i.getIntExtra("id",0),b.build())
  if(i.getBooleanExtra("speech",true)){val pending=goAsync();var tts:TextToSpeech?=null;val handler=Handler(Looper.getMainLooper());tts=TextToSpeech(c){status->if(status==TextToSpeech.SUCCESS){tts?.language=Locale.TAIWAN;tts?.speak(text,TextToSpeech.QUEUE_FLUSH,null,"meeting")}};handler.postDelayed({tts?.shutdown();pending.finish()},8500)}
 }
}
