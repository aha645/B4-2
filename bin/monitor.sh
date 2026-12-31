#!/usr/bin/env bash
# ↑ 셔뱅(shebang): 이 파일을 bash 로 실행하라는 뜻.
#
# monitor.sh - 대상 프로세스가 끝날 때까지 자원 사용량을 주기적으로 기록하고, 위험 신호가 보이면 경보를 남긴다.
#   사용법: monitor.sh [로그파일] [간격(초)] [스냅샷폴더]
#   예)     monitor.sh /evidence/test/monitor.log 2 /evidence/test
#   앱보다 먼저 실행해도 된다. 앱이 뜰 때까지 최대 WAIT 초(기본 120) 기다린다.
#   스냅샷폴더를 생략하면 로그파일과 같은 폴더(로그파일이 /dev/stdout 이면 앱 로그 폴더)에 저장한다.
#
# 한 줄의 기록 항목
#   PID       프로세스 번호
#   CPU       직전 간격(예: 2초) 동안 이 프로세스가 CPU 를 쓴 시간의 비율(%).
#             2초 중 0.04초를 썼으면 2%, 2초 내내 코어 1개를 썼으면 100%(코어 2개를 꽉 채우면 200%).
#             커널은 프로세스가 지금까지 쓴 CPU 시간을 주행거리계처럼 계속 쌓아 둔다(/proc/PID/stat).
#             간격을 두고 두 번 읽어 늘어난 양만 보므로 "지금" 얼마나 쓰는지가 나온다.
#             ps 의 %CPU 는 "쌓인 전체 ÷ 프로세스가 산 시간"이라, 오래 돈 프로세스는 잠깐 50% 를 써도 거의 변하지 않는다.
#   SYS_CPU   같은 간격 동안 컴퓨터 전체(모든 코어, 모든 프로세스)가 쉬지 않고 일한 시간의 비율(%).
#             코어 32개가 2초 동안 일할 수 있는 64초 중 0.95초를 일했으면 1.5%, 모든 코어가 꽉 차면 100%.
#             CPU 와 달리 100% 가 "코어 전부"라서, 앱이 코어 1개를 꽉 채워도 32코어에서는 약 3% 다.
#             앱만 바쁜지(SYS_CPU 낮음) 컴퓨터 전체가 바쁜지(SYS_CPU 높음) 가르는 데 쓴다.
#             /proc/stat 은 호스트 전체 값이라 compose 의 cpus: 2 와 상관없이 호스트의 모든 코어가 기준이다.
#   MEM       물리 메모리 사용량(시스템 전체 메모리 대비 %)
#   RSS       물리 메모리 사용량(MB). 실제로 RAM 에 올라와 있는 양
#   THR       스레드 수
#   STATE     상태. R 실행 중, S 잠들어 대기 중
#   LOG_IDLE  앱 로그에 마지막으로 기록된 뒤 지난 시간(초). 무응답 판단에 쓴다.
#   DISK      루트 파티션 사용률
#   CPU_MAX   간격(예: 2초)을 0.1초짜리 칸으로 나눠 칸마다 CPU(%)를 재고, 그중 가장 큰 값. 기준은 CPU 와 같다.
#             이 앱은 약 3.1초마다 한 번, 0.1초 안에 CPU 를 몰아 쓴다. 0.04초를 썼다면 2초 평균(CPU)은 2% 지만,
#             그 0.1초 칸만 보면 40% 다. 평균에 묻히는 이런 짧은 급상승을 보려고 남긴다.
#             일이 들어가지 않은 간격은 0% 에 가깝고, 일이 칸 경계에 걸치면 두 칸에 나뉘어 실제보다 작게 나온다.
#             0.1초 칸은 0.01초 단위인 /proc/PID/stat 으로는 ±10%p 가 틀려, 나노초 단위인 schedstat 으로 잰다.
#   LOAD      앱 로그의 마지막 'Current Load' 값(%). CpuWorker 가 없으면 '-'
#
# 경보 줄 (조건을 처음 만족할 때 한 번 ALERT, 조건이 풀리면 한 번 RESOLVED)
#   ALERT:MEM_HIGH    RSS 가 앱의 MEMORY_LIMIT 의 MEM_WARN_PCT%(기본 80) 이상
#   ALERT:MEM_GROWTH  최근 5회 측정 동안 RSS 가 줄지 않고 초당 1MB 넘게 늘었다(누수 의심)
#   ALERT:CPU_HIGH    LOAD 가 CPU_WARN%(기본 45, Watchdog 기준 50% 의 90%) 이상. LOAD 가 없으면 CPU_MAX 로 판정
#                     (Watchdog 은 CpuWorker 의 부하만 본다. 메모리 정리 같은 다른 작업의 순간 CPU 로 경보하지 않는다)
#                     앱을 찾은 뒤 WARMUP_SEC 초(기본 5) 동안은 판정하지 않는다(앱 시작 직후의 순간 CPU 제외)
#   ALERT:HANG        LOG_IDLE 이 HANG_SEC 초(기본 10) 이상이고, 같은 시간 동안 모든 스레드의 문맥 전환(ctxt)이 0회
#                     → 스냅샷폴더/hang_snapshot.txt 에 ps -L, ctxt, top -H, 앱 로그 끝부분, 스레드 스택(py-spy)을 자동 저장
#                     켜진 뒤에는 앱 로그가 다시 써질 때만 RESOLVED 로 푼다(py-spy 가 붙으면 문맥 전환이 생기기 때문)
#   ALERT:EXIT        프로세스가 사라졌다 → 앱 로그의 마지막 줄을 붙여 종료 원인을 이 기록만으로 알 수 있게 한다
#                     (앱의 전체 출력은 앱을 실행할 때 script 로 app.log 에 따로 저장하므로 여기서는 복사하지 않는다)
#
# 자주 나오는 문법
#   $(명령)        명령의 출력 결과를 값으로 사용
#   ${변수:-값}    변수가 비어 있거나 없으면 '값'을 사용
#   A || B         A 가 실패하면 B 실행
#   2>/dev/null    오류 메시지를 버림
#   < <(명령)      명령의 출력을 파일처럼 입력으로 넘김
#   (( 식 ))       정수 계산과 비교. 참이면 성공

# -u          : 정의하지 않은 변수를 쓰면 오류로 중단(오타 방지)
# -o pipefail : 파이프(A | B)에서 하나라도 실패하면 전체를 실패로 처리
set -uo pipefail
# 언어 설정을 고정해 명령의 출력 문구와 소수점 표기가 달라지지 않게 한다.
export LC_ALL=C

APP_NAME="${APP_NAME:-agent-leak-app}"                       # 관찰할 프로세스 이름
APP_LOG="${AGENT_LOG_DIR:-/var/log/agent-app}/agent_app.log" # 앱이 쓰는 로그 파일
OUT="${1:-/var/log/agent-app/monitor.log}"                   # 첫째 인자: 기록할 파일
INTERVAL="${2:-2}"                                           # 둘째 인자: 기록 간격(초). 이 간격마다 정확히 한 줄을 남긴다
# 셋째 인자: 스냅샷 폴더. 없으면 기록 파일의 폴더, 기록 파일이 /dev/... 이면 앱 로그 폴더
if [[ -n ${3:-} ]]; then SNAP_DIR=$3
elif [[ $OUT == /dev/* ]]; then SNAP_DIR=$(dirname "$APP_LOG")
else SNAP_DIR=$(dirname "$OUT"); fi
TICK=$(getconf CLK_TCK)    # 1초가 몇 틱인지(보통 100). 커널은 CPU 시간을 틱으로 센다

WAIT="${WAIT:-120}"                # 앱이 뜨기를 기다릴 최대 시간(초)
MEM_WARN_PCT="${MEM_WARN_PCT:-80}" # MEM_HIGH 기준(MEMORY_LIMIT 대비 %)
CPU_WARN="${CPU_WARN:-45}"         # CPU_HIGH 기준(%)
HANG_SEC="${HANG_SEC:-10}"         # HANG 기준(초). 정상 실행의 LOG_IDLE 은 최대 3초였다
WARMUP_SEC="${WARMUP_SEC:-5}"      # CPU_HIGH 를 판정하지 않는 시작 직후 시간(초). 앱이 뜨는 순간 CPU_MAX 가 51%까지 올랐다

# 간격을 나노초로 바꿔 둔다. 0.1초 측정을 이 시간만큼 반복한 뒤 한 줄을 기록한다.
#   %d 가 아니라 %.0f 를 쓴다. 이미지의 awk(mawk)는 %d 로 2147483647 까지만 출력해, 간격을 3초로 줘도 약 2.1초가 된다.
INTERVAL_NS=$(awk -v i="$INTERVAL" 'BEGIN { printf "%.0f", i * 1000000000 }')

# 앱이 뜰 때까지 기다린다. 앱이 30초 만에 끝나기도 해서, 관제를 먼저 켜 두어야 처음부터 기록된다.
# 앱은 부모(압축 해제용)가 먼저 뜨고 잠시 뒤 자식(실제 작업)이 생긴다. 하나만 있을 때 고르면
# 부모를 관찰하게 되므로 두 개가 될 때까지 기다린다.
#   pgrep -c  찾은 프로세스의 개수    -x  이름이 정확히 같은 것만    --  옵션의 끝
#   SECONDS   스크립트를 시작한 뒤 지난 시간(초, 정수). 어디서도 값을 넣지 않는 bash 의 내장 변수로,
#             읽을 때마다 bash 가 "지금 - 이 셸이 시작된 시각"을 계산해 준다. monitor.sh 를 실행하면
#             새 bash 가 뜨므로 항상 0 에서 시작한다. 예) 시작 3초 뒤에 읽으면 3
#   >&2       안내 문구는 오류 출력으로 보내 관제 기록 파일에 섞이지 않게 한다
echo "[INFO] waiting for $APP_NAME ..." >&2
until [ "$(pgrep -c -x -- "$APP_NAME")" -ge 2 ]; do
    (( SECONDS < WAIT )) || { echo "[ERROR] $APP_NAME did not start within ${WAIT}s" >&2; exit 1; }
    sleep 0.1
done
# -n: 가장 나중에 시작된 것 하나, 즉 자식을 고른다.
pid=$(pgrep -n -x -- "$APP_NAME") || { echo "[ERROR] $APP_NAME is not running" >&2; exit 1; }
found_at=$SECONDS                  # 앱을 찾은 시각. 관제를 먼저 켜고 기다린 시간은 WARMUP_SEC 에 넣지 않는다
echo "[INFO] monitoring PID $pid (snapshots: $SNAP_DIR)" >&2

# 앱이 실행될 때 받은 MEMORY_LIMIT 을 앱의 환경변수(/proc/PID/environ)에서 읽는다.
# 관제 터미널에서 export 하지 않아도 앱과 같은 값을 쓴다. 항목은 \0 으로 구분되어 있어 줄바꿈으로 바꾼다.
#   예) environ 내용 "HOME=/home/agent\0MEMORY_LIMIT=256\0..." → tr 뒤 "MEMORY_LIMIT=256" 줄
#       → awk -F= 가 = 로 나눠 $1="MEMORY_LIMIT", $2="256" → mem_limit=256 (없으면 빈 값)
mem_limit=$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | awk -F= '$1 == "MEMORY_LIMIT" { print $2 + 0 }')

# 프로세스 CPU 시간은 두 곳에서 읽는다.
#   /proc/PID/stat             모든 스레드 합(끝난 스레드 포함), 10ms 단위 → 2초 평균 CPU (sample)
#   /proc/PID/task/*/schedstat 살아 있는 스레드별, 나노초 단위   → 0.1초 최댓값 CPU_MAX (run_ns)
# 0.1초 구간에서는 10ms 단위가 ±10%p 오차라 schedstat 이 필요하고,
# 긴 구간에서는 끝난 스레드까지 세고 top/ps 와 출처가 같은 stat 이 낫다.
# (/proc/PID/schedstat 은 메인 스레드 하나의 값이라 쓰지 않는다)

# sample: 현재 시점의 누적값 네 개를 출력한다. 2초 평균 CPU, SYS_CPU 를 계산하는 재료다.
#   인자       없음
#   읽는 변수  pid
#   읽는 파일  /proc/$pid/stat, /proc/stat, /proc/uptime
#   출력       "프로세스CPU 시스템전체 시스템유휴 경과" 네 값을 공백으로 구분해 한 줄
#                1 프로세스CPU  utime+stime(틱, 1/CLK_TCK 초)   /proc/$pid/stat 14, 15번째
#                2 시스템전체   모든 코어의 CPU 시간 합(틱)     /proc/stat 'cpu ' 줄 2~9번째
#                3 시스템유휴   idle+iowait(틱)                 /proc/stat 'cpu ' 줄 5, 6번째
#                4 경과         부팅 후 경과 시간(초)           /proc/uptime 첫째 값
#   종료 코드  0 정상, 1 /proc/$pid/stat 을 읽지 못함(프로세스가 끝남)
#   바꾸는 것  없음(p, s, u 는 local)
#   예)        prev=$(sample) || exit 1      → "12 151234567 149876543 5012.34"
#              (프로세스가 지금까지 12틱=0.12초, 모든 코어 합 151234567틱 중 149876543틱은 쉼, 부팅 후 5012.34초)
#   네 값은 모두 "지금까지의 누적"이라 하나만으로는 의미가 없고, 2초 뒤에 다시 읽어 늘어난 양을 본다(아래 반복문).
sample() {
    local p s u
    # /proc/PID/stat 의 utime(14번째)+stime(15번째) = 이 프로세스가 쓴 CPU 시간(틱).
    # 이름에 공백이 들어갈 수 있어 앞의 "번호 (이름) " 을 sed 로 지우고 센다. 그만큼 2칸 당겨져 12, 13번째가 된다.
    #   예) "57 (agent-leak-app) S 47 57 ... 9 3 ..." → sed 뒤 "S 47 57 ... 9 3 ..."
    #       → $12=9(utime, 사용자 코드), $13=3(stime, 커널 안) → p=12
    p=$(sed 's/.*) //' "/proc/$pid/stat" 2>/dev/null | awk '{ print $12 + $13 }')
    [[ -n $p ]] || return 1            # 비어 있으면 프로세스가 끝난 것이다
    # /proc/stat 의 'cpu ' 줄은 모든 코어를 합친 누적 시간(틱)이다.
    #   칸:  $1   $2   $3   $4     $5   $6     $7  $8      $9
    #        cpu  user nice system idle iowait irq softirq steal   (뒤의 10, 11번째 guest, guest_nice 는 쓰지 않는다)
    #   2~9번째의 합이 전체 시간, 5(idle)+6(iowait)이 쉰 시간 → s="전체 쉰시간"
    #   예) 파일에는 전체 합 한 줄 뒤에 코어별 줄이 이어진다. 맨 앞 "cpu" 뒤에 공백이 있는 첫 줄만 쓴다.
    #         cpu  900000 1000 300000 149000000 876543 0 157024 0 0 0
    #         cpu0 28125 31 9375 ...
    #       → s="151234567 149876543"
    #   print 대신 printf "%.0f" 를 쓰는 이유는 아래 run_ns 와 같다. 컴퓨터를 오래 켜 두어 합이 2147483647 을 넘으면
    #   print 는 3e+09 처럼 줄여 써서 SYS_CPU 가 틀린다
    s=$(awk '/^cpu /{ for (i = 2; i <= 9; i++) t += $i; printf "%.0f %.0f\n", t, $5 + $6 }' /proc/stat)
    read -r u _ < /proc/uptime         # 부팅 후 경과 시간(초, 소수 둘째 자리). 예) "5012.34 160000.00" → u=5012.34
    #                                    둘째 값(160000.00)은 모든 코어가 쉰 시간의 합(초)이라 쓰지 않고 _ 로 버린다
    echo "$p $s $u"
}

# run_ns: 모든 스레드가 CPU 에서 실행된 시간의 합(나노초). /proc/PID/task/*/schedstat 의 첫째 값이다.
# 틱(0.01초) 단위인 stat 과 달리 나노초 단위라 0.1초 구간도 정확히 잴 수 있다.
#   인자       없음
#   읽는 변수  pid
#   읽는 파일  /proc/$pid/task/*/schedstat (스레드마다 하나)
#   출력       살아 있는 모든 스레드의 실행 시간 합(나노초, 정수). 프로세스가 없으면 0
#   종료 코드  항상 0
#   바꾸는 것  없음
#   예)        n0=$(run_ns); sleep 0.1; n1=$(run_ns)  → (n1-n0)/지난ns*100 이 0.1초 구간 CPU(%)
#              스레드 3개면 cat 출력은 3줄이다(스레드마다 한 줄). 파일에는 칸 이름 없이 숫자만 있다.
#                첫째 칸  실행 시간(ns)  CPU 에서 실제로 실행된 시간의 누적  ← 이 칸만 더한다
#                둘째 칸  대기 시간(ns)  실행할 준비가 됐지만 CPU 차례를 기다린 시간의 누적(잠든 시간은 빼고)
#                셋째 칸  실행 횟수(회)  CPU 를 받아 실행된 횟수의 누적
#              출력 예
#                120500000 3400000 25    스레드 1: 0.1205초 실행, 0.0034초 대기, 25회
#                300000 20000 13         스레드 2: 0.0003초 실행, 0.00002초 대기, 13회
#                200000 10000 18         스레드 3: 0.0002초 실행, 0.00001초 대기, 18회
#              → 120500000 + 300000 + 200000 = 121000000 → run_ns=121000000(0.121초)
#   print 가 아니라 printf "%.0f" 를 쓰는 이유: 이미지의 awk(mawk)는 2147483647(약 2.147초)을 넘는 수를 print 하면
#              2.15141e+09 처럼 줄여 써서 bash 가 계산하지 못하고, 그 뒤 CPU_MAX 가 0.0 으로 잘못 남는다
run_ns() { cat /proc/"$pid"/task/*/schedstat 2>/dev/null | awk '{ s += $1 } END { printf "%.0f\n", s }'; }

# ctxt_sum: 모든 스레드의 문맥 전환 횟수 합(자발적 + 비자발적). 늘지 않으면 어떤 스레드도 실행되지 않은 것이다.
#   인자       없음
#   읽는 변수  pid
#   읽는 파일  /proc/$pid/task/*/status 의 voluntary_ctxt_switches, nonvoluntary_ctxt_switches
#   출력       모든 스레드의 문맥 전환 횟수 합(정수). 프로세스가 없으면 0
#   종료 코드  항상 0
#   바꾸는 것  없음
#   예)        c=$(ctxt_sum)  → 직전 값과 같으면 정체 시간이 늘어난다(HANG 판정)
#              스레드마다 아래 2줄이 있다(스레드 3개면 6줄). 둘째 칸의 숫자를 모두 더한다
#                voluntary_ctxt_switches:	13
#                nonvoluntary_ctxt_switches:	0
#              Deadlock 때 세 스레드가 13+0, 18+0, 26+0 → 57. 10초 뒤에도 57 이면 아무도 실행되지 않았다
ctxt_sum() { cat /proc/"$pid"/task/*/status 2>/dev/null | awk '/ctxt_switches/ { s += $2 } END { print s + 0 }'; }

# now: 현재 시각. 모든 기록 줄의 [시각] 에 쓴다.
#   인자 없음 / 출력 "YYYY-MM-DD HH:MM:SS" (예: 2026-12-23 14:32:04) / 종료 코드 항상 0 / 바꾸는 것 없음
now() { date '+%F %T'; }

# 경보 상태. 같은 경보를 매 줄 반복하지 않고, 시작과 해소 때만 한 번씩 남긴다.
# active: 지금 켜져 있는 경보 이름을 키로 갖는 연관 배열
declare -A active=()
# alert: 경보 상태가 바뀔 때만 OUT 에 한 줄을 남긴다.
#   사용법     alert 이름 조건 설명
#   인자       $1 name  경보 이름(MEM_HIGH, MEM_GROWTH, CPU_HIGH, HANG)
#              $2 on    지금 조건을 만족하는지. 1 만족, 0 불만족
#              $3 msg   ALERT 줄 끝에 붙일 설명
#   읽는 변수  pid, OUT
#   바꾸는 것  active[name] (켜질 때 추가, 풀릴 때 삭제), OUT 파일(이어 쓰기)
#   출력       없음(표준 출력에 쓰지 않는다)
#   동작과 종료 코드
#     on=1, 꺼져 있었음 → active 에 추가, "[시각] ALERT:이름 PID:번호 설명"  → 0 (새로 켜짐)
#     on=1, 이미 켜짐   → 아무것도 하지 않음                              → 1
#     on=0, 켜져 있었음 → active 에서 삭제, "[시각] RESOLVED:이름 PID:번호"  → 1
#     on=0, 꺼져 있었음 → 아무것도 하지 않음                              → 1
#   예)        alert HANG $hang "..." && hang_snapshot   → 처음 켜질 때 한 번만 스냅샷 저장
alert() {
    local name=$1 on=$2 msg=$3
    if (( on )) && [[ -z ${active[$name]:-} ]]; then
        active[$name]=1
        echo "[$(now)] ALERT:$name PID:$pid $msg" >> "$OUT"
        return 0
    elif (( ! on )) && [[ -n ${active[$name]:-} ]]; then
        unset "active[$name]"
        echo "[$(now)] RESOLVED:$name PID:$pid" >> "$OUT"
    fi
    return 1
}

# hang_snapshot: HANG 경보 때 멈춘 상태를 저장한다. 프로세스가 살아 있을 때만 얻을 수 있는 증거다.
# 스택(py-spy)은 root 권한이 필요해, sudo 로 허용된 'py-spy dump' 만 root 로 실행한다(monitor.sh 는 그대로 agent).
# sudo 규칙이 없는 환경이면 실패 사유와 함께 직접 받는 명령을 안내한다.
#   인자       없음
#   읽는 변수  pid, SNAP_DIR, APP_LOG, OUT
#   쓰는 파일  $SNAP_DIR/hang_snapshot.txt (덮어쓰기)
#                ps -L(스레드별 상태, WCHAN), 스레드별 ctxt, top -H 1회, 앱 로그 마지막 5줄,
#                스레드 스택(sudo -n py-spy dump --pid $pid --native, 최대 30초). 실패하면 직접 받는 명령을 안내
#              $OUT (이어 쓰기) "[시각] SNAPSHOT saved 파일경로"
#   출력       없음(모두 파일로)
#   종료 코드  마지막 echo 의 결과라 사실상 항상 0
#   바꾸는 것  없음(f 는 local)
hang_snapshot() {
    local f="$SNAP_DIR/hang_snapshot.txt"
    {
        echo "### $(now) HANG snapshot PID=$pid"
        echo "### ps -L";  ps -L -o pid,tid,stat,time,wchan:20,comm -p "$pid"
        echo "### ctxt";   grep ctxt /proc/"$pid"/task/*/status
        echo "### top -H"; top -H -b -n 1 -p "$pid"
        echo "### app log (last 5)"; tail -n 5 "$APP_LOG"
        # sudo -n: 비밀번호를 묻지 않는다. 허용 규칙이 없으면 멈추지 않고 바로 실패한다
        echo "### stack (sudo -n py-spy dump --pid $pid --native)"
        timeout 30 sudo -n /usr/local/bin/py-spy dump --pid "$pid" --native \
            || echo "### stack 자동 수집 실패 → Mac 에서 실행: docker exec -u root agent-leak bash -c 'py-spy dump --pid $pid --native'"
    } > "$f" 2>&1
    echo "[$(now)] SNAPSHOT saved $f" >> "$OUT"
}

mkdir -p "$SNAP_DIR" 2>/dev/null
prev=$(sample) || exit 1               # 첫 측정값. 다음 측정과의 차이를 구하는 기준이 된다
last_ctxt=$(ctxt_sum); ctxt_since=$SECONDS   # 문맥 전환 수와, 그 값이 마지막으로 바뀐 시각
rss_hist=(); t_hist=()                       # MEM_GROWTH 판정용 최근 5회의 RSS(kB)와 시각(초)

# 다음 기록 예정 시각(ns). 시작 시각에서 INTERVAL 의 배수로만 늘린다.
#   바퀴마다 "지금 + INTERVAL" 로 다시 잡으면, 기록과 경보 판정에 걸린 시간(약 0.1초)이 매번 더해져
#   인자 2 를 줘도 실제로는 약 2.1초마다 기록된다. 예정 시각을 고정해 두면 늦어진 시간이 쌓이지 않는다.
#   예) 시작 10:00:00.000 → 예정 :02.000, :04.000, :06.000 … 한 줄을 쓰는 데 0.1초가 걸려도 그대로다
#   date +%s%N 은 1970년부터 지난 시간을 나노초로 출력한다. 예) 1766483520123456789
next_ns=$(( $(date +%s%N) + INTERVAL_NS ))

while :; do
    # ── 0.1초씩 나눠 재며 예정 시각(next_ns)까지 채운다. 구간마다 CPU(%)를 구해 가장 큰 값을 남긴다.
    #    CPU(%) = 늘어난 실행 시간(ns) / 지난 시간(ns) * 100. bash 는 정수만 계산하므로 *1000 으로 10배 키워
    #    0.1% 단위 정수로 다룬다(392 = 39.2%). 간격 2초면 0.1초 구간을 약 20번 재고, 그중 최댓값이 CPU_MAX 다.
    t0=$(date +%s%N); n0=$(run_ns); cmax=0; alive=1
    while :; do
        # 예정 시각까지 남은 시간이 0.15초 이하면 그만큼만 자고 끝낸다(아주 짧은 구간은 CPU 값이 튄다).
        #   예) 남은 시간 1.234초 → 0.1초 잔다 / 남은 시간 0.123초 → 0.123초 자고 이번 칸을 끝낸다
        #   printf '%09d' 는 9자리로 0 을 채운다: 100000000 → "100000000", 23000000 → "023000000"
        #   그 앞에 "0." 을 붙여 sleep 0.100000000, sleep 0.023000000 이 된다
        left=$(( next_ns - t0 ))
        (( left > 150000000 )) && left=100000000
        (( left > 0 )) && sleep "0.$(printf '%09d' "$left")"
        [[ -e /proc/$pid ]] || { alive=0; break; }
        t1=$(date +%s%N); n1=$(run_ns)
        # 예) 0.1초(t1-t0=100000000ns) 동안 실행 시간이 39200000ns(0.0392초) 늘었다
        #     → c = 39200000 * 1000 / 100000000 = 392 → 39.2%. 지금까지의 최댓값보다 크면 cmax 를 바꾼다
        (( t1 > t0 && n1 >= n0 )) && { c=$(( (n1 - n0) * 1000 / (t1 - t0) )); (( c > cmax )) && cmax=$c; }
        t0=$t1; n0=$n1
        (( t1 >= next_ns )) && break
    done
    (( alive )) || break
    cur=$(sample) || break             # 프로세스가 끝났으면 반복을 멈춘다

    # 2초 전 값(prev)과 지금 값(cur)을 한 줄로 이어 awk 에 넘기고, 같은 항목끼리 빼서 늘어난 양을 구한다.
    #   prev="12 151234567 149876543 5012.34"   cur="16 151240967 149882848 5014.34" 이면
    #
    #   echo 결과  12  151234567  149876543  5012.34  16  151240967  149882848  5014.34
    #   awk 칸     $1  $2         $3         $4       $5  $6         $7         $8
    #              └───────── 2초 전(prev) ─────────┘ └────────── 지금(cur) ──────────┘
    #   항목       프로세스CPU(틱) 시스템전체(틱) 시스템유휴(틱) 경과(초)   ← 앞뒤가 같은 순서
    #
    #   dt   = $8 - $4 = 5014.34 - 5012.34     = 2.00 초   (실제로 지난 시간)
    #   ds   = $6 - $2 = 151240967 - 151234567 = 6400 틱   (모든 코어가 보낸 시간 = 32코어 × 2초 × 100틱)
    #          /proc/stat 은 컨테이너가 아니라 호스트 전체 값이다. compose 의 cpus: 2 는 사용 시간 한도일 뿐
    #          코어를 떼어 주지 않아 컨테이너 안에서도 호스트 코어(이 예에서는 32개)가 모두 보인다.
    #   유휴 = $7 - $3 = 149882848 - 149876543 = 6305 틱   (그중 쉰 시간)
    #   hz   = TICK = 100                                  (1초 = 100틱. -v 로 셸 변수를 awk 변수에 넣는다)
    #
    #   CPU     = ($5 - $1) / hz / dt * 100 = (16 - 12) / 100 / 2.00 * 100 = 2.0   (2초 중 0.04초를 썼다)
    #   SYS_CPU = (ds - 유휴) / ds * 100     = (6400 - 6305) / 6400 * 100   = 1.5   (모든 코어 중 쉬지 않은 비율)
    #   → printf 가 "2.0 1.5" 를 출력하고, read 가 공백으로 나눠 cpu=2.0, sys=1.5 로 받는다
    #   ds 가 0 이면(시간이 안 지남) 0 으로 나누지 않도록 SYS_CPU 를 0 으로 둔다.
    read -r cpu sys < <(echo "$prev $cur" | awk -v hz="$TICK" '{
        dt = $8 - $4; ds = $6 - $2
        printf "%.1f %.1f\n", ($5 - $1) / hz / dt * 100, (ds > 0 ? (ds - ($7 - $3)) / ds * 100 : 0) }')
    prev=$cur                          # 이번 값이 다음 계산의 기준이 된다

    # /proc/PID/status 에서 상태, 물리 메모리(kB), 스레드 수를 읽는다.
    #   예) 파일에는 항목마다 한 줄씩 있다. 그중 아래 3줄만 쓴다.
    #         State:	S (sleeping)
    #         VmRSS:	  219034 kB
    #         Threads:	1
    #       → awk 가 둘째 칸만 모아 끝(END)에서 한 줄로 출력한다: "219034 1 S"
    #       → read 는 한 줄만 읽으므로 이 한 줄을 공백으로 나눠 rss=219034 thr=1 state=S
    read -r rss thr state < <(awk '/^State/{s=$2} /^VmRSS/{r=$2} /^Threads/{t=$2} END{print r+0, t+0, s}' "/proc/$pid/status" 2>/dev/null)
    # 종료 중인 프로세스는 메모리가 먼저 사라진다. 0MB 로 잘못 기록하지 않고 끝낸다.
    [[ ${rss:-0} -gt 0 ]] || break
    # 전체 메모리 대비 비율(%)과 MB 를 "0.33 213.9" 처럼 함께 구한다.
    #   예) /proc/meminfo 의 첫 줄: MemTotal:       65536000 kB   (둘째 칸이 전체 메모리)
    #       rss=219034 → 219034*100/65536000 = 0.33%, 219034/1024 = 213.9MB → "0.33 213.9"
    mem=$(awk -v r="$rss" '/^MemTotal/{ printf "%.2f %.1f", r * 100 / $2, r / 1024 }' /proc/meminfo)
    # 현재 시각 - 로그 파일의 마지막 수정 시각. stat -c %Y 는 수정 시각을 초로 출력한다.
    # 로그 파일이 아직 없으면 현재 시각을 대신 써서 0 이 된다.
    #   예) date +%s          → 1798019836   (2026-12-23 18:57:16, 지금)
    #       stat -c %Y 로그   → 1798019825   (2026-12-23 18:57:05, 로그를 마지막으로 쓴 시각)
    #       → idle=11 (둘 다 초 단위로 버려 1초 오차가 있다)
    idle=$(( $(date +%s) - $(stat -c %Y "$APP_LOG" 2>/dev/null || date +%s) ))
    disk=$(df -P / | awk 'NR == 2 { print $5 }')     # 둘째 줄의 사용률 칸
    # 앱 로그에서 마지막 'Current Load: 12.34%' 의 숫자. 없으면 '-'
    #   grep -o 가 "Current Load: 42.30" 부분만 꺼내고, tail 이 마지막 것만 남기고, awk 가 셋째 칸 42.30 을 출력
    #   ${load:--} 는 load 가 비었으면 '-' 를 넣는다(:- 뒤의 - 가 기본값)
    load=$(grep -o 'Current Load: [0-9.]*' "$APP_LOG" 2>/dev/null | tail -n 1 | awk '{ printf "%.2f", $3 }')
    load=${load:--}
    cmax_txt="$(( cmax / 10 )).$(( cmax % 10 ))"   # 0.1% 단위 정수를 소수로: 392 → 몫 39, 나머지 2 → "39.2"

    # ${mem% *} 는 공백 앞(비율), ${mem#* } 는 공백 뒤(MB). >> 는 파일 끝에 이어 쓰기.
    #   예) mem="0.33 213.9" → ${mem% *}=0.33, ${mem#* }=213.9
    echo "[$(now)] PROCESS:$APP_NAME PID:$pid CPU:${cpu}% SYS_CPU:${sys}% MEM:${mem% *}% RSS:${mem#* }MB THR:$thr STATE:$state LOG_IDLE:${idle}s DISK:$disk CPU_MAX:${cmax_txt}% LOAD:${load}%" >> "$OUT"

    # ── 경보 판정 ─────────────────────────────────────────────
    # MEM_HIGH: RSS(kB) * 100 >= MEMORY_LIMIT(MB) * 1024 * 기준%. MEMORY_LIMIT 을 못 읽으면 판정하지 않는다.
    #   "RSS >= 한도의 80%" 를 정수로만 비교하려고 양쪽에 100 을 곱했다.
    #   예) rss=219034kB, 한도 256MB → 219034*100 = 21903400 >= 256*1024*80 = 20971520 → 1(켜짐)
    #       즉 RSS 가 204.8MB 이상이면 켜진다
    if [[ -n $mem_limit ]]; then
        alert MEM_HIGH $(( rss * 100 >= mem_limit * 1024 * MEM_WARN_PCT )) \
            "RSS:${mem#* }MB >= ${MEM_WARN_PCT}% of MEMORY_LIMIT ${mem_limit}MB"
    fi

    # MEM_GROWTH: 최근 5회의 RSS 가 한 번도 줄지 않았고, 처음과 끝의 차이가 초당 1MB(1024kB) 넘게 늘었다.
    #   예) 최근 5회 RSS 14234, 39834, 65434, 91034, 116634kB, 시각 2, 4, 6, 8, 10초
    #       → 한 번도 줄지 않았고, 늘어난 양 102400kB > 1024 * 8초 = 8192kB → 1(켜짐)
    rss_hist+=("$rss"); t_hist+=("$SECONDS")
    # 6개가 되면 가장 오래된 것([0])을 빼서 최근 5개만 남긴다. ${배열[@]:1} 은 둘째부터 끝까지
    (( ${#rss_hist[@]} > 5 )) && { rss_hist=("${rss_hist[@]:1}"); t_hist=("${t_hist[@]:1}"); }
    grow=0
    if (( ${#rss_hist[@]} == 5 )); then
        grow=1
        for i in 1 2 3 4; do (( rss_hist[i] >= rss_hist[i-1] )) || grow=0; done
        span=$(( t_hist[4] - t_hist[0] ))
        (( span > 0 && (rss_hist[4] - rss_hist[0]) > 1024 * span )) || grow=0
    fi
    alert MEM_GROWTH $grow "RSS rising for 5 samples ($(( rss_hist[0] / 1024 ))MB -> $(( rss_hist[${#rss_hist[@]}-1] / 1024 ))MB)"

    # CPU_HIGH: 앱이 보고한 부하(LOAD)가 있으면 그것으로, 없으면 0.1초 최댓값(CPU_MAX)으로 판정한다.
    #   Watchdog 이 보는 값은 CpuWorker 의 부하라서, LOAD 가 있을 때 프로세스 전체 CPU 로 판정하면
    #   메모리 정리 순간의 급상승(정상 조건에서 66.7%)에도 경보가 켜진다. 소수 비교는 awk 로 한다.
    #   예) LOAD=46.90 → 46.90 >= 45 → 1 / LOAD='-', CPU_MAX=12.3 → 12.3 >= 45 → 0
    hot=$(awk -v m="$cmax_txt" -v l="$load" -v w="$CPU_WARN" 'BEGIN { v = (l != "-") ? l : m; print (v >= w) ? 1 : 0 }')
    (( SECONDS - found_at < WARMUP_SEC )) && hot=0   # 앱을 찾은 직후는 판정하지 않는다
    alert CPU_HIGH "$hot" "CPU_MAX:${cmax_txt}% LOAD:${load}% >= ${CPU_WARN}%"

    # HANG: 문맥 전환 수가 바뀌면 그 시각을 기억한다. 로그도 멈추고 전환도 HANG_SEC 초 동안 없으면 경보.
    #   예) 전환 수가 마지막으로 바뀐 것이 관제 시작 6초 때(ctxt_since=6), 지금 SECONDS=17, idle=11
    #       → 11 >= 10 이고 17 - 6 = 11 >= 10 → hang=1 → 처음 켜지면 ALERT:HANG 과 스냅샷 저장
    c=$(ctxt_sum)
    [[ $c != "$last_ctxt" ]] && { last_ctxt=$c; ctxt_since=$SECONDS; }
    # 한 번 켜진 뒤에는 앱 로그가 다시 써질 때만 푼다. 스냅샷의 py-spy 가 스택을 읽으려고 스레드를
    # 잠깐 멈추면(ptrace) 문맥 전환 수가 늘어나, 전환 수로 풀면 2초 뒤 RESOLVED, 12초 뒤 다시 HANG 이 반복된다.
    if [[ -n ${active[HANG]:-} ]]; then
        hang=$(( idle >= HANG_SEC ))
    else
        hang=$(( idle >= HANG_SEC && SECONDS - ctxt_since >= HANG_SEC ))
    fi
    alert HANG $hang "LOG_IDLE:${idle}s, no context switch for $(( SECONDS - ctxt_since ))s" && hang_snapshot

    # 다음 예정 시각. 스냅샷 저장처럼 오래 걸려 이미 지난 칸은 건너뛰고 다음 칸에 맞춘다.
    #   예) :16 에 기록 → 다음 예정 :18. 스냅샷에 3초가 걸려 지금 :19 이면 :18 은 지났으므로 :20 으로
    next_ns=$(( next_ns + INTERVAL_NS ))
    t1=$(date +%s%N)
    while (( next_ns <= t1 )); do next_ns=$(( next_ns + INTERVAL_NS )); done
done

# 반복을 빠져나왔다 = 프로세스가 사라졌다. 종료를 확인한 시각과 앱 로그의 마지막 줄을 남긴다.
# 마지막 줄로 장애 종류가 구분된다(MemoryGuard Self-terminating, CPU Threshold Violated, WAITING ... BLOCKED).
# cut -c 25- 는 앞의 시각 '2026-12-22 11:31:47,366 '(24글자)을 뗀다. 줄 앞에 관제 시각이 이미 있다.
#   예) 2026-12-23 18:57:05,758 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
#       → [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
# 종료 코드는 앱을 실행한 셸만 알 수 있으므로, 앱 터미널의 exit_code= 를 함께 본다.
echo "[$(now)] PROCESS:$APP_NAME PID:$pid NOT RUNNING" >> "$OUT"
echo "[$(now)] ALERT:EXIT PID:$pid last log: $(tail -n 1 "$APP_LOG" 2>/dev/null | cut -c 25-)" >> "$OUT"
