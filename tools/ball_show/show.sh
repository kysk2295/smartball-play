#!/bin/zsh
# 촬영용 공 조종.  공은 한 번에 한 곳에만 이어지므로 폰 앱을 먼저 닫는다.
#   ./show.sh connect            만들어서 켜고 공과 잇는다 (connect none: 공 없이 시험)
#   ./show.sh light|bomb|win|react|all|check
#   ./show.sh talk               공이랑 이야기 (맥 마이크로 듣는다. 공을 흔들면 시작)
#   ./show.sh say:안녕           말 대신 글로 넣기     ./show.sh voice-mac|voice-ball  목소리 나오는 곳
#   ./show.sh ear-test           공 목소리가 알아들을 만한지 맥 마이크로 들어 본다
#   ./show.sh loud-test          전의 소리와 최대 소리를 공에서 번갈아 들려준다
#   ./show.sh speaker-test       공 스피커가 소리를 내는지 맥 마이크로 잰다
#   ./show.sh stop | quit | log
set -e
here=${0:A:h}
root=${here:h:h}
out=$root/tmp/ball_show
app=$out/BallShow.app
bin=$app/Contents/MacOS/BallShow
mkdir -p $out
case ${1:-log} in
  connect)
    new=($here/*.swift(om[1]))
    if [[ ! -x $bin || $new -nt $bin || $here/Info.plist -nt $bin ]]; then
      mkdir -p $app/Contents/MacOS
      cp $here/Info.plist $app/Contents/
      swiftc -O $here/*.swift -o $bin
      # 개발자 인증서로 서명하면 다시 만들어도 마이크 허락을 또 묻지 않는다. 없으면 임시 서명.
      id=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
      codesign -s ${id:--} -f $app 2>/dev/null
    fi
    url=$(sed -n "/defaultServerUrl =/{n;s/.*'\(.*\)'.*/\1/p;}" $root/apps/smartball_app/lib/services/app_services.dart | head -1)
    # 켜져 있던 것이 공을 붙들고 있으면 새로 이을 수 없다
    if pgrep -f $bin >/dev/null; then
      print -n quit > $out/control
      for i in {1..15}; do pgrep -f $bin >/dev/null || break; sleep 0.2; done
      pkill -f $bin || true
    fi
    rm -f $out/control $out/log.txt $out/said-*.wav(N)
    if [[ $2 == none ]]; then
      nohup $bin $out none $url >$out/dry.txt 2>&1 &
    else
      open -n $app --args $out ${2:-SmartBall-A} $url
    fi ;;
  log) tail -${2:-20} $out/log.txt ;;
  *) print -rn -- $1 > $out/control.new && mv $out/control.new $out/control ;;
esac
