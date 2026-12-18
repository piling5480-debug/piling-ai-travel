import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:piling_ai_travel/main.dart';

void main() {
  testWidgets('小畫面首頁與集合頁可使用，未出現版面溢位', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({'mode': 1});
    await tester.pumpWidget(TravelApp(prefs: await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    expect(find.text('AI 幫我規劃旅行'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('集合'));
    await tester.pumpAndSettle();
    expect(find.text('新增集合倒數'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('特大字首頁在小畫面可以捲動', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({'mode': 2});
    await tester.pumpWidget(TravelApp(prefs: await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    expect(find.text('AI 幫我規劃旅行'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('320px 舒適大字首頁能顯示雙欄旅遊功能', (tester) async {
    tester.view.physicalSize = const Size(320, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({'mode':1});
    await tester.pumpWidget(TravelApp(prefs:await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    expect(find.text('每日行程'),findsOneWidget);
    expect(find.text('景點收藏'),findsOneWidget);
    expect(tester.getTopLeft(find.text('每日行程')).dy,tester.getTopLeft(find.text('景點收藏')).dy);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('未串接 AI 可進入本機規劃及旅程備份頁', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({'mode':1});
    await tester.pumpWidget(TravelApp(prefs:await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI'));
    await tester.pumpAndSettle();
    expect(find.text('建立本機行程'),findsOneWidget);
    await tester.tap(find.text('建立本機行程'));
    await tester.pumpAndSettle();
    expect(find.text('設定旅遊需求'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
