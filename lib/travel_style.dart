import 'package:flutter/material.dart';

/// 馬卡龍色系：淡色卡片搭配高對比深色文字。
abstract final class TravelPalette {
  static const ink = Color(0xff30263c);
  static const plum = Color(0xff75496e);
  static const page = Color(0xfffff9f7);
  static const pink = Color(0xffffdce7);
  static const mint = Color(0xffd5f1e5);
  static const blue = Color(0xffdceeff);
  static const lilac = Color(0xffe9ddfa);
  static const butter = Color(0xffffedb8);
  static const peach = Color(0xffffe0ce);
  static const danger = Color(0xffa82642);
  static const shades = [blue, pink, mint, lilac, butter, peach, mint, lilac];
  static ThemeData theme(int mode) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(seedColor: plum, brightness: Brightness.light),
    );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(20));
    return base.copyWith(
      scaffoldBackgroundColor: page,
      textTheme: base.textTheme.apply(
        fontSizeFactor: [1.0, 1.18, 1.36][mode],
        bodyColor: ink, displayColor: ink,
      ),
      appBarTheme: const AppBarTheme(backgroundColor: page, foregroundColor: ink,
        centerTitle: false, elevation: 0),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        backgroundColor: plum, foregroundColor: Colors.white,
        minimumSize: const Size(48, 56), padding: const EdgeInsets.all(16),
        shape: shape, textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      )),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
        foregroundColor: ink, side: const BorderSide(color: plum),
        minimumSize: const Size(48, 52), shape: shape,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      )),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        contentPadding: const EdgeInsets.all(16),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white, indicatorColor: pink,
        height: 80, labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
  }
}

class TravelArt extends StatelessWidget {
  final String name;
  final double size;
  const TravelArt(this.name, {super.key, this.size = 88});
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: Image.asset('assets/icons/$name.webp',
      width: size, height: size, fit: BoxFit.contain,
      excludeFromSemantics: true, filterQuality: FilterQuality.medium),
  );
}

/// 不鎖死格子高度；特大字時可自動改成單欄，避免裁切。
class TravelTile extends StatelessWidget {
  final String label, image;
  final Color color;
  final VoidCallback onTap;
  final bool horizontal;
  const TravelTile({super.key, required this.label, required this.image,
    required this.color, required this.onTap, this.horizontal = false});
  @override
  Widget build(BuildContext context) {
    final title = Text(label, textAlign: horizontal ? TextAlign.start : TextAlign.center,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700));
    final art = TravelArt(image, size: horizontal ? 64 : 84);
    return Semantics(button: true, child: Material(
      color: color, borderRadius: BorderRadius.circular(24), clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(
        padding: const EdgeInsets.all(16),
        child: horizontal
          ? Row(children: [art, const SizedBox(width: 16), Expanded(child: title), const Icon(Icons.chevron_right)])
          : Column(mainAxisSize: MainAxisSize.min, children: [art, const SizedBox(height: 10), title]),
      )),
    ));
  }
}

class TravelHero extends StatelessWidget {
  final String? tripName;
  final VoidCallback onTrip, onPlan;
  const TravelHero({super.key, required this.tripName, required this.onTrip, required this.onPlan});
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [TravelPalette.pink, TravelPalette.lilac, TravelPalette.blue]),
      borderRadius: BorderRadius.circular(28),
    ),
    padding: const EdgeInsets.all(16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        ClipRRect(borderRadius: BorderRadius.circular(20),
          child: Image.asset('assets/brand/spring_cover.webp', width: 108, height: 108,
            fit: BoxFit.cover, semanticLabel: '碧玲のAI旅行管家春日封面')),
        const SizedBox(width: 16),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('我的旅程', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(tripName ?? '準備好下一次出發了嗎？', style: Theme.of(context).textTheme.bodyLarge),
        ])),
      ]),
      const SizedBox(height: 16),
      FilledButton.icon(onPressed: onPlan, icon: const Icon(Icons.auto_awesome), label: const Text('AI 幫我規劃旅行')),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: onTrip, icon: const Icon(Icons.add_circle_outline), label: Text(tripName == null ? '建立新旅程' : '管理我的旅程')),
    ]),
  );
}
