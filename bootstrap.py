from pathlib import Path
import shutil, subprocess, tempfile
root=Path(__file__).resolve().parent
if not (root/'android').exists():
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(['flutter','create','--platforms=android','--org','com.piling','--project-name','aitravel','--no-pub',tmp],check=True)
        shutil.copytree(Path(tmp)/'android',root/'android')
# Flutter create may regenerate project files; restore authored sources from backup if needed.
base=root/'android/app/src/main'; target=base/'kotlin/com/piling/aitravel';target.mkdir(parents=True,exist_ok=True)
for p in (root/'android_overlay').glob('*.kt'): shutil.copy(p,target/p.name)
p=base/'AndroidManifest.xml';s=p.read_text();s=s.replace('<application','<uses-permission android:name="android.permission.INTERNET"/><uses-permission android:name="android.permission.POST_NOTIFICATIONS"/><uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/><uses-permission android:name="android.permission.VIBRATE"/><application',1).replace('android:label="aitravel"','android:label="碧玲のAI旅行管家"').replace('</application>','<receiver android:name=".AlarmReceiver" android:exported="false"/></application>').replace('</activity>','<intent-filter><action android:name="android.intent.action.VIEW"/><category android:name="android.intent.category.DEFAULT"/><category android:name="android.intent.category.BROWSABLE"/><data android:scheme="com.piling.aitravel" android:host="login-callback"/></intent-filter></activity>');s=s.replace('<queries>','<queries><intent><action android:name="android.intent.action.TTS_SERVICE"/></intent>',1);p.write_text(s)


# Android 桌面圖示：保留既有 manifest 名稱，依解析度替換預設 Flutter 圖示。
for icon in (root/'android_overlay'/'launcher').glob('*.png'):
    dest=base/'res'/('mipmap-'+icon.stem)/'ic_launcher.png'
    dest.parent.mkdir(parents=True,exist_ok=True)
    shutil.copyfile(icon,dest)
