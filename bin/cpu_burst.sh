#!/usr/bin/env bash
# cpu_burst.sh - 프로세스의 CPU 사용률을 약 0.1초 간격으로 잰다.
#   사용법: cpu_burst.sh [출력파일]      (앱이 실행 중일 때 시작하면 앱이 끝날 때까지 기록)
#
# monitor.sh(2초)나 top(1초)의 값은 그 시간의 평균이다. 0.05초 동안만 CPU 를 쓰고 쉬는
# 프로세스는 2초 평균으로 2.5% 로 보인다. 간격을 줄여 이런 짧은 급상승을 찾는다.
#
# /proc/PID/task/TID/schedstat 의 첫째 값은 그 스레드가 CPU 를 쓴 시간(나노초)이다. monitor.sh 가 쓰는
# /proc/PID/stat 은 0.01초 단위라 0.1초 간격으로 재기에는 거칠어 이 값을 쓴다.
# 작업이 메인 스레드가 아닌 별도 스레드에서 돌 수도 있으므로 모든 스레드의 값을 더한다.
set -uo pipefail
export LC_ALL=C
out="${1:-/dev/stdout}"
# -n: 부모와 자식 중 나중에 시작된 자식(실제 작업)을 고른다. -x: 이름이 정확히 같은 것만.
pid=$(pgrep -n -x agent-leak-app) || { echo "[ERROR] agent-leak-app is not running" >&2; exit 1; }

# 시각(초.나노초)과 CPU 사용 시간(나노초)을 한 줄씩 기록한다.
# EPOCHREALTIME 은 bash 가 제공하는 현재 시각(마이크로초까지)으로, date 명령보다 빠르다.
# kill -0 은 신호를 보내지 않고 살아 있는지만 확인한다. 프로세스가 끝나면 반복이 끝난다.
while kill -0 "$pid" 2>/dev/null; do
    sum=0
    for f in /proc/"$pid"/task/*/schedstat; do      # 스레드마다 폴더가 하나씩 있다
        read -r ns _ < "$f" && (( sum += ns ))      # 첫째 값만 읽어 더한다
    done
    (( sum > 0 )) && echo "$EPOCHREALTIME $sum"
    sleep 0.1
done 2>/dev/null |
# 직전 줄과의 차이로 사용률을 구한다: 늘어난 CPU 시간 / 지난 시간 * 100
# strftime 은 초 단위 시각을 읽기 쉬운 형식으로 바꾼다. substr 로 소수 둘째 자리까지 붙인다.
awk 'NR > 1 { split($1, a, "."); printf "%s.%s CPU:%.1f%%\n", strftime("%F %T", a[1]), substr(a[2], 1, 2), ($2 - n) / 1e9 / ($1 - t) * 100 }
     { t = $1; n = $2 }' > "$out"
