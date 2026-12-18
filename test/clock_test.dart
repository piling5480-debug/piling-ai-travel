import 'package:flutter_test/flutter_test.dart';
import 'package:piling_ai_travel/main.dart';
void main(){test('倒數時間格式',(){expect(clock(3661),'01:01:01');expect(clock(0),'00:00:00');expect(clock(-61),'00:01:01');});}
