import 'dart:async';
import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../ball/virtual_ball.dart';
import '../../game/mat.dart';
import '../../game/rule.dart';
import '../../game/vision_game.dart';
import '../../game/vision_led.dart';
import '../../game/vision_scoring.dart';
import '../../services/app_state.dart';
import '../../services/repos.dart';
import '../icons.dart';
import '../play/game_runner.dart';
import '../play/play_screen.dart' show ResultScreen;
import '../theme.dart';
import '../virtual_ball_panel.dart';
import '../widgets.dart';
import 'ar_camera.dart';
import 'mat_overlay.dart';

/// 화면 확인용 고정 상태 (카메라·서버 없이).
class ArDemo {
  const ArDemo({
    required this.backdrop,
    this.h,
    this.imageWidth = 1170,
    this.imageHeight = 2532,
    this.markers = 4,
    this.trail = const [],
    this.ball,
    this.started = true,
    this.setup,
    this.drawOverlay = true,
  });
  final String backdrop;
  final Homography? h;
  final double imageWidth, imageHeight;
  final int markers;
  final List<(double, double)> trail;
  final (double, double)? ball;
  final bool started;
  final void Function(VisionGameEngine e)? setup;
  final bool drawOverlay;
}

/// 08 매트 비추기 → 09 AR 굴리기 → 10 판정 / 11 빙고 → 07 결과.
class ArScreen extends StatefulWidget {
  const ArScreen(
      {super.key,
      required this.rule,
      this.players = const [],
      this.savedId,
      this.demo});
  final Rule rule;
  final List<Profile> players;
  final String? savedId;
  final ArDemo? demo;

  @override
  State<ArScreen> createState() => _ArScreenState();
}

class _ArScreenState extends State<ArScreen> {
  Rule get rule => widget.rule;
  ArDemo? get demo => widget.demo;
  late final String matId = rule.strParam('mat');
  MatDef? mat;
  ArCamera? camera;
  GameRunner? runner;
  CaptureKeeper? keeper;
  bool _leaving = false;
  bool _capturing = false;
  String? _lastPhase; // 멈춤으로 바뀔 때 사진은 한 번만
  bool _showPad = false;

  VisionGameEngine? get engine => runner?.engine as VisionGameEngine?;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMat());
    if (demo == null) {
      camera = ArCamera(mat: matId, ball: 'A')..addListener(_refresh);
      unawaited(camera!.init());
    } else if (demo!.started) {
      _start();
      demo!.setup?.call(engine!);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _loadMat() async {
    MatDef? m;
    if (demo == null) {
      try {
        m = await app.api.mat(matId);
      } catch (_) {}
    }
    m ??= MatDef.fromJson(
        jsonDecode(await rootBundle.loadString('assets/mats/$matId.json'))
            as Map<String, dynamic>);
    if (mounted) setState(() => mat = m);
  }

  void _start() {
    final r = GameRunner(rule, onSend: (s, c) => keeper?.onSent(s, c));
    r.engine.playerNames = [for (final p in widget.players) p.nickname];
    keeper = CaptureKeeper((slot, cmd) {
      if (!app.demo) r.links[slot]?.send(cmd);
    });
    runner = r;
    r.addListener(_onEngine);
    if (demo == null) {
      keeper!.start(r.links.keys);
      _showPad = r.links.values.any((l) => l is VirtualBall);
    }
    r.start();
    camera?.clearTrail();
    setState(() {});
  }

  void _onEngine() {
    if (!mounted) return;
    final e = engine!;
    setState(() {});
    if (e.phase == 'stopped' && _lastPhase != 'stopped' && demo == null) {
      unawaited(_capture());
    }
    _lastPhase = e.phase;
    if (e.phase == 'ready') camera?.clearTrail();
    if (e.finished && !_leaving) {
      _leaving = true;
      keeper?.stop();
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(
            builder: (_) => ResultScreen(
              engine: e,
              players: widget.players,
              savedId: widget.savedId,
              startedAt: runner!.startedAt,
            ),
          ),
        );
      });
    }
  }

  /// 멈추면 원본 해상도 사진 1장 → /vision/judge.
  Future<void> _capture() async {
    final e = engine;
    if (e == null || _capturing) return;
    final cam = camera;
    if (cam == null || cam.cam == null) return; // 카메라 없으면 버튼으로
    _capturing = true;
    setState(() {});
    try {
      // 공이 완전히 서도록 아주 잠깐
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final jpeg = await cam.takeStill();
      if (jpeg != null) await e.submitPhoto(jpeg);
    } finally {
      _capturing = false;
      if (mounted) setState(() {});
    }
  }

  /// 카메라가 없을 때(시뮬레이터) 사진첩에서.
  Future<void> _pickPhoto() async {
    final e = engine;
    if (e == null) return;
    try {
      final x = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 2000, imageQuality: 88);
      if (x == null) return;
      await e.submitPhoto(await x.readAsBytes());
    } catch (_) {}
  }

  void _act(String id) {
    final e = engine;
    if (e == null) return;
    if (id == 'photo') {
      if (camera?.cam != null) {
        unawaited(_capture());
      } else {
        unawaited(_pickPhoto());
      }
      return;
    }
    if (id == 'retake') {
      runner!.act('retake'); // → stopped → 자동 촬영
      return;
    }
    runner!.act(id);
  }

  @override
  void dispose() {
    keeper?.stop();
    runner?.removeListener(_onEngine);
    runner?.dispose();
    camera?.removeListener(_refresh);
    camera?.dispose();
    if (!app.demo) app.ballAll(BallLight.off);
    super.dispose();
  }

  // ---------------- 그리기 ----------------

  int get _markers => demo?.markers ?? camera?.markers ?? 0;

  Homography? get _h => demo != null ? demo!.h : camera?.drawH;

  Map<String, Color> _fills() {
    final e = engine;
    if (e == null) return const {};
    if (rule.type == GameType.bingo) {
      final rules = e.rules as BingoRules;
      final plan = e.current;
      final board = plan?.round ?? 0;
      return {
        for (final en in rules.boardOf(e.records, board).entries)
          'cell_${en.key}': C.players[en.value % C.players.length],
      };
    }
    if (e.phase == 'scored' && e.records.isNotEmpty) {
      final last = e.records.last;
      final z = last.landing.zone;
      if (z != null && last.outcome.success) {
        final ring = last.outcome.ring;
        return {ring != null && ring > 0 ? 'ring_$ring' : z: C.win};
      }
    }
    if (rule.type == GameType.colorCall && e.current?.call != null) {
      return {e.current!.call!: C.text};
    }
    return const {};
  }

  @override
  Widget build(BuildContext context) {
    final e = engine;
    final m = mat;
    final h = _h;
    final started = e != null;
    final w = MediaQuery.sizeOf(context).width;
    final virtual =
        runner?.links.values.whereType<VirtualBall>().toList() ?? const [];

    final ballMm = demo != null ? demo!.ball : camera?.ballMm;
    final trail =
        demo != null ? demo!.trail : (camera?.trail.points ?? const []);
    final showBall = started && e.phase != 'ready' || demo?.ball != null;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _backdrop(),
          if (m != null && h != null && (demo?.drawOverlay ?? true))
            CustomPaint(
              painter: MatOverlayPainter(
                mat: m,
                h: h,
                imageWidth: demo?.imageWidth ?? camera!.frameW.toDouble(),
                imageHeight: demo?.imageHeight ?? camera!.frameH.toDouble(),
                fills: _fills(),
                trail: showBall ? trail : const [],
                ball: showBall ? ballMm : null,
                ballColor: e?.phase == 'scored' ? C.win : C.listen,
                faint: !started,
              ),
            ),
          // 위·아래 어둡게
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: started && rule.type == GameType.bingo ? 230 : 190,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xB3000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: !started ? 360 : (e.phase == 'scored' ? 380 : 270),
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x0005070C), Color(0xF005070C)],
                  stops: [0, 0.45],
                ),
              ),
            ),
          ),
          if (!started) ..._setup(context) else ..._game(context, e, w),
          if (virtual.isNotEmpty && _showPad)
            Positioned(
              left: 12,
              right: 12,
              top: context.topPad(rule.type == GameType.bingo ? 190 : 170),
              child: VirtualBallPanel(balls: virtual, vision: true),
            ),
          if (_capturing)
            Positioned.fill(
              child: Container(
                color: const Color(0x55000000),
                alignment: Alignment.center,
                child: Text('찰칵! 판정 중…', style: T.d(30)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _backdrop() {
    if (demo != null) {
      return Image.asset(demo!.backdrop, fit: BoxFit.cover);
    }
    final c = camera?.cam;
    if (c != null && camera!.ready) {
      final ps = c.value.previewSize;
      // previewSize는 가로 기준 → 세로 화면에서는 뒤집어서 cover
      return ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: ps?.height ?? 1080,
            height: ps?.width ?? 1920,
            child: CameraPreview(c),
          ),
        ),
      );
    }
    return Container(
      color: const Color(0xFF07080C),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 40),
      child: Text(
        camera?.noCamera == true
            ? '카메라를 쓸 수 없어요\n사진첩이나 손으로 골라서 할 수 있어요'
            : '카메라 켜는 중…',
        textAlign: TextAlign.center,
        style: T.b(14, color: C.muted, height: 1.6),
      ),
    );
  }

  Widget _round(String icon, VoidCallback onTap, String label) => CircleButton(
        icon: icon,
        onTap: onTap,
        bg: const Color(0xB30D0F15),
        border: null,
        semantics: label,
      );

  List<Widget> _setup(BuildContext context) {
    final n = _markers;
    final all = n >= 4;
    final noCam = camera?.noCamera == true;
    final hint = all
        ? '다 찾았어! 폰을 그대로 두고 시작해 줘.'
        : n == 0
            ? '매트 네 모서리의 검은 네모 표시가 화면에 다 들어오게 비춰 주세요.'
            : '노란 테두리 표시가 아직 흐릿해요. 손이나 공이 가리고 있지 않은지 봐 주세요.';
    return [
      Positioned(
        top: context.topPad(56),
        left: 16,
        right: 16,
        child: Row(
          children: [
            _round(Ic.back, () => Navigator.pop(context), '뒤로'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(rule.title, style: T.d(20)),
                  Text('${mat?.title ?? '매트'}를 화면에 담아 주세요',
                      style: T.b(12, color: C.soft)),
                ],
              ),
            ),
          ],
        ),
      ),
      Positioned(
        left: 20,
        right: 20,
        bottom: context.bottomPad(34),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('$n/4', style: T.m(34, color: n > 0 ? C.win : C.muted)),
                const SizedBox(width: 10),
                Text(all ? '모서리 표시를 다 찾았어' : '모서리 표시를 찾았어', style: T.d(20)),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: 6,
                      decoration: BoxDecoration(
                          color: i < n ? C.win : C.dim,
                          borderRadius: BorderRadius.circular(3)),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            Text(camera?.error ?? hint,
                style: T.b(15, color: const Color(0xFFDFE3EC), height: 1.6)),
            const SizedBox(height: 14),
            Text('· 매트 앞 1m쯤에서, 위에서 비스듬히', style: T.b(13, color: C.muted)),
            const SizedBox(height: 6),
            Text('· 폰을 거치대에 세워 두면 끝까지 손을 안 써도 돼요',
                style: T.b(13, color: C.muted)),
            const SizedBox(height: 14),
            if (noCam)
              BigButton(
                label: '카메라 없이 시작',
                color: C.text,
                textColor: C.bg,
                height: 58,
                fontSize: 20,
                onTap: _start,
              )
            else
              BigButton(
                label: all ? '시작!' : '네 개 다 찾으면 시작',
                color: all ? C.win : C.off,
                textColor:
                    all ? const Color(0xFF062014) : const Color(0xFF8C94A6),
                height: 58,
                fontSize: 20,
                onTap: all ? _start : null,
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _game(BuildContext context, VisionGameEngine e, double w) {
    final plan = e.current;
    final player = plan?.player ?? 0;
    final isBingo = rule.type == GameType.bingo;
    final total = e.rules.plans.isEmpty ? null : e.rules.plans.length;
    final idx = e.phase == 'scored' ? e.records.length : e.records.length + 1;
    final scoreColor = e.phase == 'scored' ? C.win : C.text;
    final top = <Widget>[
      Positioned(
        top: context.topPad(54),
        left: 16,
        right: 16,
        child: Column(
          children: [
            Row(
              crossAxisAlignment: isBingo
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                if (e.phase == 'scored' && !isBingo)
                  const SizedBox(width: 44)
                else
                  _round(Ic.pause, () => Navigator.pop(context), '멈추기'),
                Expanded(
                  child: Column(
                    children: [
                      Text(rule.title, style: T.d(18)),
                      if (!isBingo) ...[
                        const SizedBox(height: 2),
                        Text.rich(
                          TextSpan(children: [
                            if (e.names.length > 1)
                              TextSpan(
                                  text: '${e.names[player]} · ',
                                  style: T.b(12, color: C.soft)),
                            TextSpan(
                                text: total != null ? '$idx / $total' : '$idx',
                                style: T.m(12, color: C.soft)),
                            TextSpan(
                                text: '번째 공', style: T.b(12, color: C.soft)),
                          ]),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isBingo)
                  const SizedBox(width: 44)
                else
                  SizedBox(
                    width: 64,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(_n(e.scores[player]),
                            style: T.m(26, color: scoreColor, height: 1)),
                        const SizedBox(height: 2),
                        Text(rule.type == GameType.goal ? '골' : '점',
                            style: T.b(11, color: C.soft)),
                      ],
                    ),
                  ),
              ],
            ),
            if (isBingo) ...[
              const SizedBox(height: 14),
              _bingoPlayers(e),
            ] else if (e.phase != 'scored') ...[
              const SizedBox(height: 20),
              _legend(e),
            ],
          ],
        ),
      ),
    ];

    final Widget bottom = switch (e.phase) {
      'scored' => isBingo ? _bingoScored(e) : _scored(e),
      'retake' => _retake(e),
      'pick' => _pick(e),
      'judging' || 'stopped' => _judging(e),
      _ => _live(e),
    };

    return [
      ...top,
      if (e.phase == 'scored' && !isBingo && e.records.isNotEmpty)
        Positioned(
          top: context.topPad(210),
          left: 0,
          right: 0,
          child: Text(
            _delta(e),
            textAlign: TextAlign.center,
            style: T
                .d(72, color: e.records.last.outcome.success ? C.win : C.lose)
                .copyWith(
              shadows: [
                Shadow(
                    color: (e.records.last.outcome.success ? C.win : C.lose)
                        .withOpacity(0.8),
                    blurRadius: 30),
                const Shadow(color: Color(0x80000000), offset: Offset(0, 4)),
              ],
            ),
          ),
        ),
      Positioned(
          left: 20, right: 20, bottom: context.bottomPad(34), child: bottom),
    ];
  }

  static String _n(num v) =>
      v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

  String _delta(VisionGameEngine e) {
    final last = e.records.last;
    if (rule.type == GameType.targetRoll) {
      final pts = (e.rules as TargetRollRules).pointsOf(last.outcome.ring ?? 0);
      return '+$pts';
    }
    if (rule.type == GameType.curling) {
      final d = last.outcome.distance;
      return d == null ? '?' : '${(d / 10).toStringAsFixed(0)}cm';
    }
    return last.outcome.success ? '+1' : '0';
  }

  Widget _legend(VisionGameEngine e) {
    Widget pt(Color c, String t) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
              color: const Color(0xB80D0F15),
              borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Dot(c, size: 10),
            const SizedBox(width: 6),
            Text(t, style: T.b(13)),
          ]),
        );
    final items = <Widget>[];
    if (rule.type == GameType.targetRoll) {
      final p = (rule.params['points'] as List).cast<int>();
      items.addAll([
        pt(ringColors[0], '가운데 ${p[0]}'),
        pt(ringColors[1], '둘레 ${p[1]}'),
        pt(ringColors[2], '바깥 ${p[2]}'),
      ]);
    } else if (rule.type == GameType.colorCall && e.current?.call != null) {
      const cs = {
        'red': Color(0xFFFF6B6B),
        'yellow': C.speak,
        'green': C.win,
        'blue': C.listen
      };
      items.add(pt(cs[e.current!.call] ?? C.text,
          '${colorNames[e.current!.call]} 칸에 굴려!'));
    } else if (rule.type == GameType.curling) {
      items.add(pt(ringColors[0], '가운데에 가까울수록 이겨'));
    } else if (rule.type == GameType.goal) {
      items.add(
          pt(C.win, (e.rules as GoalRules).allowThrow ? '던져도 돼' : '굴려서 넣기'));
    }
    return Wrap(
        alignment: WrapAlignment.center,
        spacing: 6,
        runSpacing: 6,
        children: items);
  }

  Widget _live(VisionGameEngine e) {
    final moving = e.phase == 'moving';
    final virtual = runner?.links.values.any((l) => l is VirtualBall) ?? false;
    return Column(
      children: [
        Pill(
          text: moving ? '공이 굴러가는 중' : '공이 자홍색으로 켜져 있어',
          dot: moving ? C.listen : C.magenta,
          color: const Color(0xFFBFE3FF),
          bg: C.listen.withOpacity(0.16),
          border: C.listen.withOpacity(0.45),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        ),
        const SizedBox(height: 14),
        Text(
            moving
                ? '멈추면 바로 판정할게!'
                : (e.detail.isNotEmpty && e.detail.length < 18
                    ? e.detail
                    : '굴려 봐!'),
            textAlign: TextAlign.center,
            style: T.d(28, height: 1.3)),
        const SizedBox(height: 14),
        Text('공이 멈추면 자홍색으로 켜지고 사진을 자동으로 찍어요',
            textAlign: TextAlign.center, style: T.b(13, color: C.muted)),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextLink('멈췄어요', size: 14, onTap: () => _act('stopped')),
            if (virtual) ...[
              const SizedBox(width: 18),
              TextLink(_showPad ? '가상 공 숨기기' : '가상 공',
                  size: 14,
                  color: C.muted,
                  onTap: () => setState(() => _showPad = !_showPad)),
            ],
          ],
        ),
      ],
    );
  }

  Widget _judging(VisionGameEngine e) {
    final noCam = camera?.cam == null && demo == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(e.phase == 'judging' ? '판정 중…' : '멈췄다!', style: T.d(32)),
        const SizedBox(height: 4),
        Text(noCam ? '카메라가 없어서 사진을 골라 줘' : '사진을 찍고 있어요. 공을 그대로 둬 줘',
            style: T.b(15, color: C.soft)),
        if (e.phase == 'stopped') ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                    label: noCam ? '사진 고르기' : '다시 찍기',
                    bg: const Color(0xE6161922),
                    height: 50,
                    onTap: () => _act('photo')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GhostButton(
                    label: '손으로 고르기',
                    bg: const Color(0xE6161922),
                    height: 50,
                    onTap: () => _act('manual')),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _retake(VisionGameEngine e) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('다시 찍어 줘', style: T.d(32, color: C.speak)),
          const SizedBox(height: 4),
          Text(e.detail, style: T.b(15, color: C.soft, height: 1.5)),
          const SizedBox(height: 14),
          BigButton(
            label: '다시 찍기',
            color: C.speak,
            height: 58,
            fontSize: 22,
            onTap: () => _act('photo'),
          ),
          const SizedBox(height: 10),
          GhostButton(
              label: '손으로 고르기',
              bg: const Color(0xE6161922),
              height: 50,
              onTap: () => _act('manual')),
        ],
      );

  Widget _pick(VisionGameEngine e) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(e.headline, style: T.d(28)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final a in e.actions)
                Pill(
                  text: a.label,
                  fontSize: 16,
                  bg: a.id == 'back' ? null : const Color(0xE6161922),
                  border: a.id == 'back' ? null : C.line3,
                  color: a.id == 'back' ? C.muted : C.text,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  onTap: () => _act(a.id),
                ),
            ],
          ),
        ],
      );

  Widget _scored(VisionGameEngine e) {
    final last = e.records.last;
    final ok = last.outcome.success;
    final d = distanceOf(last.landing);
    final where = switch (last.outcome.ring) {
      1 => '가운데 원!',
      2 => '가운데 둘레!',
      3 => '바깥 원!',
      _ => last.outcome.text,
    };
    final title = rule.type == GameType.targetRoll ? where : last.outcome.text;
    final sub = [
      if (d != null && last.landing.x != null)
        '가운데에서 ${(d / 10).toStringAsFixed(1)}cm',
      if (last.manual) '손으로 골랐어',
      ok ? '공도 초록으로 반짝' : '공이 빨갛게 반짝',
    ].join(' · ');
    final more = e.rules.next(e.records) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: T.d(32)),
        const SizedBox(height: 4),
        Text(sub, style: T.b(15, color: C.soft)),
        const SizedBox(height: 14),
        BigButton(
          label: more ? '다음 공 굴리기' : '결과 보기',
          color: C.win,
          textColor: const Color(0xFF062014),
          height: 58,
          fontSize: 22,
          onTap: () => _act('next'),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
                child: GhostButton(
                    label: '다시 찍기',
                    bg: const Color(0xE6161922),
                    height: 50,
                    onTap: () => _act('retake'))),
            const SizedBox(width: 10),
            Expanded(
                child: GhostButton(
                    label: '손으로 고르기',
                    bg: const Color(0xE6161922),
                    height: 50,
                    onTap: () {
                      _act('retake');
                      _act('manual');
                    })),
          ],
        ),
      ],
    );
  }

  Widget _bingoPlayers(VisionGameEngine e) {
    final rules = e.rules as BingoRules;
    final board =
        e.current?.round ?? (e.records.isEmpty ? 0 : e.records.last.plan.round);
    final owners = rules.boardOf(e.records, board);
    final turn = e.phase == 'scored' && e.records.isNotEmpty
        ? e.records.last.plan.player
        : e.current?.player;
    return Row(
      children: [
        for (var p = 0; p < e.names.length; p++) ...[
          if (p > 0) const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: p == turn
                    ? C.players[p % 4].withOpacity(0.2)
                    : const Color(0xB30D0F15),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                    color: p == turn
                        ? C.players[p % 4]
                        : C.players[p % 4].withOpacity(0.6),
                    width: p == turn ? 2 : 1),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(e.names[p],
                        style: T.d(19,
                            color: p == turn
                                ? C.text
                                : Color.lerp(
                                    C.players[p % 4], Colors.white, 0.35)!)),
                  ),
                  Text.rich(monoMix(
                      '${owners.values.where((o) => o == p).length}칸', 14)),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _bingoScored(VisionGameEngine e) {
    final rules = e.rules as BingoRules;
    final last = e.records.last;
    final board = last.plan.round;
    final winner = rules.boardWinner(e.records, board);
    final who = e.names[last.plan.player];
    final c = C.players[last.plan.player % 4];
    final bingo = winner != null && winner >= 0;
    String? lineText;
    if (bingo) {
      final owners = rules.boardOf(e.records, board);
      for (final line in BingoRules.lines) {
        if (line.every((x) => owners[x] == winner)) {
          final kind = line[1] - line[0] == 1
              ? '가로'
              : line[1] - line[0] == 3
                  ? '세로'
                  : '대각선';
          lineText = '${line.join(' · ')} $kind 한 줄 완성';
          break;
        }
      }
    }
    final more = e.rules.next(e.records) != null;
    final light = Color.lerp(c, Colors.white, 0.35)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
            bingo
                ? '${e.names[winner]} 빙고!'
                : last.outcome.text.replaceFirst('!', ''),
            style: T.d(40, color: bingo ? light : C.text).copyWith(
                shadows: [Shadow(color: c.withOpacity(0.8), blurRadius: 24)])),
        const SizedBox(height: 4),
        Text(lineText ?? (last.outcome.success ? '$who 칸이 됐어' : '다시 굴려 봐'),
            style: T.b(15, color: C.soft)),
        const SizedBox(height: 14),
        BigButton(
          label: more ? '다음 공 굴리기' : '결과 보기',
          color: c,
          textColor: const Color(0xFF04122A),
          height: 58,
          fontSize: 22,
          onTap: () => _act('next'),
        ),
        const SizedBox(height: 14),
        Text('이미 찬 칸에 멈추면 “거기는 ${e.names[0]} 칸이야!” 하고 다시 굴려요',
            textAlign: TextAlign.center, style: T.b(12.5, color: C.muted)),
      ],
    );
  }
}

/// 사진에서 마커 중심(이미지 px)을 손으로 읽어 만든 데모 H.
Homography demoH(List<(double, double)> markerPx) => Homography.solve(
      const [(60, 60), (740, 60), (740, 540), (60, 540)],
      markerPx,
    );
