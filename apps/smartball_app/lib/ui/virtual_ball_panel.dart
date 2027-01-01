import 'package:flutter/material.dart';

import '../ball/virtual_ball.dart';
import 'theme.dart';
import 'widgets.dart';

/// 가상 공 버튼판. 누르면 실제 공과 같은 이벤트가 나간다.
class VirtualBallPanel extends StatelessWidget {
  const VirtualBallPanel({super.key, required this.balls, this.vision = false});
  final List<VirtualBall> balls;

  /// 비전 게임이면 굴리기에 필요한 버튼만.
  final bool vision;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: const Color(0xF2161922),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: C.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final b in balls) _OneBall(ball: b, vision: vision)],
      ),
    );
  }
}

class _OneBall extends StatelessWidget {
  const _OneBall({required this.ball, required this.vision});
  final VirtualBall ball;
  final bool vision;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<void>(
      stream: ball.changes,
      builder: (context, _) {
        final buttons = <(String, VoidCallback)>[
          if (!vision) ('흔들기', ball.shake),
          ('움직임', ball.move),
          ('멈춤', ball.stop),
          if (!vision) ...[
            ('버팀 깨짐', ball.stillBreak),
            ('돌리기', ball.spin),
            ('살짝 쿵', () => ball.impact(1.6)),
            ('쾅', () => ball.impact(3.5)),
          ],
          ('던짐', ball.throwBall),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('가상 공 ${ball.slot} · 빛: ${ball.lastOutput}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.b(12, color: C.muted)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (label, onTap) in buttons)
                  Pill(
                    text: label,
                    fontSize: 13,
                    bg: C.panel2,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    onTap: onTap,
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
