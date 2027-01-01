import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/app_state.dart';
import '../icons.dart';
import '../look.dart' show Surface;
import '../theme.dart';
import 'parts.dart';

/// 문의 메일. TODO: 출시 전에 진짜 주소로 바꾸기.
const supportEmail = 'smartball.play@example.com';

/// 자주 묻는 질문 하나: 질문 + 짧은 설명 + 해 볼 것들.
class Faq {
  const Faq(this.q, this.icon, this.color, {this.lead, this.steps = const []});
  final String q;
  final String icon;
  final Color color;
  final String? lead;
  final List<String> steps;
}

final faqs = <Faq>[
  Faq('공이 안 찾아져요', Ic.bluetooth, C.listen,
      lead: '공은 한동안 가만히 있으면 잠들어요. 아래를 차례로 해 보세요.',
      steps: [
        '공을 손에 쥐고 두세 번 세게 흔들어 깨워요. 빛이 켜지면 깨어난 거예요.',
        '흔들어도 빛이 안 켜지면 배터리가 다 된 거예요. 충전 받침대에 올려 두었다가 다시 해 보세요.',
        'iPhone 설정 → 블루투스가 켜져 있는지 봐 주세요.',
        'iPhone 설정 → SmartBall → 블루투스가 허용돼 있는지 봐 주세요.',
        '공과 폰을 2~3m 안으로 가까이 두고, 공 탭에서 "찾기"를 다시 눌러요.',
      ]),
  Faq('충전은 어떻게 해요?', Ic.home, C.win,
      lead: '선을 꽂는 곳이 없어요. 무선으로 충전해요.',
      steps: [
        '같이 온 무선 충전 받침대를 콘센트에 연결해요.',
        '받침대 가운데에 공을 올려 두면 충전돼요.',
        '배터리는 공 탭에서 볼 수 있어요. 숫자 옆 그림이 빨개지면 충전할 때예요.',
        '놀고 나서 받침대에 올려 두는 습관을 들이면 늘 꽉 찬 공으로 놀 수 있어요.',
      ]),
  Faq('매트는 어디서 받아요?', Ic.target, C.speak,
      lead: '과녁 · 빙고 · 컬링 · 골대 게임은 바닥에 까는 종이 매트가 있어야 해요.',
      steps: [
        '공 탭 → 매트에서 원하는 매트를 누르면 인쇄용 PDF가 열려요.',
        'A4 종이에 "실제 크기(100%)"로 인쇄해요. "페이지에 맞춤"은 꺼 주세요.',
        '매트가 여러 장으로 나뉘어 나와요. 점선을 따라 자르고, 십자 표시를 겹쳐서 테이프로 붙여요.',
        '구겨지지 않게 평평한 바닥에 깔아요.',
      ]),
  Faq('게임은 어떻게 만들어요?', Ic.mic, C.think,
      lead: '홈에서 공을 누르고 하고 싶은 놀이를 말하면, 규칙을 만들어 줘요.',
      steps: [
        '"공 흔들기 10초 대결 하고 싶어"',
        '"폭탄 돌리기 셋이서, 터지면 진 거야"',
        '"공을 굴려서 과녁 가운데 맞히기"',
        '마음에 안 들면 "말로 고치기"로 "시간을 더 길게 해 줘"처럼 고칠 수 있어요.',
        '하루에 만들 수 있는 횟수가 정해져 있어요. 다 쓰면 내일 다시 채워져요.',
      ]),
  Faq('카메라 게임이 판정을 못 해요', SetIc.cube, const Color(0xFF5AD1E6),
      lead: '카메라는 매트 네 모서리의 검은 네모 표시를 보고 매트를 찾아요.',
      steps: [
        '네 모서리 표시가 화면에 다 보이게 폰을 조금 더 멀리, 높이 들어요.',
        '밝은 곳에서 해요. 어두우면 공 빛과 매트가 잘 안 보여요.',
        '매트에 그림자나 형광등 반사가 생기지 않게 각도를 바꿔 봐요.',
        '매트가 구겨지거나 접혀 있으면 평평하게 펴요.',
        '공 빛이 켜져 있어야 공을 찾을 수 있어요.',
      ]),
  Faq('공이 깨졌거나 이상해요', SetIc.heart, C.lose,
      lead: '공 안에는 배터리가 들어 있어요. 안전이 먼저예요.',
      steps: [
        '금이 가거나 깨졌으면 더 쓰지 말고 아이 손이 닿지 않는 곳에 두세요.',
        '공이 뜨겁거나 부풀어 보이면 바로 충전 받침대에서 내려 주세요.',
        '빛이 이상하거나 자꾸 끊기면 아래 메일로 알려 주세요. 기기 ID를 같이 적어 주면 빨리 찾아볼 수 있어요.',
      ]),
];

/// 도움말: 자주 묻는 질문(눌러서 펼치기) + 문의 메일.
class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key, this.open});

  /// 처음부터 펼쳐 둘 질문 번호 (화면 확인용).
  final int? open;

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  late int? _open = widget.open;

  void _copy() {
    Clipboard.setData(const ClipboardData(text: supportEmail));
    setToast(context, '메일 주소를 복사했어요');
  }

  @override
  Widget build(BuildContext context) {
    final id = app.settings.deviceId;
    return SetPage(
      title: '도움말',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 14),
          child: Text('궁금한 걸 눌러 보세요',
              style: T.b(14, color: C.muted)),
        ),
        for (var i = 0; i < faqs.length; i++) ...[
          _FaqCard(
            faq: faqs[i],
            open: _open == i,
            onTap: () => setState(() => _open = _open == i ? null : i),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
          child: Text('그래도 안 되면',
              style: T.b(13, color: C.muted, weight: FontWeight.w600)),
        ),
        Surface(
          radius: 22,
          padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SetBadge(SetIc.mail, C.listen),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('메일로 알려 주세요',
                            style: T.b(15.5, weight: FontWeight.w500)),
                        const SizedBox(height: 2),
                        SelectableText(supportEmail,
                            style: T.b(14, color: C.listen)),
                      ],
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: '메일 주소 복사',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _copy,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: C.glass,
                          shape: BoxShape.circle,
                          border: Border.all(color: C.line),
                        ),
                        alignment: Alignment.center,
                        child: Ic(SetIc.copy, size: 18, color: C.text),
                      ),
                    ),
                  ),
                ],
              ),
              if (id.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(height: 1, color: C.divider),
                const SizedBox(height: 12),
                Text('메일에 이 기기 ID를 같이 적어 주세요',
                    style: T.b(12.5, color: C.muted)),
                const SizedBox(height: 4),
                SelectableText(id, style: T.m(12, color: C.soft)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _FaqCard extends StatelessWidget {
  const _FaqCard({required this.faq, required this.open, required this.onTap});
  final Faq faq;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Surface(
        radius: 20,
        padding: EdgeInsets.zero,
        border: open ? faq.color.withOpacity(0.35) : null,
        tint: open ? faq.color : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SetRow(
              icon: faq.icon,
              color: faq.color,
              title: faq.q,
              semantics: faq.q,
              trailing: AnimatedRotation(
                turns: open ? 0.25 : 0,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                child: Ic(Ic.chevron, size: 15, color: C.faint),
              ),
              onTap: onTap,
            ),
            ClipRect(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: !open
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(60, 0, 18, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (faq.lead != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Text(keepWords(faq.lead!),
                                    style: T.b(14,
                                        color: C.soft, height: 1.55)),
                              ),
                            for (var i = 0; i < faq.steps.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 20,
                                      height: 20,
                                      margin: const EdgeInsets.only(top: 1),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: faq.color.withOpacity(0.14),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text('${i + 1}',
                                          style: T.m(11,
                                              color: faq.color, height: 1)),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(keepWords(faq.steps[i]),
                                          style: T.b(14,
                                              color: C.muted, height: 1.55)),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ),
          ],
        ),
      );
}
