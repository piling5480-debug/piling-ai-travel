# 碧玲のAI旅行管家 — V1.0.1 馬卡龍開發預覽

這是第一階段原始碼，不是已驗證的正式 APK。使用 Flutter stable、Android 原生 Kotlin 提醒。無 API 時可使用本機訪客功能。

## GitHub 發布
1. 在 https://github.com/new 建立公開 `piling-ai-travel`，解壓縮後上傳整個目錄（含隱藏 `.github`）。建議使用 git 或 Claude Code。
2. Actions → Android APK → Run workflow。成功後在 Artifacts 下載 ZIP，解壓取得 APK。
3. 建立 `v1.0.0-preview.1` 標籤並推送，工作流程會建立預發布 Release。
4. 此預覽使用 Flutter 預設測試簽署；正式發布前必須改用持久的私人簽署金鑰，不能保證不同 CI 執行產出的 APK 可覆蓋安裝。

## 本機
安裝 Flutter stable、JDK17、Android SDK，執行 `python3 bootstrap.py`、`flutter pub get`、`flutter analyze`、`flutter test`、`flutter run`。bootstrap 首次產生 Android 平台檔案；不要重複執行（目前非冪等）。

## AI 與登入
Supabase 設定 Google OAuth、允許 `com.piling.aitravel://login-callback`。部署 `supabase/functions/plan`，設定伺服器 secrets OPENAI_API_KEY、GEMINI_API_KEY、OPENAI_MODEL、GEMINI_MODEL（選帳號可用模型）。GitHub Actions Variables 設定 AI_ENDPOINT、SUPABASE_URL、SUPABASE_ANON_KEY。AI 端點要求登入；正式開放前須加上配額、限流與濫用防護。勿將模型金鑰放入 APK。登入目前不會同步本機旅程。

## 已寫入
本機多旅程、各類文字活動 CRUD、行李勾選、台幣預算與支出、外部地圖、PDF（字型需網路）、三種字級、集合倒數與 Android 本機排程（15/10/5/1/0 分鐘）、文字通知、鈴聲、震動、TTS 嘗試、雙 AI 端點及 Google OAuth 入口。

## 尚未完成
完整結構化 AI 行程驗證、即時景點查證、雲端同步、多人分帳、多幣別、團體集合、票券附件、行程拖曳、離線地圖、正式簽署、AAB、獨立品牌 Logo 原檔、完整逐步問答與極簡模式、無障礙實機驗收。提醒需通知與精確鬧鐘權限；勿擾、省電、重啟、強制停止可能影響提醒，重啟後目前不會重排。TTS 背景播放須實機驗證，不應作為唯一集合依據。

## 測試狀態
本環境無 Flutter / Android SDK，未編譯、未執行 Dart 測試。V1.0 已完成 GitHub Actions 首次建置；V1.0.1 需重新編譯。已提供 CI 與倒數格式單元測試，待首次執行確認。


## V1.0.1 馬卡龍介面
新版搭配品牌 Q 版桌面圖示、春日封面及 9 款擬真 3D 功能圖示，皆打包進 APK，可離線使用。首頁改為自適應功能卡、深色高對比文字、三種字級，集合倒數增加實際集合鐘點及狀態色。保留原資料格式、套件 ID 及提醒排程邏輯。

## V1.0.2 馬卡龍精緻預覽版
依手機截圖改善首頁密度、底部立體導覽及集合資訊。新增本機草稿、外部 AI 提示詞／匯入文字、旅程 JSON 剪貼簿備份與非覆蓋式還原。外部 AI 需使用者自行貼上提示詞；本機草稿不查證景點或交通。Google 登入與內建 AI 未部署時清楚標示。旅程皆維持本機儲存，備份不含鬧鐘。測試簽署仍可能與舊 APK 不同，不應先解除安裝舊版而遺失資料。

## V1.0.3 純文字流暢版
一般旅遊文字可直接匯入並預覽，不需 JSON。完整備份使用可讀的純文字格式，保留分類、金額及勾選狀態，仍可還原先前 JSON 備份。AI 頁以自然語言輸入、選擇 Gemini／ChatGPT、複製開啟、貼上回答及預覽儲存串成同一頁；保留輸入草稿。未部署後端時需於外部 AI 手動貼上及複製回答，不是假裝內建 AI。減少非計時頁面每秒重繪。原始旅程及集合提醒儲存格式不變，備份不含提醒。手機實機驗收及正式簽署仍待完成。

## V1.0.4 智慧分類版
文字匯入與 AI 回答共用本機規則辨識，依每日標題、活動時間、地點特徵、明確交通／住宿／預算欄位及附註分類。景點為從原文擷取的候選名稱，須自行確認，不進行即時地圖或價格查證。預估費用保留在行程／旅行日記，不計入實際支出。匯入預覽固定顯示儲存按鈕；完成後選取新旅程，顯示各分類項目數。舊版已匯入的文字可建立重新分類副本，原資料不覆蓋。保留舊版純文字與 JSON 備份相容性。
