import 'package:flutter/material.dart';

import '../icons.dart';
import '../look.dart' show Surface;
import '../theme.dart';
import 'help_screen.dart' show supportEmail;
import 'parts.dart';

enum LegalKind { privacy, terms }

/// 개인정보 처리방침 · 이용약관 (긴 글). 둘 다 초안이라 맨 위에 표시한다.
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key, required this.kind});
  final LegalKind kind;

  @override
  Widget build(BuildContext context) {
    final privacy = kind == LegalKind.privacy;
    final doc = privacy ? _privacy : _terms;
    return SetPage(
      title: privacy ? '개인정보 처리방침' : '이용약관',
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: C.speak.withOpacity(0.12),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: C.speak.withOpacity(0.4)),
            ),
            child: Text('초안 · 출시 전 검토 필요',
                style: T.b(12.5, color: C.speak, weight: FontWeight.w600)),
          ),
        ),
        const SizedBox(height: 14),
        Text(keepWords(doc.intro), style: T.b(15, color: C.soft, height: 1.7)),
        if (privacy) ...[
          const SizedBox(height: 18),
          const _Glance(),
        ],
        for (var i = 0; i < doc.sections.length; i++)
          _Section(n: i + 1, s: doc.sections[i]),
        const SizedBox(height: 28),
        Text(doc.footer,
            style: T.b(12.5, color: C.faint, height: 1.6)),
      ],
    );
  }
}

class _Doc {
  const _Doc(this.intro, this.sections, this.footer);
  final String intro;
  final List<_Sec> sections;
  final String footer;
}

/// 제목 하나 + 문단들. '• '로 시작하면 점 목록.
class _Sec {
  const _Sec(this.title, this.body);
  final String title;
  final List<String> body;
}

class _Section extends StatelessWidget {
  const _Section({required this.n, required this.s});
  final int n;
  final _Sec s;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(n.toString().padLeft(2, '0'),
                      style: T.m(13, color: C.listen)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(s.title, style: T.d(20, height: 1.3))),
              ],
            ),
            const SizedBox(height: 10),
            for (final p in s.body)
              if (p.startsWith('• '))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6, left: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 5,
                        height: 5,
                        margin: const EdgeInsets.only(top: 10, right: 10),
                        decoration: const BoxDecoration(
                            color: C.faint, shape: BoxShape.circle),
                      ),
                      Expanded(child: _text(p.substring(2))),
                    ],
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _text(p),
                ),
          ],
        ),
      );

  /// TODO가 붙은 곳은 노랗게 (빠뜨리지 않게).
  Widget _text(String t) => Text(keepWords(t),
      style: T.b(14.5,
          color: t.contains('TODO') ? C.speak : C.muted, height: 1.7));
}

/// 한눈에 보기 (처리방침 위).
class _Glance extends StatelessWidget {
  const _Glance();

  @override
  Widget build(BuildContext context) {
    Widget row(String icon, Color c, String t, {bool last = false}) => Padding(
          padding: EdgeInsets.only(bottom: last ? 0 : 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SetBadge(icon, c, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(keepWords(t), style: T.b(14, height: 1.5)),
                ),
              ),
            ],
          ),
        );
    return Surface(
      radius: 22,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('한눈에 보기', style: T.b(13, color: C.muted, weight: FontWeight.w600)),
          const SizedBox(height: 12),
          row(SetIc.idCard, C.listen, '로그인이 없어요. 이름·전화번호·이메일을 받지 않아요.'),
          row(Ic.mic, C.think, '목소리 녹음은 서버로 보내지 않아요. 글자로 바꾼 말만 보내요.'),
          row(SetIc.cube, const Color(0xFF5AD1E6), '매트 사진은 판정에만 쓰고 저장하지 않아요.'),
          row(SetIc.heart, C.win, '광고가 없고, 정보를 팔지 않아요.'),
          row(Ic.redo, C.lose, '"처음부터 다시 하기"로 이 폰의 정보를 언제든 지울 수 있어요.',
              last: true),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- 글 (초안)
// 앱과 서버가 실제로 하는 일에 맞춰 썼다 (server/app/api_v1.py, vision.py 확인).
// 출시 전에 법률 검토를 받고 TODO를 채워야 한다.

const _privacy = _Doc(
  'SmartBall Play(이하 "앱")는 아이들이 스마트볼로 노는 데 꼭 필요한 정보만 다뤄요. '
      '어떤 정보를 왜 쓰고, 어디에 두고, 어떻게 지울 수 있는지 쉬운 말로 적었어요.',
  [
    _Sec('로그인 없이, 무작위 기기 ID로', [
      '앱은 회원 가입이나 로그인이 없어요. 앱을 처음 켤 때 이 폰에서 무작위 번호(기기 ID)를 하나 만들고, '
          '서버에 요청할 때 이 번호로 "같은 폰"인지만 알아봐요.',
      '기기 ID는 이름, 전화번호, 이메일, 광고 ID와 연결되지 않아요.',
    ]),
    _Sec('저장하는 정보', [
      '아래 정보는 이 폰과 저희 게임 서버에 기기 ID와 함께 저장돼요.',
      '• 닉네임과 색 (한 폰에 6개까지). 실제 이름 대신 별명을 쓰는 걸 권해요.',
      '• 내가 만든 게임의 규칙',
      '• 게임 기록: 어떤 게임을, 언제, 어떤 닉네임이 했고 점수가 얼마였는지, 앱 버전',
      '• 공 정보: 공의 고유 번호, 블루투스 이름, 붙여 준 공 이름, 펌웨어 버전, 배터리 양',
      '• 말로 게임을 만들거나 고칠 때 보낸 글자와 처리 결과 (하루 횟수 제한과 품질 개선을 위해)',
      'TODO: 서버에 보관하는 기간을 정해서 적기.',
    ]),
    _Sec('목소리', [
      '홈에서 공을 누르고 말하면, iPhone의 음성 인식이 말을 글자로 바꿔요. '
          '녹음한 목소리 파일은 저희 서버로 보내지 않아요. 바뀐 글자만 서버로 보내요.',
      '음성 인식은 Apple이 제공하는 기능이라, 처리 방식은 Apple의 개인정보 처리방침을 따라요.',
      '서버는 받은 글자로 게임 규칙을 만들기 위해 AI 서비스(Anthropic의 Claude)에 그 글자를 보내요. '
          '닉네임이나 기기 ID는 AI 서비스로 보내지 않아요.',
    ]),
    _Sec('카메라', [
      '과녁, 빙고 같은 매트 게임에서는 카메라로 매트를 찍어 공이 어디 있는지 판정해요. '
          '찍은 사진은 판정을 위해서만 서버로 보내고, 판정이 끝나면 저장하지 않아요.',
      '위치와 연락처는 보지 않아요. 사진첩은 카메라를 쓸 수 없을 때 직접 고른 사진 한 장만 같은 방법으로 판정에 써요.',
    ]),
    _Sec('하지 않는 것', [
      '• 광고를 보여 주지 않아요.',
      '• 정보를 팔거나 광고 회사와 나누지 않아요.',
      '• 아이를 따라다니며 분석하는 도구(광고 추적, 행동 분석 SDK)를 넣지 않아요.',
    ]),
    _Sec('정보를 맡기는 곳', [
      '• Anthropic, PBC (미국): 말한 글자로 게임 규칙 만들기',
      '• TODO: 서버를 운영하는 곳(호스팅 업체)과 위치 적기',
      'TODO: 국외 이전(미국) 항목, 이전 방법과 시기를 법률 검토 후 적기.',
    ]),
    _Sec('지우기', [
      '설정 → "처음부터 다시 하기"를 하면 이 폰에 있는 닉네임, 내 게임, 기록, 공 이름, 설정이 모두 지워지고 '
          '새 기기 ID가 생겨요. 그때부터 서버에 남은 예전 정보는 이 폰과 이어지지 않아요.',
      '서버에 남은 정보까지 지우고 싶으면, 지우기 전에 설정 → 고급 → 기기 ID를 복사해서 아래 메일로 보내 주세요. '
          'TODO: 처리 기한(예: 10일 안에) 정하기.',
    ]),
    _Sec('아이들의 정보', [
      '이 앱은 아이들이 쓰는 앱이라, 보호자가 설치하고 함께 쓰는 걸 전제로 만들었어요. '
          '닉네임에는 실제 이름 대신 별명을 써 주세요.',
      'TODO: 만 14세 미만 아동의 개인정보 처리에 필요한 법정대리인 동의 절차를 법률 검토 후 정하기.',
    ]),
    _Sec('문의', [
      '궁금한 점이나 지워 달라는 요청은 $supportEmail 로 보내 주세요.',
      'TODO: 개인정보 보호책임자 이름과 연락처 적기.',
    ]),
  ],
  '시행일: TODO · 이 문서는 초안이에요. 바뀌면 앱에서 먼저 알려 드릴게요.',
);

const _terms = _Doc(
  'SmartBall Play를 써 주셔서 고마워요. 스마트볼과 이 앱으로 안전하고 즐겁게 놀기 위한 약속이에요.',
  [
    _Sec('서비스', [
      '앱은 스마트볼과 연결해 게임을 하고, 말로 새 게임을 만들고, 기록을 모아 보여 줘요. '
          '로그인 없이 이 폰의 기기 ID로 쓸 수 있어요.',
    ]),
    _Sec('안전하게 놀기', [
      '• 던지고 굴리는 게임은 넓고 깨질 물건이 없는 곳에서 해 주세요.',
      '• 사람 얼굴이나 동물을 향해 세게 던지지 않아요.',
      '• 어린아이가 놀 때는 어른이 곁에서 지켜봐 주세요.',
      '• 공이 깨지거나 뜨거워지거나 부풀면 바로 쓰지 말고 문의해 주세요.',
    ]),
    _Sec('AI가 만든 게임', [
      '말로 만든 게임은 AI가 규칙을 만들어요. 가끔 이상하거나 하기 어려운 규칙이 나올 수 있어요. '
          '위험해 보이는 놀이는 하지 말고 "말로 고치기"로 바꾸거나 지워 주세요.',
      '하루에 만들 수 있는 횟수가 정해져 있어요.',
    ]),
    _Sec('하지 말아 주세요', [
      '• 서버를 일부러 망가뜨리거나 너무 많은 요청을 보내는 일',
      '• 다른 사람을 놀리거나 상처 주는 닉네임과 게임',
    ]),
    _Sec('바뀌거나 멈출 수 있어요', [
      '더 좋은 서비스를 위해 기능이 바뀌거나, 점검 등으로 잠깐 멈출 수 있어요. 큰 변화는 앱에서 먼저 알려 드릴게요.',
      'TODO: 유료 기능, 환불, 책임의 한계, 분쟁 해결 조항을 법률 검토 후 적기.',
    ]),
    _Sec('문의', [
      '$supportEmail 로 알려 주세요.',
    ]),
  ],
  '시행일: TODO · 이 문서는 초안이에요.',
);
