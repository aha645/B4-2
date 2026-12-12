#!/usr/bin/env bash
# ↑ 셔뱅(shebang): 이 파일을 bash 로 실행하라는 뜻.
#
# monitor.sh - 대상 프로세스가 끝날 때까지 자원 사용량을 주기적으로 기록한다.
#   사용법: monitor.sh [로그파일] [간격(초)]
#   예)     monitor.sh /evidence/test/monitor.log 2
#   앱보다 먼저 실행해도 된다. 앱이 뜰 때까지 최대 WAIT 초(기본 120) 기다린다.
#
# 한 줄의 기록 항목
#   PID       프로세스 번호
#   CPU       직전 간격 동안 이 프로세스가 쓴 CPU(%). 코어 1개를 계속 쓰면 100%.
#             ps 의 %CPU 는 프로세스 시작 이후 전체 평균이라 급상승이 뭉개진다.
#             그래서 누적 CPU 시간을 두 번 읽어 늘어난 양으로 직접 계산한다.
#   SYS_CPU   같은 간격의 시스템 전체 CPU(%). 모든 코어를 다 쓰면 100%.
#   MEM       물리 메모리 사용량(시스템 전체 메모리 대비 %)
#   RSS       물리 메모리 사용량(MB). 실제로 RAM 에 올라와 있는 양
#   THR       스레드 수
#   STATE     상태. R 실행 중, S 잠들어 대기 중
#   LOG_IDLE  앱 로그에 마지막으로 기록된 뒤 지난 시간(초). 무응답 판단에 쓴다.
#   DISK      루트 파티션 사용률
#
# 자주 나오는 문법
#   $(명령)        명령의 출력 결과를 값으로 사용
#   ${변수:-값}    변수가 비어 있거나 없으면 '값'을 사용
#   A || B         A 가 실패하면 B 실행
#   2>/dev/null    오류 메시지를 버림
#   < <(명령)      명령의 출력을 파일처럼 입력으로 넘김

# -u          : 정의하지 않은 변수를 쓰면 오류로 중단(오타 방지)
# -o pipefail : 파이프(A | B)에서 하나라도 실패하면 전체를 실패로 처리
set -uo pipefail
# 언어 설정을 고정해 명령의 출력 문구와 소수점 표기가 달라지지 않게 한다.
export LC_ALL=C

APP_NAME="${APP_NAME:-agent-leak-app}"                       # 관찰할 프로세스 이름
APP_LOG="${AGENT_LOG_DIR:-/var/log/agent-app}/agent_app.log" # 앱이 쓰는 로그 파일
OUT="${1:-/var/log/agent-app/monitor.log}"                   # 첫째 인자: 기록할 파일
INTERVAL="${2:-2}"                                           # 둘째 인자: 측정 간격(초)
TICK=$(getconf CLK_TCK)    # 1초가 몇 틱인지(보통 100). 커널은 CPU 시간을 틱으로 센다

WAIT="${WAIT:-120}"                                          # 앱이 뜨기를 기다릴 최대 시간(초)

# 앱이 뜰 때까지 기다린다. 앱이 30초 만에 끝나기도 해서, 관제를 먼저 켜 두어야 처음부터 기록된다.
# 앱은 부모(압축 해제용)가 먼저 뜨고 잠시 뒤 자식(실제 작업)이 생긴다. 하나만 있을 때 고르면
# 부모를 관찰하게 되므로 두 개가 될 때까지 기다린다.
#   pgrep -c  찾은 프로세스의 개수    -x  이름이 정확히 같은 것만    --  옵션의 끝
#   SECONDS   스크립트를 시작한 뒤 지난 시간(초). bash 가 자동으로 센다
#   >&2       안내 문구는 오류 출력으로 보내 관제 기록 파일에 섞이지 않게 한다
echo "[INFO] waiting for $APP_NAME ..." >&2
until [ "$(pgrep -c -x -- "$APP_NAME")" -ge 2 ]; do
    (( SECONDS < WAIT )) || { echo "[ERROR] $APP_NAME did not start within ${WAIT}s" >&2; exit 1; }
    sleep 0.1
done
# -n: 가장 나중에 시작된 것 하나, 즉 자식을 고른다.
pid=$(pgrep -n -x -- "$APP_NAME") || { echo "[ERROR] $APP_NAME is not running" >&2; exit 1; }
echo "[INFO] monitoring PID $pid" >&2

# 현재 시점의 누적값 네 개를 출력한다: 프로세스CPU틱 시스템전체틱 시스템유휴틱 부팅후경과(초)
sample() {
    local p s u
    # /proc/PID/stat 의 utime(14번째)+stime(15번째) = 이 프로세스가 쓴 CPU 시간.
    # 앞의 "번호 (이름) " 을 sed 로 지우므로 번호가 2칸 당겨져 12, 13번째가 된다.
    p=$(sed 's/.*) //' "/proc/$pid/stat" 2>/dev/null | awk '{ print $12 + $13 }')
    [[ -n $p ]] || return 1            # 비어 있으면 프로세스가 끝난 것이다
    # /proc/stat 의 'cpu ' 줄: 2~9번째의 합이 전체 시간, 5(idle)+6(iowait)이 쉰 시간
    s=$(awk '/^cpu /{ for (i = 2; i <= 9; i++) t += $i; print t, $5 + $6 }' /proc/stat)
    read -r u _ < /proc/uptime         # 부팅 후 경과 시간(초, 소수 둘째 자리)
    echo "$p $s $u"
}

prev=$(sample) || exit 1               # 첫 측정값. 다음 측정과의 차이를 구하는 기준이 된다
while sleep "$INTERVAL"; do            # 간격만큼 쉬고 반복한다
    cur=$(sample) || break             # 프로세스가 끝났으면 반복을 멈춘다

    # 이전 값(1~4번째)과 현재 값(5~8번째)을 한 줄로 이어 awk 에서 차이를 계산한다.
    #   프로세스 CPU = 늘어난 틱 / 초당 틱 / 지난 시간 * 100
    #   시스템 CPU   = (전체 증가 - 유휴 증가) / 전체 증가 * 100
    read -r cpu sys < <(echo "$prev $cur" | awk -v hz="$TICK" '{
        dt = $8 - $4; ds = $6 - $2
        printf "%.1f %.1f\n", ($5 - $1) / hz / dt * 100, (ds > 0 ? (ds - ($7 - $3)) / ds * 100 : 0) }')
    prev=$cur                          # 이번 값이 다음 계산의 기준이 된다

    # /proc/PID/status 에서 상태, 물리 메모리(kB), 스레드 수를 읽는다.
    read -r rss thr state < <(awk '/^State/{s=$2} /^VmRSS/{r=$2} /^Threads/{t=$2} END{print r+0, t+0, s}' "/proc/$pid/status" 2>/dev/null)
    # 종료 중인 프로세스는 메모리가 먼저 사라진다. 0MB 로 잘못 기록하지 않고 끝낸다.
    [[ ${rss:-0} -gt 0 ]] || break
    # 전체 메모리 대비 비율(%)과 MB 를 "0.24 38.6" 처럼 함께 구한다.
    mem=$(awk -v r="$rss" '/^MemTotal/{ printf "%.2f %.1f", r * 100 / $2, r / 1024 }' /proc/meminfo)
    # 현재 시각 - 로그 파일의 마지막 수정 시각. stat -c %Y 는 수정 시각을 초로 출력한다.
    # 로그 파일이 아직 없으면 현재 시각을 대신 써서 0 이 된다.
    idle=$(( $(date +%s) - $(stat -c %Y "$APP_LOG" 2>/dev/null || date +%s) ))
    disk=$(df -P / | awk 'NR == 2 { print $5 }')     # 둘째 줄의 사용률 칸

    # ${mem% *} 는 공백 앞(비율), ${mem#* } 는 공백 뒤(MB). >> 는 파일 끝에 이어 쓰기.
    echo "[$(date '+%F %T')] PROCESS:$APP_NAME PID:$pid CPU:${cpu}% SYS_CPU:${sys}% MEM:${mem% *}% RSS:${mem#* }MB THR:$thr STATE:$state LOG_IDLE:${idle}s DISK:$disk" >> "$OUT"
done
# 반복을 빠져나왔다 = 프로세스가 사라졌다. 종료를 확인한 시각을 남긴다.
echo "[$(date '+%F %T')] PROCESS:$APP_NAME PID:$pid NOT RUNNING" >> "$OUT"
