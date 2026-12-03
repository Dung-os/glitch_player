import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class ArasakaPlaceholder extends StatelessWidget {
  const ArasakaPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.neonColors;
    
    // 🎯 Смешиваем акцентные цвета с прозрачностью, чтобы они были мягкими
    final softCyan = colors.accentCyan.withValues(alpha: 0.15);
    final softPink = colors.accentPink.withValues(alpha: 0.15);
    final softText = colors.textSecondary.withValues(alpha: 0.4);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Защита от бесконечных размеров (например, если обложка вставлена в ListView)
        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 300.0;
        final height = constraints.maxHeight.isFinite ? constraints.maxHeight : 300.0;
        final size = math.min(width, height);

        return Container(
          color: colors.bgOverlay,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Фоновые глитч-полосы
              CustomPaint(
                painter: _GlitchBackgroundPainter(softCyan, softPink),
              ),

              // 2. Водопад иероглифов
              CustomPaint(
                painter: _KanjiWaterfallPainter(
                  softCyan: softCyan,
                  softPink: softPink,
                  textPrimary: softText,
                ),
              ),

              // 3. Герб Арасаки
              Center(
                child: CustomPaint(
                  size: Size(size * 0.45, size * 0.45),
                  painter: _ArasakaPainter(
                    primaryColor: colors.accentCyan.withValues(alpha: 0.3),
                    secondaryColor: colors.accentPink.withValues(alpha: 0.2),
                  ),
                ),
              ),
              
              // 4. Надпись внизу
              Positioned(
                bottom: size * 0.08,
                left: size * 0.1,
                right: size * 0.1,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '[ NO ARTWORK ]',
                    style: AppType.mono(
                      size: size * 0.05, // Масштабируется в зависимости от размера обложки
                      color: colors.textSecondary.withValues(alpha: 0.6),
                      letterSpacing: 2,
                    ),
                  ),
                ),
              ),

              // 5. Легкие сканлайны
              CustomPaint(
                painter: _ScanlinePainter(colors.textPrimary.withValues(alpha: 0.02)),
              ),
            ],
          ),
        );
      }
    );
  }
}

// 🎨 Герб Арасаки
class _ArasakaPainter extends CustomPainter {
  final Color primaryColor;
  final Color secondaryColor;

  _ArasakaPainter({required this.primaryColor, required this.secondaryColor});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.02;

    final glowPaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.06
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);

    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // Свечение
    canvas.drawCircle(center, radius * 0.9, glowPaint);
    
    // Кольца
    canvas.drawCircle(center, radius * 0.9, paint);
    canvas.drawCircle(center, radius * 0.75, paint..strokeWidth = size.width * 0.01);

    // Внутренний герб
    final trunkTop = Offset(center.dx, center.dy - radius * 0.05);
    final trunkBottom = Offset(center.dx, center.dy + radius * 0.45);
    canvas.drawLine(trunkTop, trunkBottom, paint..strokeWidth = size.width * 0.025);
    
    // Центральный узел
    final topNode = Offset(center.dx, center.dy - radius * 0.35);
    canvas.drawCircle(topNode, radius * 0.15, paint..strokeWidth = size.width * 0.02);
    canvas.drawLine(trunkTop, topNode, paint);
    
    // Левая ветвь
    final leftNode = Offset(center.dx - radius * 0.35, center.dy + radius * 0.1);
    canvas.drawLine(trunkTop, leftNode, paint..strokeWidth = size.width * 0.02);
    canvas.drawCircle(leftNode, radius * 0.13, paint..strokeWidth = size.width * 0.02);

    // Правая ветвь
    final rightNode = Offset(center.dx + radius * 0.35, center.dy + radius * 0.1);
    canvas.drawLine(trunkTop, rightNode, paint..strokeWidth = size.width * 0.02);
    canvas.drawCircle(rightNode, radius * 0.13, paint..strokeWidth = size.width * 0.02);

    // Легкий глитч-контур
    final glitchPaint = Paint()
      ..color = secondaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.01;
    canvas.drawCircle(center, radius * 0.9, glitchPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// 🎨 Водопад иероглифов
class _KanjiWaterfallPainter extends CustomPainter {
  final Color softCyan;
  final Color softPink;
  final Color textPrimary;

  _KanjiWaterfallPainter({
    required this.softCyan, 
    required this.softPink, 
    required this.textPrimary
  });

  @override
  void paint(Canvas canvas, Size size) {
    final kanjiList = ['音', '夢', '電', '網', '未', '来', 'ア', 'ラ', 'サ', 'カ', 'デ', 'ー', 'タ', '機', '械', '神', '経'];
    final random = math.Random(1337); 

    for (int i = 0; i < 20; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final char = kanjiList[random.nextInt(kanjiList.length)];
      final fontSize = size.width * (0.06 + random.nextDouble() * 0.12);
      
      final colorType = random.nextInt(3);
      Color color = colorType == 0 ? softCyan : (colorType == 1 ? softPink : textPrimary);

      final textSpan = TextSpan(
        text: char,
        style: AppType.mono(
          size: fontSize,
          color: color.withValues(alpha: 0.1 + random.nextDouble() * 0.2),
        ),
      );
      
      final textPainter = TextPainter(
        text: textSpan,
        textDirection: TextDirection.ltr,
      )..layout();

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate((random.nextDouble() - 0.5) * 0.5); 
      textPainter.paint(canvas, Offset.zero);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// 🎨 Фоновый глитч
class _GlitchBackgroundPainter extends CustomPainter {
  final Color cyan;
  final Color pink;

  _GlitchBackgroundPainter(this.cyan, this.pink);

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(42);
    final paintCyan = Paint()..color = cyan.withValues(alpha: 0.1);
    final paintPink = Paint()..color = pink.withValues(alpha: 0.1);

    for (int i = 0; i < 10; i++) {
      final y = random.nextDouble() * size.height;
      final h = random.nextDouble() * 2 + 1;
      final w = random.nextDouble() * size.width;
      final x = random.nextDouble() * (size.width - w);
      
      canvas.drawRect(Rect.fromLTWH(x, y, w, h), random.nextBool() ? paintCyan : paintPink);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// 🎨 Сканлайны
class _ScanlinePainter extends CustomPainter {
  final Color color;
  _ScanlinePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color..strokeWidth = 1;
    for (double i = 0; i < size.height; i += 4) {
      canvas.drawLine(Offset(0, i), Offset(size.width, i), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}