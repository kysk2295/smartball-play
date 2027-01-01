#!/bin/zsh
# 촬영용 공 조종.  공은 한 번에 한 곳에만 이어지므로 폰 앱을 먼저 닫는다.
#   ./show.sh connect            만들어서 켜고 공과 잇는다
#   ./show.sh light|bomb|win|react|all|check
#   ./show.sh stop | quit | log
set -e
here=${0:A:h}
out=${here:h:h}/tmp/ball_show
app=$out/BallShow.app
mkdir -p $out
case ${1:-log} in
  connect)
    if [[ ! -x $app/Contents/MacOS/BallShow || $here/main.swift -nt $app/Contents/MacOS/BallShow ]]; then
      mkdir -p $app/Contents/MacOS
      cp $here/Info.plist $app/Contents/
      swiftc -O $here/main.swift -o $app/Contents/MacOS/BallShow
      codesign -s - -f $app 2>/dev/null
    fi
    rm -f $out/control $out/log.txt
    open -n $app --args $out ${2:-SmartBall-A} ;;
  log) tail -${2:-20} $out/log.txt ;;
  *) print -n $1 > $out/control.new && mv $out/control.new $out/control ;;
esac
