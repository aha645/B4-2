#!/usr/bin/env bash
# run_case.sh - 한 조건으로 앱을 실행하고 증거를 /evidence/<이름>/ 에 모은다.
#   사용법: run_case.sh <이름> <MEMORY_LIMIT> <CPU_MAX_OCCUPY> <MULTI_THREAD_ENABLE> <최대 관찰 시간(초)>
#   예)     run_case.sh oom_test 256 50 false 120
#
# 만들어지는 파일
#   app.log       앱의 화면 출력 전체
#   monitor.log   monitor.sh 가 2초마다 남긴 관제 기록
#   burst.log     0.1초 간격의 CPU 측정(이름이 cpu_burst 로 시작할 때만)
#   top.log       약 5초마다의 top 결과
#   snapshot.txt  관찰 시간이 끝나도 앱이 살아 있을 때 ps, top -H 등으로 본 상태
#   result.txt    조건, 생존 시간, 종료 코드
#
# 실행 순서: 정리 -> 앱 시작 -> 부팅 대기 -> 관제 시작 -> 종료 또는 시간 초과까지 대기 -> 결과 저장
#
# 자주 나오는 문법
#   명령 &      백그라운드로 실행.  $!  방금 백그라운드로 실행한 프로세스의 번호
#   $?          직전 명령의 종료 코드(0 이면 성공)
#   kill -0     신호를 보내지 않고 프로세스가 살아 있는지만 확인
#   > 파일 2>&1 화면 출력과 오류 메시지를 모두 파일에 저장

set -uo pipefail             # 정의하지 않은 변수 사용을 막고, 파이프의 실패를 감지한다
export LC_ALL=C              # 명령의 출력 형식을 고정한다
name=$1 max=$5               # 실험 이름과 최대 관찰 시간
# export: 이 스크립트가 실행하는 앱에도 환경 변수가 전달되게 한다.
export MEMORY_LIMIT=$2 CPU_MAX_OCCUPY=$3 MULTI_THREAD_ENABLE=$4
APP=agent-leak-app
BIN=$(dirname "$(readlink -f "$0")")     # 이 스크립트가 있는 폴더의 절대 경로
dir=/evidence/$name

# ---------------------------------------------------------------------------
# 정리: 앱은 15034 포트를 하나만 쓰므로 이미 실행 중이면 시작하지 않는다.
# 같은 이름의 이전 결과와 앱 로그는 지운다(LOG_IDLE 이 이전 로그를 보지 않도록).
# ---------------------------------------------------------------------------
pgrep -x "$APP" >/dev/null && { echo "[ERROR] $APP is already running" >&2; exit 1; }
rm -rf "$dir"; mkdir -p "$dir"; rm -f "$AGENT_LOG_DIR/agent_app.log"
cd "$AGENT_HOME" || exit 1

# ---------------------------------------------------------------------------
# 앱 시작
# ---------------------------------------------------------------------------
start=$(date +%s.%N)                     # 시작 시각(초.나노초)
# 앱 출력을 파일로 바로 받으면 버퍼(임시 저장소)에 모였다가 한꺼번에 기록된다. 강제 종료되면
# 버퍼의 내용이 사라져 SELF-TERMINATED, WATCHDOG 문구가 남지 않는다.
# script 명령은 가상 터미널을 붙여 주어 화면에 찍히듯 바로바로 기록된다.
#   -q  시작/종료 안내 문구 생략    -e  앱의 종료 코드를 그대로 돌려줌
#   -f  출력할 때마다 바로 내보냄   -c  실행할 명령
#   /dev/null  script 자체의 기록 파일은 쓰지 않음(화면 출력을 app.raw 로 받는다)
script -qefc "./$APP" /dev/null < /dev/null > "$dir/app.raw" 2>&1 &
job=$!
# 'Agent READY' 가 나올 때까지 0.1초마다 확인한다. 그 전에 끝났으면 부팅 실패다.
until pid=$(pgrep -n -x "$APP") && grep -q 'Agent READY' "$dir/app.raw"; do
    kill -0 $job 2>/dev/null || { cat "$dir/app.raw"; exit 1; }
    sleep 0.1
done

# ---------------------------------------------------------------------------
# 관제 시작
# ---------------------------------------------------------------------------
"$BIN/monitor.sh" "$dir/monitor.log" 2 &
mon=$!
# 이름이 cpu_burst 로 시작하는 실험에서는 0.1초 간격의 정밀 측정도 함께 한다.
# [[ 값 == 패턴* ]] 는 앞부분이 일치하는지 검사한다.
[[ $name == cpu_burst* ]] && "$BIN/cpu_burst.sh" "$dir/burst.log" &

# top 을 한 번 출력한다.
#   -b  화면을 다시 그리지 않고 글자로 출력   -d1  1초 간격   -n2  두 번   -p  이 PID 만
# 첫 화면의 CPU 는 최근 값이 아닌 누적 평균이므로 버리고, 두 번째 화면만 남긴다.
# awk 는 'top -' 으로 시작하는 줄을 세어 두 번째 화면부터 출력한다.
# "$@" 는 함수에 넘긴 추가 옵션(예: -H, 스레드별로 표시).
top_now() { top "$@" -b -d1 -n2 -p "$pid" | awk '/^top -/{ n++ } n == 2'; }
# 앱이 살아 있는 동안 반복 기록. ( ) & 는 이 묶음 전체를 백그라운드로 실행한다.
( while kill -0 "$pid" 2>/dev/null; do top_now; echo; sleep 4; done > "$dir/top.log" ) &

# ---------------------------------------------------------------------------
# 대기: 앱이 스스로 끝나거나 최대 관찰 시간이 될 때까지
# ---------------------------------------------------------------------------
ended=no                                 # yes 면 시간이 다 될 때까지 살아 있었다는 뜻
while kill -0 "$pid" 2>/dev/null; do
    # ${start%.*} 는 시작 시각에서 소수점 아래를 뗀 값이다.
    if (( $(date +%s) - ${start%.*} >= max )); then ended=yes; break; fi
    sleep 0.2
done
end=$(date +%s.%N)

# 스레드별 상태를 출력한다.
#   ps -L     스레드마다 한 줄(TID = 스레드 번호)
#      -o     출력할 항목. stat 상태, pcpu CPU, time 누적 CPU 시간,
#             wchan 잠든 커널 함수(futex_wait = 락을 기다리는 중)
#   ctxt_switches  CPU 를 받았다 놓은 횟수. 늘지 않으면 그동안 한 번도 실행되지 않은 것이다.
threads() {
    date '+%F %T'
    ps -L -o pid,tid,stat,pcpu,time,wchan:20,comm -p "$pid"
    for t in /proc/"$pid"/task/*; do     # task/ 아래에 스레드마다 폴더가 하나씩 있다
        echo "TID ${t##*/} $(awk '/ctxt/{ printf "%s %s  ", $1, $2 }' "$t/status")"
    done
    grep VmRSS "/proc/$pid/status"       # 물리 메모리 사용량
}

# 시간이 다 되도록 살아 있으면 상태를 자세히 남기고 종료시킨다.
if [[ $ended == yes ]]; then
    {
        # [a]gent 로 쓰면 grep 자신의 명령줄은 검색에 걸리지 않는다.
        echo '$ ps -ef | grep agent-leak-app';   ps -ef | grep "[a]gent-leak-app"
        echo; echo '$ ss -ltn';                  ss -ltn      # 열려 있는(-l) TCP(-t) 포트를 숫자로(-n)
        echo; echo '$ 앱 로그의 마지막 기록 시각과 현재 시각'
        stat -c '%y %n' "$AGENT_LOG_DIR/agent_app.log"; date '+%F %T (now)'
        # 10초 간격으로 두 번 찍어 변화가 있는지 비교한다.
        echo; echo '$ ps -L (1차)';              threads
        sleep 10
        echo; echo '$ ps -L (2차, 10초 뒤)';     threads
        echo; echo '$ top -H';                   top_now -H
    } > "$dir/snapshot.txt" 2>&1
    kill -TERM "$pid"                    # 정상 종료 요청(SIGTERM)
fi

# ---------------------------------------------------------------------------
# 결과 저장
# ---------------------------------------------------------------------------
wait $job; rc=$?                         # 앱의 종료 코드. 신호로 죽으면 128 + 신호 번호
                                         #   137 = 128 + 9(SIGKILL), 143 = 128 + 15(SIGTERM)
wait $mon                                # monitor.sh 가 마지막 줄을 쓸 때까지 기다린다
tr -d '\r' < "$dir/app.raw" > "$dir/app.log"; rm "$dir/app.raw"   # 터미널용 문자(\r) 제거
{
    echo "MEMORY_LIMIT=$MEMORY_LIMIT CPU_MAX_OCCUPY=$CPU_MAX_OCCUPY MULTI_THREAD_ENABLE=$MULTI_THREAD_ENABLE"
    # bash 는 소수 계산을 못 하므로 awk 로 종료 시각 - 시작 시각을 구한다.
    awk -v s="$start" -v e="$end" 'BEGIN { printf "survived_sec=%.1f\n", e - s }'
    if [[ $ended == yes ]]; then echo "ended_by=observer (still alive at ${max}s, stopped with SIGTERM)"
    else echo "ended_by=app"; fi
    echo "exit_code=$rc"
} > "$dir/result.txt"
echo "== $name"; cat "$dir/result.txt"
