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
}
