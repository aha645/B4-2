# B4-2 시스템 장애 분석 리포트

제공 앱 `agent-leak-app-x86`을 Docker 컨테이너(Ubuntu 22.04)에서 실행해 OOM, CPU 과점유, Deadlock을 재현하고 원인을 분석한 기록이다.
수치와 로그는 2026-12-12에 컨테이너에서 직접 얻은 것이며(Deadlock 스택 추적과 동시 장애 실험만 2026-12-22), 원본은 [evidence/](evidence/)에 있다.

| 읽는 목적 | 위치 |
|---|---|
| 평가 항목별로 확인하기 | [요구사항과 확인 방법](#요구사항과-확인-방법) (20개 항목) |
| 직접 실행해 보기 | [1부. 순서대로 따라 하기](#1부-순서대로-따라-하기) |
| 장애 원인과 조치 | [2부. 분석 리포트](#2부-분석-리포트): [OOM](#리포트-1-oom) · [CPU 과점유](#리포트-2-cpu-과점유) · [Deadlock](#리포트-3-deadlock) · [보너스](#보너스-스케줄링-알고리즘-추론) |
| 질문에 대비하기 | [3부. 핵심 질문과 답변](#3부-핵심-질문과-답변) (25문항) |
| 관제 개선, 심각도, 동시 장애, 회고 | [4부. 운영 개선과 회고](#4부-운영-개선과-회고) |
| 환경, 기록 파일, 명령어 | [부록](#부록) |

---

# 요구사항과 확인 방법

평가 20개 항목마다 충족한 위치와 확인 방법을 정리했다. 항목 이름은 평가 결과의 근거와 피드백에서 정리한 것이다.

- **확인 명령**은 Mac 터미널의 `B4-2` 폴더에서 실행한다. 저장된 원본 기록(`evidence/`)에서 근거를 바로 꺼내 보여 준다.
- 직접 재현해 보려면 **충족 위치**에 적힌 1부의 단계를 따라 한다.
- 명령이 "읽기"인 항목은 문서로 답하는 항목이다. 해당 섹션을 읽어 확인한다.

## 장애 재현과 Before & After (1~6)

| # | 평가 항목 | 충족 위치 | 확인 명령 | 기대 결과 |
|---|---|---|---|---|
| 1 | OOM 재현 증거(메모리 증가, 종료 로그, 시각) | [리포트 1](#리포트-1-oom) 2절, [2단계](#2단계-oom-테스트) | `grep -E "Heap: (250\|275)MB\|MemoryGuard" evidence/oom_256_run1/app.log` | Heap 250 → 275MB 뒤 18:28:38에 `Memory limit exceeded (275MB >= 256MB)`, `Self-terminating process 13176` |
| 2 | OOM Before & After(변수 변경, 생존 시간) | [2부 요약표](#2부-분석-리포트), 리포트 1 4절, [5단계](#5단계-정상-조건-테스트) | `grep -h -E "survived\|exit_code" evidence/oom_256_run1/result.txt evidence/healthy/result.txt` | Before `survived_sec=32.7`, `exit_code=137` / After `survived_sec=599.7`(관찰 종료) |
| 3 | CPU 재현 증거(PID, 종료 패턴, 임계치 로그) | [리포트 2](#리포트-2-cpu-과점유) 2절, [3단계](#3단계-cpu-과점유-테스트) | `grep "PID:17768 NOT" evidence/cpu_100_run1/monitor.log; grep -E "Violated\|WATCHDOG" evidence/cpu_100_run1/app.log` | `PID:17768 NOT RUNNING`(18:32:35), `CPU Threshold Violated! (53.11%)`, `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)` |
| 4 | CPU Before & After | 2부 요약표, 리포트 2 4절 | `grep -h -E "survived\|exit_code" evidence/cpu_100_run*/result.txt` | 3회 `33.6 / 36.6 / 36.7`초, 모두 `exit_code=143`. After는 2번의 `599.7`초 |
| 5 | Deadlock 재현 증거(PID, 멈춤 로그, 전환 횟수 고정) | [리포트 3](#리포트-3-deadlock) 2절 ①~⑤, [4단계](#4단계-deadlock-테스트) | `grep ctxt evidence/deadlock_run1/snapshot.txt` | 18:37:21과 18:37:31의 두 번 모두 TID 20596 / 20745 / 20746의 값이 `13 / 3 / 7`로 같다 |
| 6 | Deadlock Before & After | 2부 요약표, 리포트 3 4절 | `for f in deadlock_run1 healthy; do awk -F'LOG_IDLE:' 'NF>1{v=$2+0; if(v>m)m=v} END{print FILENAME, m "s"}' evidence/$f/monitor.log; done` | 최대 `LOG_IDLE`이 Before `181s`, After `3s` |

## 보고서와 관제 (7~11)

| # | 평가 항목 | 충족 위치 | 확인 명령 | 기대 결과 |
|---|---|---|---|---|
| 7 | Issue 형식 보고서 3건 | [#1](https://github.com/aha645/B4-2/issues/1) · [#2](https://github.com/aha645/B4-2/issues/2) · [#3](https://github.com/aha645/B4-2/issues/3), 2부 리포트 1~3 | `gh issue list --repo aha645/B4-2` | `[Bug]` 이슈 3건. 본문은 모두 Description, Evidence & Logs, Root Cause Analysis, Workaround & Verification의 4절 |
| 8 | 증거 명시(시각, 핵심 로그, PID) | 리포트 1~3 2절의 "시각 / PID의 상태 / 출처" 표 | `grep -h "Self-terminating process" evidence/oom_256_run*/app.log` | 3회 각각 시각과 PID(`13176`, `13866`, `14549`)가 한 줄에 나온다 |
| 9 | `monitor.sh` 사용법과 주기 | [`bin/monitor.sh`](bin/monitor.sh) 주석, [관제 기록 읽는 법](#관제-기록-읽는-법) | `sed -n '4,6p' bin/monitor.sh` | `사용법: monitor.sh [로그파일] [간격(초)] [스냅샷폴더]`와 예시. 실행하면 2초마다 `[시각] PROCESS:… PID:… CPU:… RSS:… LOG_IDLE:… CPU_MAX:… LOAD:…` 한 줄, 위험 신호가 보이면 `ALERT:` 줄 |
| 10 | 도구 선택과 옵션 의미 | [확인용 명령어 모음](#확인용-명령어-모음), 1부 코드 블록의 주석 | 읽기 | 명령마다 옵션의 뜻과 "볼 것" |
| 11 | 진단 흐름(도구 순서, 판단 근거) | 3부 Q14, Q22, 1부 4단계 ①~⑤ | 4단계를 따라 한다 | 단계마다 ✅ 확인에 적힌 화면이 나온다 |

## 원인 분석 (12~15)

| # | 평가 항목 | 충족 위치 | 확인 명령 | 기대 결과 |
|---|---|---|---|---|
| 12 | 메모리 보호 정책과 강제 종료 이유 | 리포트 1 3절 "종료시킨 주체", "관련 OS 동작 원리", 3부 Q5 | `grep -h MemoryGuard evidence/oom_100/app.log` | 한도를 100으로 낮추면 `(100MB >= 100MB)`에서 종료한다. 커널이 아니라 설정값을 따르는 앱의 장치다 |
| 13 | CPU 보호 정책과 과점유 근거 | 리포트 2 3절 "오류가 아닌 보호 조치였다는 근거", 3부 Q9 | `grep -h Violated evidence/cpu_100_run*/app.log evidence/cpu_51/app.log` | 4회 모두 50%를 넘은 첫 값(`53.11`, `50.46`, `50.69`, `51`%)에서 발동 |
| 14 | 교착상태 조건 | 리포트 3 3절 "4대 조건" 표, 3부 Q13 | `grep -E "ACQUIRED\|WAITING" evidence/deadlock_run1/app.log` | 두 스레드가 락을 하나씩 잡은 채(`ACQUIRED … Holding`) 상대의 락을 기다린다(`WAITING … BLOCKED`) |
| 15 | 순환 대기와 스택 추적 | 리포트 3 2절 ⑥, 3절 그림, [4단계](#4단계-deadlock-테스트) ⑤ | `grep -A3 '"Worker-Thread' evidence/deadlock_stack/stack.txt` | 두 워커가 `os_pbl.py:693`, `:712`의 `PyThread_acquire_lock_timed`(락 획득 대기)에서 멈춰 있다 |

## 개선과 회고 (16~20)

| # | 평가 항목 | 충족 위치 | 확인 명령 | 기대 결과 |
|---|---|---|---|---|
| 16 | 관제 개선(탐지 향상, 알림 조건, 샘플링) | [4.1](#41-관제-개선-제안), [`bin/monitor.sh`](bin/monitor.sh) | `grep -h -E "ALERT\|SNAPSHOT" evidence/alert_*/monitor.log` | OOM은 `MEM_GROWTH`·`MEM_HIGH`, CPU는 `CPU_HIGH`, Deadlock은 `HANG`과 `SNAPSHOT saved`, 세 장애 모두 끝에 `EXIT`. 정상 조건에는 `HANG`이 없다 |
| 17 | 심각도 선정과 예방 기준 | [4.2](#42-심각도-기준과-예방책) | 읽기 | 심각도 기준, 세 장애의 등급(Deadlock S1, OOM S1, CPU S2), 예방책이 각각 다른 표 |
| 18 | 동시 장애의 우선순위와 절차 | [4.3](#43-동시-장애의-우선순위와-대응-순서) | `grep -h note evidence/combined*/result.txt` | 나쁜 조건을 함께 줘도 장애가 하나만 드러난다. 4.3에 5단계 대응 순서 표 |
| 19 | 스레드 안전과 자원 해제 | 리포트 3 4절 "근본 해결 제안", 3부 Q17 | 읽기 | 락 획득 순서 고정(A → B), 제한 시간을 넘기면 가진 락을 놓고 재시도 |
| 20 | 회고와 자동화·문서화 개선 | [4.4](#44-회고) | 읽기 | 겪은 문제, 결과, 다음에는 할 일 표. 자동화 보완안과 문서화 개선은 따로 정리 |

앱 자체의 실행 조건 6가지와 그 확인 명령은 [부록](#앱-실행-조건-충족)에 있다.

---

# 1부. 순서대로 따라 하기

0단계부터 7단계까지 **위에서 아래로** 진행한다. 전체 약 15분이 걸린다.

- 코드 블록은 하나씩 통째로 복사해 붙여 넣는다. `#`으로 시작하는 줄은 설명이므로 함께 붙여 넣어도 된다.
- 블록 위의 **[관제]**, **[앱]**, **[확인]** 은 어느 터미널에 붙여 넣을지를 뜻한다.
- **✅ 확인**에 적힌 화면이 나온 뒤 다음으로 넘어간다.

| 단계 | 할 일 | 걸리는 시간 |
|---|---|---|
| [0단계](#0단계-준비) | 내려받기, 컨테이너 실행 | 3분 |
| [1단계](#1단계-터미널-3개-열기) | 터미널 3개 열기 | 1분 |
| [2단계](#2단계-oom-테스트) | OOM 테스트 | 1분 |
| [3단계](#3단계-cpu-과점유-테스트) | CPU 과점유 테스트 | 2분 |
| [4단계](#4단계-deadlock-테스트) | Deadlock 테스트 | 2분 |
| [5단계](#5단계-정상-조건-테스트) | 정상 조건 테스트(세 장애의 After) | 3분 |
| [6단계](#6단계-결과-비교) | Before & After 비교 | 1분 |
| [7단계](#7단계-정리) | 컨테이너 정리 | 1분 |

## 0단계. 준비

Mac의 터미널에서 실행한다.

```bash
# 저장소를 내려받고 그 폴더로 이동한다. 제공 앱도 app/ 에 들어 있다
git clone https://github.com/aha645/B4-2.git
cd B4-2

# 이미지를 빌드하고 컨테이너를 시작한다
#   up 컨테이너를 만들고 시작   -d 백그라운드로 실행   --build 이미지를 새로 빌드
docker-compose up -d --build

# 실행 중인 컨테이너를 확인한다
docker ps
```

✅ **확인:** `docker ps` 목록에 `agent-leak`이 있다.

> `docker: command not found`가 나오면 아래를 실행하고 다시 한다(OrbStack의 명령 폴더를 현재 터미널에 등록).
> `export PATH=$PATH:/Applications/OrbStack.app/Contents/MacOS/xbin`

**깨끗한 상태로 시작하려면(선택)**

컨테이너의 `/evidence`는 저장소의 `evidence/` 폴더를 그대로 연결한 것(bind mount)이라, 처음부터 리포트 증거(`manual_*`, `alert_*`, 그래프 SVG 등)가 보인다. 1부의 명령은 새 폴더 `my_*`에만 쓰므로 그대로 따라 해도 섞이지 않는다. 기존 기록이 아예 보이지 않는 빈 폴더에서 시작하고 싶으면 연결할 폴더를 바꾼다.

```bash
# 빈 폴더를 먼저 만든다. 없는 폴더를 Docker가 만들면 root 소유가 되어 agent 계정이 쓰지 못한다
mkdir -p runs/clean
# EVIDENCE_DIR 로 연결할 호스트 폴더를 고른다(지정하지 않으면 ./evidence)
docker-compose down
EVIDENCE_DIR=./runs/clean docker-compose up -d --build
docker exec agent-leak ls -A /evidence    # 아무것도 나오지 않으면 성공
```

결과는 호스트의 `runs/clean/`에 바로 생기므로 복사할 필요가 없다. `runs/`는 `.gitignore`에 있어 커밋되지 않는다. 원래대로 돌아가려면 `EVIDENCE_DIR` 없이 `docker-compose down && docker-compose up -d`를 실행한다.

## 1단계. 터미널 3개 열기

터미널 창을 3개 열고, **세 창 모두에서** 아래를 실행해 컨테이너에 들어간다. 이 창들을 5단계까지 계속 쓴다.

```bash
# 컨테이너 안에서 셸을 연다. -it 는 키보드로 입력할 수 있게 터미널을 연결하는 옵션
docker exec -it agent-leak bash
```

✅ **확인:** 세 창 모두 프롬프트가 `agent@agent-leak:~/agent-app$`로 바뀐다.

| 터미널 | 하는 일 |
|---|---|
| **[관제]** | `monitor.sh`로 앱의 CPU, 메모리, 로그 정체를 기록한다 |
| **[앱]** | 앱을 실행한다 |
| **[확인]** | `top`, `ps`로 자세히 들여다본다. 3단계와 4단계에서만 쓴다 |

**관제를 먼저 켜고 앱을 나중에 실행한다.** 앱은 30초 만에 끝나기도 해서, 순서가 바뀌면 기록을 놓친다. `monitor.sh`는 앱이 뜰 때까지 기다려 주므로 서두르지 않아도 된다(최대 120초).

## 2단계. OOM 테스트

조건: `MEMORY_LIMIT`만 256으로 낮춘다.

**① [관제]** 관제를 켠다.

```bash
# 기록을 저장할 폴더를 만든다. /evidence 는 Mac 의 evidence/ 폴더와 연결되어 있다
mkdir -p /evidence/my_oom

# 앱이 뜨기를 기다렸다가 2초마다 상태를 기록하고, 위험 신호가 보이면 ALERT 줄을 남긴다
#   /dev/stdout 화면으로 출력   2 측정 간격(초)   /evidence/my_oom 경보 때 스냅샷을 저장할 폴더
#   | tee 파일  화면에 보이면서 파일에도 저장
./bin/monitor.sh /dev/stdout 2 /evidence/my_oom | tee /evidence/my_oom/monitor.log
```

✅ **확인:** `[INFO] waiting for agent-leak-app ...`이 나온다.

**② [앱]** 앱을 실행한다.

```bash
# 이전 실행의 앱 로그를 지운다(남아 있으면 LOG_IDLE 이 잘못 계산된다)
rm -f $AGENT_LOG_DIR/agent_app.log

# 조건을 정한다. export 는 앱에도 값이 전달되게 하는 명령
export MEMORY_LIMIT=256 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false

# 앱을 실행하고, 끝나면 걸린 시간과 종료 코드를 표시한다
#   time    걸린 시간 표시(real 이 생존 시간)
#   script  화면 출력을 파일에도 저장. -q 안내 줄이기 -e 종료 코드 전달 -f 바로 저장 -c 실행할 명령
#   $?      직전 명령의 종료 코드
time script -qefc ./agent-leak-app /evidence/my_oom/app.log; echo "exit_code=$?"
```

**③ 약 33초 기다린다.** 앱이 스스로 종료된다.

✅ **확인**
- [앱] `SELF-TERMINATED (Memory Limit Exceeded)`, `real 0m32초 안팎`, `exit_code=137`
- [관제] `RSS`가 40MB대에서 270MB 안팎까지 늘다가 `NOT RUNNING`이 나오고 관제도 끝난다
- [관제] 종료 전에 `ALERT:MEM_GROWTH`(누수 의심)와 `ALERT:MEM_HIGH`(한도의 80%), 종료 뒤 `ALERT:EXIT`가 나온다

## 3단계. CPU 과점유 테스트

조건: `CPU_MAX_OCCUPY`만 100으로 올린다. 이번에는 **[확인]도 앱보다 먼저** 켠다.

**① [관제]** 관제를 켠다.

```bash
# 저장 폴더를 만들고 관제를 시작한다
mkdir -p /evidence/my_cpu
./bin/monitor.sh /dev/stdout 2 /evidence/my_cpu | tee /evidence/my_cpu/monitor.log
```

**② [확인]** CPU를 0.1초 간격으로 기록할 준비를 한다.

```bash
# 앱이 뜰 때까지 기다린다. 앱은 부모와 자식 2개로 뜨므로 2개가 될 때까지 0.1초마다 확인한다
#   pgrep -c 찾은 프로세스 개수   -x 이름이 정확히 같은 것만   -ge 2  2 이상
# 이어서 top 으로 기록한다
#   pgrep -n 나중에 뜬 것(실제 작업을 하는 자식)의 번호
#   top -b 글자로 출력   -d 0.1 간격   -n 600 최대 600번   -p 대상 프로세스
#   grep 은 시각 줄과 앱 줄만 남긴다. --line-buffered 는 한 줄씩 바로 저장하는 옵션
until [ "$(pgrep -c -x agent-leak-app)" -ge 2 ]; do sleep 0.1; done; top -b -d 0.1 -n 600 -p $(pgrep -n -x agent-leak-app) | grep --line-buffered -E "^top|agent-l" > /evidence/my_cpu/top.log
```

✅ **확인:** [관제]에 `waiting for agent-leak-app ...`이 나오고, [확인]은 아무 출력 없이 멈춰 있다(기다리는 중이라 정상).

**③ [앱]** 앱을 실행한다.

```bash
# 이전 로그를 지우고, 조건을 정하고, 앱을 실행한다
rm -f $AGENT_LOG_DIR/agent_app.log
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false
time script -qefc ./agent-leak-app /evidence/my_cpu/app.log; echo "exit_code=$?"
```

**④ 27~37초 기다린다.** 앱이 스스로 종료된다(시간은 매번 다르다. 지금까지 6회 실행에서 27.3~36.7초).

✅ **확인:** [앱] `Current Load`가 50%를 넘은 직후 `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`, `exit_code=143`. [관제] 그 직전에 `ALERT:CPU_HIGH`, 종료 뒤 `ALERT:EXIT`

**⑤ [확인]** `Ctrl+C`를 눌러 `top`을 멈춘 뒤, CPU를 쓴 순간만 골라 본다.

```bash
# 시각과 CPU 를 쓴 값만 출력한다. awk 의 $3 은 셋째 칸(시각), $9 는 아홉째 칸(%CPU)
awk '/^top/ { t = $3 } /agent-l/ && $9 > 0 { print t, $9 "%" }' /evidence/my_cpu/top.log
```

✅ **확인:** 약 3초마다 값이 찍히고 대체로 커진다. 맨 첫 값은 시작 직후의 누적 평균이므로 무시한다. 같은 시각에 두 값이 나오면 한 번의 급상승이 나뉜 것이므로 더해서 본다. 최댓값은 실행마다 다르며 50%가 보이지 않아도 정상이다.

## 4단계. Deadlock 테스트

조건: `MULTI_THREAD_ENABLE`만 true로 바꾼다. 이번에는 **[확인]을 앱이 멈춘 뒤에** 쓴다.

**① [관제]** 관제를 켠다.

```bash
# 저장 폴더를 만들고 관제를 시작한다
mkdir -p /evidence/my_deadlock
./bin/monitor.sh /dev/stdout 2 /evidence/my_deadlock | tee /evidence/my_deadlock/monitor.log
```

**② [앱]** 앱을 실행한다.

```bash
# 이전 로그를 지우고, 조건을 정하고, 앱을 실행한다
rm -f $AGENT_LOG_DIR/agent_app.log
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=true
time script -qefc ./agent-leak-app /evidence/my_deadlock/app.log; echo "exit_code=$?"
```

**③ 약 7초 뒤 앱이 멈춘다.** 종료되지 않으므로 그대로 두고 30초쯤 지켜본다.

✅ **확인**
- [앱] `Status: BLOCKED`가 **두 줄** 나온 뒤 아무것도 나오지 않는다
- [관제] `CPU:0.0%`가 이어지고 `LOG_IDLE`만 계속 커진다
- [관제] 멈추고 약 12초 뒤 `ALERT:HANG`과 `SNAPSHOT saved /evidence/my_deadlock/hang_snapshot.txt`가 나온다. 아래 ④를 하지 않아도 멈춘 상태가 자동으로 저장된다

**④ [확인]** 멈춘 상태를 저장한다. 10초 정도 걸린다.

```bash
# 앱의 프로세스 번호를 PID 에 담는다
PID=$(pgrep -n -x agent-leak-app)

# 중괄호로 묶은 명령들의 출력을 화면과 파일에 함께 남긴다
#   ps -ef  프로세스가 살아 있는지. [a] 로 쓰면 grep 자신은 결과에서 빠진다
#   ps -L   스레드별 상태. WCHAN 이 futex_wait 면 락을 기다리는 중
#   ctxt    스레드가 CPU 를 받았다 놓은 횟수. 10초 간격의 두 값이 같으면 실행된 적이 없다
#   top -H  스레드별 CPU, 메모리
{
  date
  ps -ef | grep "[a]gent-leak-app"
  ps -L -o pid,tid,stat,time,wchan:20,comm -p $PID
  grep ctxt /proc/$PID/task/*/status
  sleep 10
  date
  grep ctxt /proc/$PID/task/*/status
  top -H -b -n 1 -p $PID
} | tee /evidence/my_deadlock/snapshot.txt
```

✅ **확인:** 프로세스가 있고, 스레드 3개가 모두 `futex_wait`이며, `ctxt` 값이 10초 전과 같다.

**⑤ [Mac]** 스레드별 스택을 저장한다. Mac에서 **새 터미널 창**을 열고 `B4-2` 폴더에서 실행한다.

```bash
# py-spy 로 멈춘 파이썬 스레드가 지금 어느 함수, 몇 번째 줄에 있는지 읽는다
#   -u root   다른 프로세스의 스택을 읽으려면 root 와 SYS_PTRACE 권한이 필요하다(docker-compose.yml 의 cap_add)
#   --native  C 함수(락을 기다리는 PyThread_acquire_lock_timed)까지 표시
# 결과는 Mac 의 evidence/my_deadlock/stack.txt 에 저장된다
docker exec -u root agent-leak bash -c 'py-spy dump --pid $(pgrep -n -x agent-leak-app) --native' | tee evidence/my_deadlock/stack.txt
```

✅ **확인:** `Worker-Thread-1`과 `Worker-Thread-2`가 모두 `PyThread_acquire_lock_timed`(락 획득 대기)에 있고, `MainThread`는 `join`(워커가 끝나기를 기다림)에 있다.

**⑥ [확인]** 앱은 스스로 끝나지 않으므로 종료시킨다.

```bash
# 종료 요청(SIGTERM)을 보낸다. 이름이 정확히 같은(-x) 프로세스에만 보낸다
pkill -TERM -x agent-leak-app
```

✅ **확인:** [앱] `exit_code=143`, [관제] `NOT RUNNING`

## 5단계. 정상 조건 테스트

세 장애의 After에 해당한다. 조건은 `512 / 50 / false`이다.

**① [관제]** 관제를 켠다.

```bash
# 저장 폴더를 만들고 관제를 시작한다
mkdir -p /evidence/my_healthy
./bin/monitor.sh /dev/stdout 2 /evidence/my_healthy | tee /evidence/my_healthy/monitor.log
```

**② [앱]** 앱을 실행한다.

```bash
# 이전 로그를 지우고, 조건을 정하고, 앱을 실행한다
rm -f $AGENT_LOG_DIR/agent_app.log
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
time script -qefc ./agent-leak-app /evidence/my_healthy/app.log; echo "exit_code=$?"
```

**③ 2분 30초쯤 지켜본다.** 앞의 세 테스트가 끝나거나 멈춘 시간을 훨씬 넘겨도 계속 실행된다.

✅ **확인:** [앱] 약 66초마다 `MEMORY RECOVERED (Cache Cleared)`가 나오고, 부하는 50%에 닿으면 `Starting cooldown`과 함께 내려간다. [관제] `ALERT:HANG`은 나오지 않는다. 앱이 한도 가까이 갔다가 스스로 내려오므로 `MEM_HIGH`, `CPU_HIGH`는 켜졌다가 `RESOLVED`로 풀리기를 반복한다

**④ [확인]** 관찰을 마치고 앱을 종료시킨다.

```bash
# 종료 요청(SIGTERM)을 보낸다
pkill -TERM -x agent-leak-app
```

## 6단계. 결과 비교

**[확인]** 저장한 기록에서 핵심만 모아 본다.

```bash
# 종료 원인을 알려 주는 줄을 찾는다
#   grep -E 여러 단어 중 하나라도 있으면   -H 파일 이름도 표시   A|B 는 A 또는 B
grep -HE "SELF-TERMINATED|WATCHDOG|BLOCKED|RECOVERED" /evidence/my_*/app.log

# 관제 기록의 마지막 두 줄을 파일별로 본다. -n 2 는 줄 수
tail -n 2 /evidence/my_*/monitor.log
```

| 테스트 | 바꾼 변수 | Before | After(5단계) |
|---|---|---|---|
| OOM | `MEMORY_LIMIT` 256 → 512 | 약 33초에 강제 종료(137) | 계속 실행 |
| CPU | `CPU_MAX_OCCUPY` 100 → 50 | 27~37초에 Watchdog 종료(143) | 계속 실행 |
| Deadlock | `MULTI_THREAD_ENABLE` true → false | 약 7초에 멈춤 | 계속 실행 |

왜 이런 결과가 나오는지는 [2부. 분석 리포트](#2부-분석-리포트)에 있다.

## 7단계. 정리

세 터미널에서 `exit`를 입력해 컨테이너에서 나온 뒤, Mac의 터미널에서 실행한다.

```bash
# 저장된 기록을 확인한다. 컨테이너를 지워도 Mac 에 남는다
ls evidence/my_oom evidence/my_cpu evidence/my_deadlock evidence/my_healthy

# 컨테이너를 삭제한다
docker-compose down
```

## 잘 안 될 때

| 증상 | 원인과 해결 |
|---|---|
| 앱이 `Checking Port Availability`에서 실패 | 이전 앱이 남아 있다. [확인]에서 `pkill -TERM -x agent-leak-app`을 실행하고 다시 한다 |
| 관제에 `did not start within 120s` | 앱을 실행하기 전에 대기 시간이 끝났다. 관제부터 다시 켠다 |
| `LOG_IDLE`이 처음부터 큰 값이다 | 이전 앱 로그가 남아 있다. [앱] 블록의 `rm -f` 줄까지 함께 붙여 넣는다 |
| 테스트를 다시 하고 싶다 | 해당 단계의 ①부터 다시 한다. 같은 폴더의 이전 기록은 덮어쓴다 |

---

# 2부. 분석 리포트

기준 조건에서 **변수 하나만** 바꿔 비교했다. 기준은 `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`이다.

| 장애 | 바꾼 변수 | Before 생존 시간 | After 생존 시간(기준 조건) | 대표 실행 PID | GitHub Issue |
|---|---|---|---|---|---|
| [OOM](#리포트-1-oom) | `MEMORY_LIMIT` 256 → 512 | 32.7 / 32.5 / 32.7초, 강제 종료(137) | 600초 이상 | 13176 | [#1](https://github.com/aha645/B4-2/issues/1) |
| [CPU 과점유](#리포트-2-cpu-과점유) | `CPU_MAX_OCCUPY` 100 → 50 | 33.6 / 36.6 / 36.7초, Watchdog 종료(143) | 600초 이상 | 17768 | [#2](https://github.com/aha645/B4-2/issues/2) |
| [Deadlock](#리포트-3-deadlock) | `MULTI_THREAD_ENABLE` true → false | 약 7초에 멈춤(3회 모두), 프로세스는 남음 | 600초 이상 로그 계속 기록 | 20596 | [#3](https://github.com/aha645/B4-2/issues/3) |

After의 600초는 관찰을 마친 시간이다. 앱이 끝난 것이 아니라 관찰 후 직접 종료시켰다.

아래 수치는 조건마다 최대 3회 반복하고 정상 조건을 600초 관찰한 본 실험의 결과다.

---

# 리포트 1. OOM

> GitHub Issue: [#1](https://github.com/aha645/B4-2/issues/1)

**[Bug] OOM - 메모리가 해제되지 않고 쌓여 약 33초 만에 MemoryGuard가 프로세스를 강제 종료**

## 1. Description (현상 설명)

`MEMORY_LIMIT=256`으로 실행하면 메모리가 3초마다 25MB씩 늘다가, 약 33초에 `SELF-TERMINATED` 메시지와 함께 프로세스가 사라진다.
사용자의 조작 없이 매번 발생하며, 3회의 생존 시간은 32.7초, 32.5초, 32.7초로 거의 같았다.

## 2. Evidence & Logs (증거 자료)

**재현 방법:** [2단계](#2단계-oom-테스트)를 따라 한다. 조건은 `MEMORY_LIMIT=256`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`이다.

**관제 기록** ([monitor.log](evidence/oom_256_run1/monitor.log) 발췌) – PID 13176의 메모리만 늘고 CPU는 0~2%에 머문다.

```text
[18:28:08] PID:13176 CPU:0.0% MEM:0.26% RSS:42.6MB   STATE:S
[18:28:16] PID:13176 CPU:0.0% MEM:0.56% RSS:90.4MB   STATE:S
[18:28:24] PID:13176 CPU:0.5% MEM:1.03% RSS:165.4MB  STATE:S
[18:28:32] PID:13176 CPU:0.5% MEM:1.43% RSS:229.7MB  STATE:R
[18:28:38] PID:13176 CPU:0.0% MEM:1.65% RSS:265.5MB  STATE:S
[18:28:40] PID:13176 NOT RUNNING
```

**종료 직전과 직후의 앱 로그** ([app.log](evidence/oom_256_run1/app.log))

```text
18:28:35,616 [INFO] [MemoryWorker] Current Heap: 250MB
18:28:38,668 [INFO] [MemoryWorker] Current Heap: 275MB
18:28:38,668 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
18:28:38,668 [CRITICAL] [MemoryGuard] Self-terminating process 13176 to prevent system instability.
>>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<
Killed
```

종료 코드는 **137**(128 + 9)로, SIGKILL로 종료됐다는 뜻이다. 앱 로그의 `Self-terminating process 13176`과 관제의 `PID:13176 NOT RUNNING`이 같은 프로세스를 가리킨다.

| 시각 | PID 13176의 상태 | 출처 |
|---|---|---|
| 18:28:08 | RSS 42.6MB, 관제 시작 | monitor.log |
| 18:28:38.668 | Heap 275MB ≥ 256MB, MemoryGuard 종료 선언 | app.log |
| 18:28:40 | `NOT RUNNING`, 종료 코드 137 | monitor.log, result.txt |

## 3. Root Cause Analysis (원인 분석)

**메모리 누수로 판단한 근거**
- 로그의 Heap이 25, 50, … 275MB로 한 번도 줄지 않고 일정하게 늘었다(약 8MB/초).
- 관제의 RSS도 함께 늘었다. 숫자만 예약된 것이 아니라 물리 메모리를 실제로 차지했다.
- 따라서 할당한 데이터를 어딘가에서 계속 참조해 해제되지 않는 누수로 추론했다. 소스 코드로 확인한 것은 아니다.

**종료시킨 주체는 커널이 아니라 앱 자신이다**
- 종료 직전 시스템 메모리 사용률은 1.65%, 컨테이너 상한은 1GB로 여유가 있었다. 커널의 OOM Killer가 나설 상황이 아니다.
- 한도를 확인하고 종료를 알린 로그의 주체가 `MemoryGuard`이며, 한도를 100으로 낮추면 종료도 100MB에서 일어난다.
- 한도가 256MB인데 275MB에서 종료된 이유는 25MB 단위로 할당한 직후에 검사하기 때문이다(250은 통과, 275는 초과).

**관련 OS 동작 원리**
- 프로세스의 메모리는 코드, 데이터, 힙, 스택으로 나뉜다. 실행 중 만든 데이터는 힙에 쌓이며, 참조가 남아 있으면 가비지 컬렉터도 회수하지 못한다.
- 누수를 방치하면 다른 프로세스가 쓸 메모리가 줄고, 커널이 파일 캐시를 비우고 스왑을 쓰면서 시스템 전체가 느려진다. 그래도 부족하면 커널의 OOM Killer가 프로세스를 골라 죽이는데, 그 대상이 누수와 무관한 프로세스일 수도 있다.
- MemoryGuard는 그 전에 문제의 프로세스만 끝내 피해를 막는 장치다. SIGKILL은 프로세스가 가로챌 수 없어 확실히 종료되지만, 저장이나 정리 작업도 하지 못한다.

## 4. Workaround & Verification (조치 및 검증)

**조치:** `MEMORY_LIMIT`을 256에서 512로 올렸다.

![메모리 추이](evidence/oom.svg)

| MEMORY_LIMIT | 생존 시간 | 관측한 최대 RSS | 결과 |
|---:|---:|---:|---|
| 100 | 11.4초 | 92.6MB | MemoryGuard 강제 종료(137) |
| **256 (Before)** | **32.7 / 32.5 / 32.7초** | 265.5 / 272.2 / 276.7MB | MemoryGuard 강제 종료(137) |
| 257 | 120초 이상(관찰 종료) | 268.1MB | 275MB마다 정리하며 계속 실행 |
| **512 (After)** | **600초 이상(관찰 종료)** | 516.1MB | 525MB마다 정리하며 계속 실행 |

RSS는 2초 간격 측정이라 종료 직전의 마지막 증가분이 빠질 수 있다.

**한도를 올려서 시간을 번 것만이 아니다.** 100에서 256으로 올렸을 때는 한도에 비례해 수명이 늘었을 뿐 결국 종료됐다.
반면 257부터는 한도에 닿아도 종료하지 않고 메모리를 비운다.

```text
18:18:46,378 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
18:18:46,390 [INFO] [System] Memory Cache Flushed. Process Stabilized.
```

600초 동안 이 정리가 약 66초 간격으로 9번 일어났다. 즉 이 앱은 설정이 권장값(`Recommend Over 256MB`)을 만족하는지에 따라 한도 도달 시의 동작 자체가 달라진다.

**근본 해결 제안**
- 쌓인 데이터를 한도 도달 전에 주기적으로 해제하거나, 최대 크기가 정해진 캐시(LRU 등)로 바꾼다.
- 권장값보다 낮은 `MEMORY_LIMIT`은 경고에 그치지 말고 부팅 단계에서 막는다.
- 한도의 80% 같은 지점에서 미리 경고해 종료 전에 대응할 시간을 확보한다.

---

# 리포트 2. CPU 과점유

> GitHub Issue: [#2](https://github.com/aha645/B4-2/issues/2)

**[Bug] CPU 과점유 - CpuWorker 부하가 50%를 넘어 Watchdog이 프로세스를 SIGTERM으로 종료**

## 1. Description (현상 설명)

`CPU_MAX_OCCUPY=100`으로 실행하면 CpuWorker의 부하가 5%에서 계속 오르다가 50%를 넘는 순간 `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)` 메시지와 함께 종료된다.
3회 모두 발생했고 생존 시간은 33.6초, 36.6초, 36.7초였다. 부하 증가 폭이 매번 달라 시간도 조금씩 다르다.

## 2. Evidence & Logs (증거 자료)

**재현 방법:** [3단계](#3단계-cpu-과점유-테스트)를 따라 한다. 조건은 `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=100`, `MULTI_THREAD_ENABLE=false`이다.

**대상 프로세스** – 관제가 처음부터 끝까지 같은 **PID 17768**을 기록했다([monitor.log](evidence/cpu_100_run1/monitor.log)). 종료는 Watchdog 로그 1초 뒤 관제에서 확인된다.

```text
[2026-12-12 18:32:03] PROCESS:agent-leak-app PID:17768 CPU:0.5% SYS_CPU:2.0% MEM:0.11% RSS:17.9MB THR:1 STATE:S
[2026-12-12 18:32:31] PROCESS:agent-leak-app PID:17768 CPU:2.5% SYS_CPU:4.0% MEM:0.11% RSS:17.9MB THR:1 STATE:S
[2026-12-12 18:32:33] PROCESS:agent-leak-app PID:17768 CPU:0.0% SYS_CPU:2.1% MEM:0.11% RSS:17.9MB THR:1 STATE:S
[2026-12-12 18:32:35] PROCESS:agent-leak-app PID:17768 NOT RUNNING
```

**종료 로그** ([app.log](evidence/cpu_100_run1/app.log)) – 위 PID 17768이 남긴 마지막 줄들이다.

```text
18:32:28,115 [INFO] [CpuWorker] Current Load: 45.06%
18:32:31,223 [INFO] [CpuWorker] Current Load: 46.14%
18:32:34,340 [INFO] [CpuWorker] Current Load: 53.11%
18:32:34,441 [CRITICAL] [CpuWorker] CPU Threshold Violated! (53.11%).
>>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<
Terminated
```

종료 코드는 **143**(128 + 15)으로, SIGTERM으로 종료됐다는 뜻이다.

| 시각 | PID 17768의 상태 | 출처 |
|---|---|---|
| 18:32:34.340 | Current Load 53.11%, 임계치 50% 초과 | app.log |
| 18:32:34.441 | `CPU Threshold Violated` → `WATCHDOG … (SIGTERM)` | app.log |
| 18:32:35 | `PID:17768 NOT RUNNING`, 종료 코드 143 | monitor.log, result.txt |

**일반적인 관제로는 급상승이 거의 보이지 않았다.** 로그는 50%를 말하는데 `monitor.sh`(2초 평균)는 최대 2.5%, `top`(1초 평균)은 최대 5.0%였다([top.log](evidence/cpu_100_run1/top.log)).

```text
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
  17768 agent     30  10   23724  18344   9748 S   5.0   0.1   0:00.24 agent-l+
```

그래서 측정 간격을 0.1초로 줄여 다시 쟀다([burst.log](evidence/cpu_burst_100/burst.log)). 앱은 **약 3.1초마다 0.1초 동안만** CPU를 쓰고 나머지는 쉬고 있었고, 그 순간의 실측값은 로그와 일치했다. 

`top -d 0.1`로도 급상승을 볼 수 있지만 값은 더 거칠다. CPU 시간을 0.01초 단위로 세므로 약 10% 단위로 나오고, 0.1초짜리 급상승이 측정 구간 두 개에 걸치면 값이 둘로 나뉜다. 2회 실행의 최댓값은 50.0%([1회차](evidence/manual_cpu_run1/top.log))와 30.0%([2회차](evidence/manual_cpu/top.log))였다. 2회차에서 로그가 40.30%일 때 `top`에는 18.2%와 20.0%가 이어서 찍혔고, 더하면 38.2%로 로그와 비슷하다.

| 앱 로그 시각 | 로그의 Current Load | 0.1초 실측 CPU |
|---|---:|---:|
| 18:44:19.9 | 11.53% | 11.6% |
| 18:44:23.0 | 11.97% | 12.0% |
| 18:44:29.2 | 28.61% | 28.3% (두 구간에 걸쳐 12.8 + 15.5) |
| 18:44:32.3 | 38.00% | 37.4% |
| 18:44:38.6 | 46.91% | 46.3% |
| 18:44:41.7 | **51.04%** | **51.1%** → 직후 Watchdog 종료 |

**시스템 전체의 부하가 아니다.** 같은 시간 `SYS_CPU`는 0.8~4.0%로 낮았다. 오른 것은 `agent-leak-app`뿐이다.

## 3. Root Cause Analysis (원인 분석)

**원인:** `CPU_MAX_OCCUPY`는 CpuWorker가 부하를 어디까지 올릴지 정하는 값이고, Watchdog의 기준은 이와 별개로 50%에 고정되어 있는 것으로 보인다.

| CPU_MAX_OCCUPY | 종료 시점의 부하 | 해석 |
|---:|---|---|
| 100 | 53.11 / 50.46 / 50.69% | 설정값 100에 한참 못 미쳤는데 종료 |
| 51 | 51% | 50을 1만 넘겨도 종료 |
| 50 | 50.00%에서 스스로 낮춤 | 초과하지 않아 종료되지 않음 |

상한을 50보다 크게 잡으면 부하가 스스로 멈추기 전에 Watchdog 기준을 먼저 넘는다. 앱도 부팅 때 `WARNING: Recommend Under 50%`로 알린다.

**오류가 아닌 보호 조치였다는 근거**
- 예외나 비정상 종료(segfault 등)의 흔적이 없고, `CPU Threshold Violated` 판정 → `WATCHDOG` 종료 안내 → SIGTERM 순서로 진행됐다.
- 종료 코드 143이 안내 문구의 SIGTERM과 일치한다.
- 4회(설정값 100과 51) 모두 50%를 넘긴 첫 측정에서만 발동했다.

**관련 OS 동작 원리**
- CPU 스케줄러는 실행할 프로세스들에 시간을 나눠 준다. 한 프로세스가 CPU를 계속 차지하면 다른 프로세스가 차례를 기다리는 시간(실행 큐 대기)이 길어져 시스템 전체의 응답이 느려진다.
- Watchdog은 기준을 넘긴 프로세스를 끝내 이를 예방한다. SIGTERM은 SIGKILL과 달리 프로세스가 받아서 정리할 기회가 있는 신호다.
- 이 앱은 `nice=10`으로 우선순위도 낮춰 두었다(`top`의 NI 열). CPU가 부족할 때 다른 프로세스에 양보한다.

## 4. Workaround & Verification (조치 및 검증)

**조치:** `CPU_MAX_OCCUPY`를 100에서 50으로 낮췄다.

![CPU 부하 추이](evidence/cpu.svg)

| | Before (100) | After (50) |
|---|---|---|
| 생존 시간 | 33.6 / 36.6 / 36.7초 | 600초 이상(관찰 종료) |
| 부하의 변화 | 50%를 넘을 때까지 상승 | 5~50% 사이를 반복 |
| 종료 | Watchdog SIGTERM(143) | 없음 |

After에서는 50%에 닿으면 스스로 부하를 낮춘다. 600초 동안 10번 반복했다.

```text
18:18:18,848 [INFO] [CpuWorker] Peak reached (50.00%). Starting cooldown...
18:18:53,118 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
```

> 참고: After에서는 MemoryWorker도 함께 돌아, 두 작업이 겹친 순간 프로세스 전체의 0.1초 실측이 73.4%까지 올랐지만 종료되지 않았다([burst.log](evidence/cpu_burst_50/burst.log)). Watchdog이 보는 값은 프로세스 전체가 아니라 CpuWorker의 부하로 추정된다.

**근본 해결 제안**
- 무거운 계산을 작게 나누고 사이에 쉬게 하거나, 작업량 제한(rate limit)을 둔다.
- `CPU_MAX_OCCUPY`가 Watchdog 기준을 넘지 못하게 부팅 단계에서 막는다.
- 1초 이상의 평균만 보는 관제는 짧은 급상승을 놓친다. 순간 최댓값도 수집한다.

---

# 리포트 3. Deadlock

> GitHub Issue: [#3](https://github.com/aha645/B4-2/issues/3)

**[Bug] Deadlock - 두 스레드가 서로의 락을 기다려 프로세스가 살아 있는 채로 무응답**

## 1. Description (현상 설명)

`MULTI_THREAD_ENABLE=true`로 실행하면 앱 시작 약 7초 뒤 `Status: BLOCKED` 로그를 끝으로 모든 출력이 멈춘다.
PID는 그대로 있고 오류 메시지도 종료도 없다. 180초를 지켜봐도 풀리지 않았고, 3회 모두 같은 지점에서 멈췄다.

## 2. Evidence & Logs (증거 자료)

**재현 방법:** [4단계](#4단계-deadlock-테스트)를 따라 한다. 조건은 `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=true`이다.

**요약:** 멈춘 뒤 180초 동안 PID 20596은 살아 있었고, `CPU` 0.0%(관제 90회 모두), 10초간 모든 스레드의 `ctxt` 증가 0, RSS는 늘지 않고 17.9 → 10.8MB로 줄었다. 일을 하지 않고 기다리기만 한 것이다.

| 시각 | PID 20596의 상태 | 출처 |
|---|---|---|
| 18:34:21.395 | 앱 시작(`Agent listening at port 15034`) | app.log |
| 18:34:28.433 | Thread-1이 `Shared_Memory_A`, Thread-2가 `Socket_Pool_B`를 잡음 | app.log |
| 18:34:30.444 | 두 스레드가 서로의 락을 기다림(`Status: BLOCKED`). 이후 로그 없음 | app.log |
| 18:35:01 | `LOG_IDLE:31s`, `CPU:0.0%`, `THR:3` | monitor.log |
| 18:37:21 → 18:37:31 | 스레드 3개 모두 `futex_wait`, `ctxt` 값 변화 없음 | snapshot.txt |
| 18:37:31 | `LOG_IDLE:181s`, 관찰을 마치고 `kill -TERM` | monitor.log |
| 18:37:33 | `PID:20596 NOT RUNNING`, 종료 코드 143 | monitor.log, result.txt |

아래 시스템 도구 출력은 모두 [snapshot.txt](evidence/deadlock_run1/snapshot.txt)에 있다.

**① 프로세스는 살아 있다** (`ps -ef | grep agent-leak-app`)

```text
agent      20594   20593  0 18:34 pts/0    00:00:00 ./agent-leak-app
agent      20596   20594  0 18:34 pts/0    00:00:00 ./agent-leak-app
```

**② 로그는 171초째 멈췄다** – 마지막 기록 `18:34:30`, 확인 시각 `18:37:21`

**③ CPU를 전혀 쓰지 않는다** (`top -H`, 스레드별)

```text
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
  20596 agent     30  10  170164  11020   2392 S   0.0   0.1   0:00.04 agent-l+
  20745 agent     30  10  170164  11020   2392 S   0.0   0.1   0:00.00 agent-l+
  20746 agent     30  10  170164  11020   2392 S   0.0   0.1   0:00.00 agent-l+
```

**④ 10초 동안 어떤 스레드도 실행되지 않았다** (`ps -L`과 `/proc/PID/task/*/status`)

| 스레드(TID) | 잠든 위치(WCHAN) | 자발적 전환 18:37:21 → 18:37:31 | 비자발적 전환 |
|---|---|---|---|
| 20596 | `futex_wait` | 13 → 13 | 2 → 2 |
| 20745 | `futex_wait` | 3 → 3 | 2 → 2 |
| 20746 | `futex_wait` | 7 → 7 | 0 → 0 |

**⑤ 마지막 앱 로그** ([app.log](evidence/deadlock_run1/app.log))

```text
18:34:28,433 [Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
18:34:28,433 [Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
18:34:28,433 [AgentWorker] Waiting for worker threads to complete transactions...
18:34:30,443 [Worker-Thread-1] Need resource [Socket_Pool_B] to finish job.
18:34:30,444 [Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
18:34:30,444 [Worker-Thread-2] Need resource [Shared_Memory_A] to write logs.
18:34:30,444 [Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
```

**⑥ 스레드 스택 추적** ([stack.txt](evidence/deadlock_stack/stack.txt), `py-spy dump --native`)

①~⑤의 본 실험 뒤에 같은 조건으로 다시 재현해 스택을 받았다(2026-12-22, 그래서 PID가 17로 다르다). 앱 로그는 같은 4줄에서 멈췄다.

```text
Thread 17 (idle): "MainThread"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
    _wait_for_tstate_lock (threading.py:1116)
    join (threading.py:1096)
    trigger_deadlock (os_pbl.py:725)
Thread 18 (idle): "Worker-Thread-1"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
    thread_1_logic (os_pbl.py:693)
Thread 19 (idle): "Worker-Thread-2"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
    thread_2_logic (os_pbl.py:712)
```

- 두 워커가 모두 **락을 얻는 함수(`PyThread_acquire_lock_timed`) 안에서** 멈춰 있다. 로그의 `WAITING for … (Status: BLOCKED)`가 실제로 락 획득 대기라는 직접 증거다.
- 메인 스레드는 `join`, 즉 워커가 끝나기를 기다린다. 워커가 끝나지 않으므로 메인도 영원히 기다린다.
- 8초 간격의 두 번째 덤프에서도 세 스레드의 위치가 같았고, 모두 `ps -L`의 `futex_wait_queue`에 있었다.
- 스택은 실행 중인 프로세스의 메모리를 읽은 것이다. 바이너리를 수정하거나 디컴파일하지 않았다. 커널 스택(`/proc/PID/task/*/stack`)은 컨테이너 안의 root로도 권한이 없어 읽지 못했다.

> 180초 동안 RSS는 17.9MB에서 10.8MB로 줄었다. 앱이 동작한 것이 아니다. `top`의 SHR(파일에서 읽어 온 공유 메모리)이 줄어든 만큼 RES도 줄었으므로, 쓰지 않는 페이지를 커널이 회수한 것으로 보인다.

## 3. Root Cause Analysis (원인 분석)

로그에서 각 스레드가 가진 것과 기다리는 것을 정리하면 원이 만들어진다.

```text
Worker-Thread-1 ──기다림──▶ Socket_Pool_B
      ▲                          │
   보유 중                     보유 중
      │                          ▼
Shared_Memory_A ◀──기다림── Worker-Thread-2
```

Thread-1이 끝나야 A가 풀리고, A가 풀려야 Thread-2가 끝나고, Thread-2가 끝나야 B가 풀리고, B가 풀려야 Thread-1이 끝난다. 누구도 먼저 끝날 수 없다.

스택 추적으로 보면 Thread-1은 `os_pbl.py:693`, Thread-2는 `os_pbl.py:712`에서 각각 상대가 가진 락을 얻으려다 멈췄다. 위 그림의 두 "기다림" 화살표가 이 두 줄이다.

**교착상태 4대 조건이 모두 성립한다**

| 조건 | 의미 | 근거 |
|---|---|---|
| 상호 배제 | 자원을 한 번에 하나만 쓴다 | `Strict resource locking is enabled`, 상대가 가진 락을 얻지 못함 |
| 점유 대기 | 가진 채로 다른 것을 기다린다 | `LOCK ACQUIRED … (Holding...)` 뒤 `WAITING for …` |
| 비선점 | 남의 자원을 빼앗을 수 없다 | 180초 동안 락이 회수되지 않음 |
| 순환 대기 | 기다림이 원을 이룬다 | T1 → B → T2 → A → T1 |

식사하는 철학자들 문제에서 모두가 왼쪽 포크를 든 채 오른쪽 포크를 기다리는 상황과 같다.

**단순히 쉬고 있는 상태와의 차이**
- `futex`는 리눅스에서 락을 기다릴 때 쓰는 기능이다. 세 스레드 모두 `futex_wait`에서 잠들어 있고, 깨워 줄 스레드가 없다. 메인 스레드는 로그의 `Waiting for worker threads`대로 두 워커가 끝나기를 기다리는 것으로 보인다.
- 정상 실행 때도 CPU는 대부분 0%에 가깝고 상태도 `S`다. 하지만 워커는 시간이 되면 깨어나는 `do_select`에 있고 전환 횟수가 계속 늘었다([healthy/snapshot.txt](evidence/healthy/snapshot.txt): 646 → 655).
- 그래서 CPU 0%나 PID 유무만으로는 판단할 수 없고, 로그 정체와 전환 횟수를 함께 봐야 한다.

## 4. Workaround & Verification (조치 및 검증)

**조치:** 멈춘 프로세스를 `kill -TERM`으로 종료하고(종료 코드 143, 정상적으로 종료됨) `MULTI_THREAD_ENABLE`을 false로 바꿔 다시 실행했다.

![로그 정체 시간](evidence/deadlock.svg)

| | Before (true) | After (false) |
|---|---|---|
| 프로세스 | 살아 있음 | 살아 있음 |
| 마지막 로그 이후 시간 | 181초까지 계속 증가 | 최대 3초 |
| 10초간 컨텍스트 스위치 | 모든 스레드 0회 증가 | 워커 스레드에서 증가 |
| 작업 진행 | 약 7초 뒤 멈춤 | 600초 동안 계속 |
| 재현 | 3회 중 3회 | 0회 |

동시 실행을 끄면 두 락을 서로 엇갈려 잡는 일이 없어 순환 대기가 생기지 않는다. 대신 동시 처리 능력을 포기하는 임시 조치다.

**근본 해결 제안**
- 모든 스레드가 **같은 순서(A → B)로** 락을 잡게 한다. 순환 대기가 원천적으로 사라지는 가장 간단한 방법이다.
- 락에 제한 시간을 두고(`lock.acquire(timeout=5)`) 실패하면 가진 락을 놓고 재시도한다.
- 프로세스는 살아 있어 일반적인 생존 점검으로는 잡히지 않는다. 그래서 `monitor.sh`에 `LOG_IDLE`과 `ctxt`가 함께 10초 넘게 멈추면 알리는 `HANG` 경보를 넣었다([4.1 구현과 검증](#41-관제-개선-제안)). 경보가 울리면 스레드 상태를 `hang_snapshot.txt`에 자동으로 저장하고, 스택은 root 권한으로 `py-spy`를 직접 실행해 얻는다.

---

# 보너스. 스케줄링 알고리즘 추론

**[Analysis] 로그 패턴 분석을 통한 스케줄링 알고리즘 추론: Round-Robin**

## 1. 관찰 개요

기준 조건에서는 시작 직후 `Scheduler`가 Thread-A, B, C를 번갈아 실행한다. 이 로그의 시각과 진행률로 실행 순서와 교체 주기를 분석했다([app.log](evidence/healthy/app.log)).

## 2. 증거 자료

```text
18:17:44,477 [Thread-A] Task Started. Calculating... (20%)
18:17:44,528 [Thread-A] Calculating... (40%)
18:17:44,579 [Thread-A] Preempted. Progress saved at (40%)
18:17:44,630 [Thread-B] Task Started. Calculating... (20%)     <-- A 가 끝나지 않았는데 B 시작
18:17:44,681 [Thread-B] Calculating... (40%)
18:17:44,732 [Thread-B] Preempted. Progress saved at (40%)
18:17:44,783 [Thread-C] Task Started. Calculating... (20%)
  ...
18:17:44,936 [Thread-A] Resumed. Calculating... (60%)          <-- 한 바퀴 돌아 A 가 이어서 실행
```

| 바퀴 | A | B | C | 다음 작업이 시작되기까지 |
|---|---|---|---|---|
| 1 | 0 → 40% | 0 → 40% | 0 → 40% | 153ms |
| 2 | 40 → 80% | 40 → 80% | 40 → 80% | 153ms |
| 3 | 80 → 100% | 80 → 100% | 80 → 100% | 51ms(남은 작업이 한 단계뿐) |

## 3. 패턴 분석 및 결론

- **FCFS가 아니다.** FCFS라면 A가 100%가 된 뒤 B가 시작해야 하는데, A는 40%에서 중단됐다.
- **Priority로 볼 근거가 없다.** 특정 작업이 먼저 끝나거나 자주 실행되지 않고 항상 A → B → C 순서로 같은 양을 받았다.
- **Round-Robin과 일치한다.** 작업마다 같은 할당량(2단계, 로그 간격으로 약 100ms)을 쓰면 중단(`Preempted`)되고 진행률을 저장한 뒤 대기열 뒤로 간다. 할당량보다 일찍 끝나면 바로 다음 작업으로 넘어간다.

이는 앱 내부 `Scheduler`의 방식이다. 리눅스 커널의 스케줄러가 Round-Robin이라는 뜻은 아니다.

## 4. 장단점과 적합한 서비스

| | Round-Robin | FCFS | Priority |
|---|---|---|---|
| 장점 | 공평하고 첫 응답이 빠르다. 굶는 작업이 없다 | 단순하고 교체 비용이 거의 없다 | 급한 작업을 먼저 처리한다 |
| 단점 | 교체 비용이 든다. 긴 작업의 완료가 늦어진다 | 긴 작업 하나가 뒤를 모두 막는다 | 낮은 순위가 계속 밀릴 수 있다(기아) |
| 적합한 곳 | 웹 서버, 대화형 시스템 | 배치 처리, 순서가 중요한 작업 | 실시간 제어, 긴급 알림 |

- 할당량이 너무 짧으면 교체 비용이 커지고, 너무 길면 FCFS와 같아진다.
- 이 로그에서 A는 혼자였다면 4단계 간격(약 0.2초)이면 끝날 일을 0.9초에 끝냈다. 대신 C도 0.3초 만에 첫 작업을 시작했다. 전체 처리량보다 **응답성**을 택하는 방식이므로, 짧은 요청이 동시에 많이 들어오는 웹 서버에 맞고 처리량이 중요한 배치 서버에는 덜 맞는다.

---

# 3부. 핵심 질문과 답변

과제의 미션 목표 4가지와 이번에 쓴 관제 방법을 질문으로 바꾸고, 실험 결과로 답했다.

## 목표 1. 메모리 구조와 메모리 누수

**Q1. 프로세스의 메모리는 어떻게 나뉘고, 누수는 어디서 생기는가?**
코드(실행할 명령), 데이터(전역 변수), 힙(실행 중 만든 데이터), 스택(함수 호출과 지역 변수)으로 나뉜다.
스택은 함수가 끝나면 자동으로 정리되지만, 힙은 해제하거나 참조를 끊어야 비워진다. 그래서 누수는 주로 힙에서 생긴다. 이 앱도 `MEMORY_LIMIT=256`에서 로그의 `Current Heap`이 종료될 때까지 3초마다 25MB씩 늘기만 했다.

**Q2. 파이썬에는 가비지 컬렉터가 있는데 왜 누수가 생기는가?**
가비지 컬렉터는 아무도 참조하지 않는 데이터만 치운다. 다 쓴 데이터라도 전역 리스트나 캐시에 남아 있으면 쓰는 중으로 보고 남겨 둔다.

**Q3. VIRT와 RES(RSS) 중 무엇을 봐야 하는가?**
RSS다. VIRT는 예약한 주소 공간의 크기이고, RSS는 실제 RAM을 차지한 양이다. 데드락 실험의 앱은 VIRT가 약 166MB였지만 RSS는 11MB뿐이었다.

**Q4. 한 프로세스의 누수가 왜 시스템 전체의 문제인가?**
RAM은 모든 프로세스가 나눠 쓴다. 부족해지면 커널이 파일 캐시를 비우고 스왑을 써서 전체가 느려지고, 그래도 모자라면 OOM Killer가 프로세스를 죽인다. 이때 누수와 무관한 프로세스가 희생될 수도 있다.

**Q5. MemoryGuard와 커널 OOM Killer는 어떻게 구분했는가?**
둘 다 SIGKILL(종료 코드 137)이라 종료 코드만으로는 구분할 수 없다. 앱이 `[MemoryGuard] Self-terminating` 로그를 남겼고, 당시 시스템 메모리 사용률이 1.65%에 불과해 커널이 나설 이유가 없었다는 점으로 구분했다.

**Q6. `MEMORY_LIMIT`을 올리면 해결된 것인가?**
아니다. 임시 조치다. 100에서 256으로 올렸을 때는 11초가 33초로 늘었을 뿐 결국 종료됐다. 257 이상에서 계속 산 것은 앱이 한도에서 메모리를 비우는 동작으로 바뀌었기 때문이다. 근본 해결은 쌓이는 데이터를 해제하도록 코드를 고치는 것이다.

## 목표 2. CPU 과점유와 시스템 지연

**Q7. 한 프로세스가 CPU를 많이 쓰면 왜 다른 프로그램이 느려지는가?**
코어 하나는 한순간에 스레드 하나만 실행한다. 스케줄러가 시간을 나눠 주는데, CPU를 계속 원하는 프로세스가 있으면 나머지는 줄을 서서 기다리는 시간이 길어진다. 실행할 일이 코어 수보다 많아지면 지연이 눈에 띈다.

**Q8. CPU 사용률 100%는 시스템 전체를 다 쓴다는 뜻인가?**
도구마다 다르다. `top`의 프로세스별 %CPU는 코어 1개가 100%라서, 코어가 6개인 서버라면 600%까지 가능하다. 그래서 `monitor.sh`는 `CPU`(코어 1개 기준)와 `SYS_CPU`(전체 기준)를 나눠 기록했다.

**Q9. Watchdog 종료가 오류가 아니라는 근거는 무엇인가?**
`CPU Threshold Violated` → `WATCHDOG … (SIGTERM)` → 종료 코드 143으로 로그와 종료 코드가 일치한다. 부하가 50%를 넘은 첫 측정에서만 발동했고, 50%로 제한하면 한 번도 발동하지 않았다.

**Q10. 로그는 50%인데 `top`은 왜 5%로 나왔는가?**
5%는 `top`의 1초 평균이고, `monitor.sh`는 2초 평균이라 더 낮은 2.5%였다. 이 앱은 약 3.1초마다 0.1초만 CPU를 쓰므로 평균에 묻힌다. 커널의 나노초 단위 CPU 시간으로 0.1초마다 재자 로그의 51.04%와 거의 같은 51.1%가 나왔다. 관제 수치는 측정 간격과 함께 해석해야 한다.

**Q11. `top -d 0.1`로 쟀는데도 50%가 보이지 않으면 실패인가?**
아니다. 0.1초짜리 급상승이 측정 구간 두 개에 걸치면 값이 둘로 나뉜다. 2회 실행의 최댓값이 50.0%와 30.0%로 달랐던 이유다. 연달아 나온 두 값을 더해 로그와 비교한다(18.2 + 20.0 = 38.2%, 로그는 40.30%). 종료 직전의 마지막 값은 다 기록되지 못할 수도 있다. 그래서 Watchdog 종료의 주된 근거는 앱 로그와 종료 코드로 삼았다.

**Q12. SIGTERM과 SIGKILL의 차이는 무엇인가?**
SIGTERM(15)은 종료 요청이라 프로세스가 받아서 파일 저장 같은 정리를 할 수 있다. SIGKILL(9)은 커널이 즉시 끝내며 막을 수 없다. 그래서 먼저 SIGTERM을 보내고, 듣지 않을 때만 SIGKILL을 쓴다.

## 목표 3. 교착상태

**Q13. 교착상태란 무엇이고 언제 생기는가?**
둘 이상의 스레드가 서로가 가진 자원을 기다리며 영원히 멈춘 상태다. 상호 배제, 점유 대기, 비선점, 순환 대기가 **모두** 성립할 때 생기므로, 하나만 깨도 막을 수 있다.

**Q14. 프로세스가 멈췄다는 것을 어떻게 진단했는가?**
다음 순서로 좁혔다.

1. `monitor.sh`에서 `CPU:0.0%`가 이어지고 `LOG_IDLE`만 계속 늘어난다(180초 관찰에서 181초까지).
2. `ps -ef`에 PID가 있다. 종료된 것이 아니다.
3. `ps -L`에서 모든 스레드가 `futex_wait`, 즉 락을 기다리며 잠들어 있다.
4. `grep ctxt`를 10초 간격으로 두 번 실행해도 값이 같다. 그동안 한 번도 실행되지 않았다.
5. 앱 로그의 마지막 두 줄에서 두 스레드가 서로의 락을 기다린다(`WAITING … BLOCKED`).
6. `py-spy dump`에서 두 워커가 모두 `PyThread_acquire_lock_timed`(락 획득 대기)에 멈춰 있다.

경보 기능을 넣은 뒤에는 1·4단계의 판단(로그 정체 + 전환 횟수 고정)을 `monitor.sh`가 `ALERT:HANG`으로 자동으로 하고, 그 순간의 `ps -L`(3단계), `ctxt`, `top -H`를 `hang_snapshot.txt`에 저장한다. 사람은 스냅샷을 읽고 2·5·6단계로 원인을 확정한다.

**Q15. CPU 0%면 데드락인가?**
아니다. 할 일이 없어 쉬는 정상 프로세스도 0%다. 정상 실행의 워커는 `do_select`에서 잠들었다가 시간이 되면 깨어나 전환 횟수가 늘었지만(646 → 655), 데드락에서는 전혀 늘지 않았다.

**Q16. 무한 루프와는 어떻게 구분하는가?**
무한 루프는 CPU를 계속 써서 사용률이 높고 상태가 `R`(실행 중)이다. 데드락은 CPU 0%에 상태가 `S`(대기)다.

**Q17. `MULTI_THREAD_ENABLE=false`가 왜 효과가 있고, 근본 해결은 무엇인가?**
두 스레드가 락을 엇갈려 잡는 일이 없어져 순환 대기가 깨진다. 대신 동시 처리를 포기한다. 근본 해결은 모든 스레드가 같은 순서로 락을 잡게 하는 것이다.

## 목표 4. 증거 기반 리포트와 소통

**Q18. 장애가 났을 때 바로 재시작하면 안 되는 이유는 무엇인가?**
프로세스가 사라지면 스레드 상태, 메모리 사용량, 락 대기 같은 증거도 함께 사라진다. 특히 데드락은 오류 로그가 없어 멈춘 순간의 상태가 핵심 단서다. 서비스가 급하더라도 `ps -L`, `top -H`, 로그부터 저장하고 재시작한다. OOM과 CPU처럼 프로세스가 이미 사라지는 장애는 나중에 볼 수 없으므로 평소에 관제를 켜 두어야 한다.

**Q19. 육하원칙으로 쓰면 어떻게 되는가?** (OOM의 예)

| 항목 | 내용 |
|---|---|
| 누가 | `agent-leak-app`(PID 13176, 계정 `agent`) |
| 언제 | 2026-12-12 18:28:38, 실행 후 약 33초 |
| 어디서 | `agent-leak` 컨테이너(Ubuntu 22.04) |
| 무엇을 | 프로세스가 SIGKILL로 강제 종료됨 |
| 어떻게 | Heap이 3초마다 25MB씩 늘어 275MB에 도달하자 MemoryGuard가 종료 |
| 왜 | 할당한 메모리를 해제하지 않는 누수(추론), 한도 256MB |

**Q20. Before & After를 믿을 수 있게 하려면 무엇이 필요한가?**
한 번에 변수 하나만 바꿔야 한다. 둘을 함께 바꾸면 무엇이 효과를 냈는지 알 수 없다. 또 우연이 아님을 보이려고 Before는 3회씩 반복했고, 이와 별도로 [1부](#1부-순서대로-따라-하기)의 명령으로도 다시 재현했다. 누구나 같은 명령으로 확인할 수 있다.

**Q21. 사실과 추론은 어떻게 구분해 썼는가?**
"275MB에서 종료 로그가 찍혔다"는 관측한 사실이고, "해제되지 않는 참조가 있다"는 추론이다. 소스 코드를 보지 않았으므로 추론은 추론이라고 밝혔다. 읽는 동료가 어디까지 확인된 내용인지 알아야 다음 조사를 이어갈 수 있다.

## 관제 방법. monitor.sh와 테스트 순서

**Q22. `monitor.sh`만으로 세 장애를 모두 진단할 수 있는가?**
이상 징후를 찾고 경보까지 남기지만, 원인을 확정하지는 못한다. 앱을 실행하거나 조건을 바꾸지 않고, 실행 중인 앱을 관찰만 한다.

| 장애 | `monitor.sh`로 보이는 것 | 경보 | 함께 봐야 하는 것 |
|---|---|---|---|
| OOM | `RSS` 증가 후 `NOT RUNNING` | `MEM_GROWTH`, `MEM_HIGH`, `EXIT` | 앱 로그의 `MemoryGuard`, 종료 코드 137 |
| CPU | `LOAD`와 0.1초 최댓값 `CPU_MAX`의 상승 후 `NOT RUNNING`. 평균 `CPU`에는 급상승이 묻힌다 | `CPU_HIGH`, `EXIT` | 앱 로그의 `WATCHDOG`, 종료 코드 143 |
| Deadlock | `CPU:0.0%`, `LOG_IDLE` 증가 | `HANG`, 자동 저장된 `hang_snapshot.txt` | 앱 로그의 `BLOCKED`, `py-spy` 스택(root 권한 필요) |

**Q23. 왜 앱보다 관제를 먼저 실행하는가?**
OOM과 CPU는 약 30초 만에 끝나고, 끝난 뒤에는 `ps`나 `top`으로 볼 대상이 없다. 앱을 먼저 실행하면 터미널을 옮기는 동안 앞부분을 놓친다. 그래서 `monitor.sh`가 앱이 뜰 때까지 최대 120초 기다리게 했다.

**Q24. `monitor.sh`는 왜 프로세스가 2개가 될 때까지 기다리는가?**
앱은 실행 파일의 압축을 푸는 부모가 먼저 뜨고, 실제 작업을 하는 자식이 조금 뒤에 생긴다. 하나만 있을 때 고르면 일하지 않는 부모를 관찰하게 되어 메모리 증가가 보이지 않는다. 두 개가 된 뒤 나중에 생긴 것(`pgrep -n`)을 고른다.

**Q25. 앱 출력을 왜 `> app.log`가 아니라 `script` 명령으로 저장하는가?**
파일로 바로 보내면 출력이 버퍼에 모였다가 한꺼번에 기록된다. 강제 종료되면 버퍼의 내용이 사라져 가장 중요한 `SELF-TERMINATED`, `WATCHDOG` 문구가 빠진다. `script`는 가상 터미널을 붙여 주어 화면에 나오는 대로 바로 저장된다.

---

# 4부. 운영 개선과 회고

2부의 실험에서 드러난 관제의 빈틈, 장애의 심각도, 여러 장애가 겹칠 때의 순서, 그리고 이번 작업에서 다르게 했어야 할 점을 정리했다.

## 4.1 관제 개선 제안

**경보 기능을 넣기 전 관제의 한계(실측)**
- CPU: 앱은 약 3.1초마다 0.1초만 CPU를 쓴다. 2초 평균인 `monitor.sh`는 최대 2.5%만 보여 50% 급상승을 놓쳤다([리포트 2](#리포트-2-cpu-과점유)).
- OOM: RSS 증가는 보였지만 경보가 없어 종료 2초 전(265.5MB)에도 사람이 화면을 보고 있어야 알 수 있었다.
- Deadlock: `CPU:0.0%`와 `LOG_IDLE` 증가만 보인다. 정상적으로 쉬는 상태와 기록만으로는 구분되지 않아 사람이 `ps -L`, `ctxt`, 스택을 따로 확인했다.
- 공통: 종료되면 `NOT RUNNING`만 남고 종료 코드와 마지막 로그는 다른 터미널에서 찾아야 했다.

**개선 계획** (경보 기능을 넣기 전에 세운 것. 실제 구현과 다른 점은 표 아래에 적었다)

| 대상 | 탐지 향상 | 알림 조건 | 샘플링 |
|---|---|---|---|
| OOM | RSS의 증가율(MB/초)과 한도 대비 비율을 함께 계산 | **경고:** RSS ≥ 한도의 80%(256MB 한도면 205MB). **누수 의심:** 5회 연속 증가하고 증가율 > 1MB/초 | 2초 유지. 증가율이 약 8MB/초라 205MB 도달부터 종료까지 6~9초의 대응 시간이 남는다 |
| CPU | 내부에서 0.1초마다 재고, 2초마다 **평균과 최댓값**을 함께 출력. 앱 로그의 `Current Load`도 파싱 | **경고:** 구간 최댓값 또는 `Current Load` ≥ 45%(Watchdog 기준 50%의 90%). **주의:** 3회 연속 상승 | 0.1초(출력은 2초). `/proc/PID/stat` 한 줄을 읽는 비용이라 부담이 작다 |
| Deadlock | `LOG_IDLE`, 모든 스레드의 `ctxt` 변화, `wchan`을 함께 판정 | **경보:** `LOG_IDLE` ≥ 10초(정상 최대 3초의 3배 이상) **그리고** 10초간 모든 스레드의 `ctxt` 증가 0. 경보와 동시에 `ps -L`, `top -H`, `py-spy dump`를 자동 저장 | 2초 유지. 조건을 만족할 때만 추가 수집 |
| 종료 | 사라지는 순간 앱 로그의 마지막 20줄과 종료 코드를 같은 파일에 저장 | `NOT RUNNING` 즉시 알림 | - |

- 경보는 관제 기록에 `ALERT:`로 시작하는 줄로 남기고, 운영 환경에서는 메신저나 메일로 보낸다. 같은 경보는 한 번만 보내고 해소될 때 다시 알린다(알림 피로 방지).
- 기준값(80%, 45%, 10초)은 이번 실험의 수치에서 정한 출발점이다. 운영 데이터로 오탐과 미탐을 보며 조정해야 한다.

**계획과 실제 구현의 차이**

| 대상 | 계획 | 실제 구현 | 바꾼 이유 |
|---|---|---|---|
| CPU 측정 | `/proc/PID/stat`을 0.1초마다 읽기 | `/proc/PID/task/*/schedstat`을 0.1초마다 읽기 | `stat`은 0.01초 단위라 0.1초 구간에서는 약 10% 단위로 거칠다. `schedstat`은 나노초 단위다 |
| CPU 판정 | 최댓값 **또는** `Current Load` ≥ 45% | `LOAD`가 있으면 `LOAD`만, 없을 때만 `CPU_MAX`. 시작 후 5초는 판정하지 않음 | 처음 계획대로 하자 메모리 정리 순간과 앱 시작 직후에 오탐이 났다(아래 검증) |
| CPU 주의 | 3회 연속 상승 | 넣지 않음 | 판정이 복잡해지는 데 비해 이번 검증에서는 45% 경고만으로 종료 6.4초 전에 알렸다 |
| Deadlock 자동 저장 | `ps -L`, `top -H`, `py-spy dump` | `ps -L`, `ctxt`, `top -H`, 앱 로그 끝부분. 스택을 받는 명령은 파일 끝에 안내 | `py-spy`는 root 권한이 필요한데 관제는 `agent` 계정으로 돈다 |
| 종료 | 마지막 로그 20줄과 종료 코드 저장 | 마지막 로그 20줄만 저장 | 종료 코드는 앱을 실행한 셸만 알 수 있다 |

**구현과 검증**

위 차이를 반영해 [`monitor.sh`](bin/monitor.sh)에 넣었다. 기준값은 환경변수 `MEM_WARN_PCT`, `CPU_WARN`, `HANG_SEC`로 바꿀 수 있다.

| 경보 | 판정 방법 |
|---|---|
| `MEM_HIGH` | RSS ≥ 앱의 `MEMORY_LIMIT` × 80%. 한도는 앱의 환경변수(`/proc/PID/environ`)에서 읽으므로 관제 터미널에서 따로 정하지 않아도 된다 |
| `MEM_GROWTH` | 최근 5회 측정 동안 RSS가 한 번도 줄지 않았고 초당 1MB 넘게 늘었다 |
| `CPU_HIGH` | 앱 로그의 `Current Load`(`LOAD`) ≥ 45%. `LOAD`가 없을 때만 `CPU_MAX`(간격 안을 0.1초씩 나눠 잰 값 중 최댓값, `/proc/PID/task/*/schedstat`의 나노초 단위 실행 시간)로 판정한다. 관제 시작 후 5초(`WARMUP_SEC`)는 판정하지 않는다 |
| `HANG` | `LOG_IDLE` ≥ 10초 **그리고** 10초 동안 모든 스레드의 문맥 전환(`ctxt`) 합이 그대로. 켜지는 순간 `ps -L`, `ctxt`, `top -H`, 앱 로그 끝부분을 `hang_snapshot.txt`에 저장 |
| `EXIT` | 프로세스가 사라지면 앱 로그의 마지막 줄을 경보에 붙이고, 마지막 20줄을 `exit_last_log.txt`에 저장 |

2026-12-22에 네 조건을 동시에 각각의 컨테이너에서 실행해 확인했다(아래는 CPU 오탐을 줄인 뒤의 최종 실행)([alert_oom](evidence/alert_oom), [alert_cpu](evidence/alert_cpu), [alert_deadlock](evidence/alert_deadlock), [alert_healthy](evidence/alert_healthy)). 각 1회다.

| 조건 | 경보(시각) | 장애 시각 | 의미 |
|---|---|---|---|
| OOM (256 / 50 / false) | `MEM_GROWTH` 11:31:25, `MEM_HIGH` 11:31:40 (RSS 213.9MB) | MemoryGuard 종료 11:31:47.4 | 종료 **22초 전**에 누수 의심, **7.4초 전**에 한도 경고 |
| CPU (512 / 100 / false) | `CPU_HIGH` 11:31:41 (`LOAD` 45.51%) | Watchdog 종료 11:31:47.4 | 종료 **6.4초 전**에 경고 |
| Deadlock (512 / 50 / true) | `HANG` 11:31:36, 스냅샷 자동 저장 | `BLOCKED` 11:31:24.6 | 멈추고 **11.4초 뒤** 경보. 스냅샷에 3개 스레드 모두 `futex_wait_queue` |
| 정상 (512 / 50 / false) | `HANG` 없음. `CPU_HIGH`는 `LOAD`가 45%를 넘은 두 번(쿨다운 직전)만 켜졌다 풀렸다. `MEM_HIGH`·`MEM_GROWTH`는 정리 주기마다 켜졌다 풀렸다 | 장애 없음(약 2분 관찰 후 직접 종료) | Deadlock 오탐 없음. 메모리 정리 순간(11:32:18)에는 `CPU_HIGH`가 켜지지 않았다 |

**검증에서 드러난 한계**
- CPU는 부하가 3.1초마다 몇 %씩 오르므로, 45%를 넘은 다음 측정에서 바로 50%를 넘으면 경고 시간이 한 단계(약 3초)뿐일 수 있다. 더 일찍 알리려면 기준을 낮추거나 "3회 연속 상승" 주의를 추가해야 한다.
- 처음에는 `CPU_MAX`와 `LOAD` 중 하나라도 45%를 넘으면 경보했다. 그러자 정상 조건의 메모리 정리 순간(프로세스 전체 `CPU_MAX` 66.7%)과 앱 시작 직후(51.3%)에도 경보가 켜졌다. Watchdog은 CpuWorker의 부하만 보므로 둘 다 실제 위험이 아니었다. 그래서 `LOAD`를 우선하고 시작 후 5초는 판정하지 않게 바꿨다.
- 반대로 CpuWorker가 없는 상태에서 다른 작업이 CPU를 오래 쓰면, `LOAD`가 남아 있는 한 `CPU_HIGH`로는 잡지 못한다. 그런 경우는 평균값 `CPU`를 함께 본다.
- 0.1초 측정 때문에 관제 자체가 초당 약 40번 명령을 실행한다. 이 값은 `SYS_CPU`에 포함된다.
- 종료 코드는 앱을 실행한 셸만 알 수 있다. `ALERT:EXIT`에는 앱 로그의 마지막 줄만 붙이고, 종료 코드는 앱 터미널의 `exit_code=`로 확인한다.
- 스택(`py-spy`)은 root 권한이 필요해 자동 저장에 넣지 못했다. `hang_snapshot.txt` 끝에 받는 명령을 적어 둔다.

## 4.2 심각도 기준과 예방책

### 심각도 기준

| 기준 | 질문 |
|---|---|
| 서비스 영향 | 기능이 멈추는가, 얼마나 오래 멈추는가 |
| 탐지 | 프로세스 생존 점검(PID 존재)만으로 잡히는가 |
| 복구 | 재시작하면 회복되는가, 사람이 개입해야 하는가 |
| 데이터 | 종료될 때 정리(저장)할 기회가 있는가 |

- **S1 치명:** 서비스가 멈추고, 자동 탐지가 안 되거나 데이터 손실이 있다.
- **S2 높음:** 서비스가 멈추지만 바로 탐지되고 정리할 기회가 있다.
- **S3 보통:** 성능만 떨어진다.

### 세 장애에 적용

| 장애 | 서비스 영향 | 탐지 | 복구 | 데이터 | 등급 |
|---|---|---|---|---|---|
| **Deadlock** | 약 7초 뒤 무기한 무응답(181초까지 관찰) | **안 됨.** PID가 남아 생존 점검을 통과한다 | 사람이 종료시켜야 한다 | 처리 중이던 작업이 끝나지 않는다 | **S1 (가장 치명)** |
| **OOM** | 약 33초마다 중단 | 즉시(`NOT RUNNING`) | 재시작해도 같은 시간에 재발(3회 중 3회) | SIGKILL이라 정리할 기회가 없다 | **S1** |
| **CPU 과점유** | 약 35초마다 중단 | 즉시 | 재시작해도 재발 | SIGTERM이라 정리할 기회가 있다 | **S2** |

Deadlock을 가장 치명적으로 본 이유는 **"멈췄다는 사실 자체를 모른다"** 는 점이다. OOM과 CPU는 프로세스가 사라져 누구나 알아차리지만, Deadlock은 감시 도구에 정상처럼 보인 채 서비스가 무기한 멈춘다.

### 예방책

| 장애 | 배포 전(설정 검사) | 코드 | 운영(관제) |
|---|---|---|---|
| OOM | `MEMORY_LIMIT` < 256이면 부팅을 거부 | 최대 크기가 정해진 캐시(LRU), 주기적 해제 | RSS 80% 경고, 증가율 감시 |
| CPU | `CPU_MAX_OCCUPY` > 50이면 부팅을 거부 | 무거운 계산을 나누고 사이에 쉬기, 작업량 제한 | `CPU_HIGH`: 앱 로그의 `Current Load`(없으면 0.1초 최댓값 `CPU_MAX`) 45% 이상, 시작 직후 5초 제외 |
| Deadlock | `MULTI_THREAD_ENABLE=true` 배포 전 락 순서 검토를 필수로 | 모든 스레드가 같은 순서(A → B)로 락 획득, 획득에 제한 시간 | `HANG`: `LOG_IDLE` + `ctxt` 10초 정체, 경보 시 스레드 상태(`ps -L`, `ctxt`, `top -H`) 자동 저장, 스택은 `py-spy`로 직접 |

## 4.3 동시 장애의 우선순위와 대응 순서

**실험: 나쁜 조건을 함께 주면 무엇이 일어나는가** (각 1회, [combined](evidence/combined), [combined_cpu_dl](evidence/combined_cpu_dl))

| 조건(MEM / CPU / THREAD) | 실제로 일어난 일 | 생존 시간 | 종료 코드 |
|---|---|---:|---:|
| 256 / 100 / true | MemoryWorker만 실행. CpuWorker, Worker-Thread 로그 0줄 | 32.4초 | 137 |
| 512 / 100 / true | CpuWorker만 실행. Worker-Thread 로그 0줄 | 39.5초 | 143 |
| 512 / 50 / true | Deadlock([리포트 3](#리포트-3-deadlock)) | 약 7초에 멈춤 | - |

이 앱은 한 번에 장애 하나만 드러낸다. **OOM이 CPU를, CPU가 Deadlock을 가린다.** 따라서 하나를 고치면 다음 장애가 나타날 수 있고, 하나를 고칠 때마다 다시 재현해 봐야 한다.

**대응 순서**

| 순서 | 할 일 | 근거 |
|---|---|---|
| 1 | **증거 보존.** 살아 있는 Deadlock 프로세스의 `ps -L`, `ctxt`, `py-spy dump`를 먼저 저장하고, 앱 로그를 복사한다 | 스택은 프로세스가 살아 있을 때만 얻을 수 있다. 앱 로그는 다음 실행의 `rm -f`로 지워진다. 저장에 10초면 충분하다 |
| 2 | **확산 차단.** 메모리를 먼저 본다 | 메모리는 모든 프로세스가 함께 쓰는 자원이다. 이 앱은 MemoryGuard가 막지만, 그렇지 않으면 커널 OOM Killer가 무관한 프로세스를 죽일 수 있다. CPU는 `nice=10`이라 다른 프로세스에 양보한다 |
| 3 | **서비스 복구.** 세 설정을 모두 기준값(512 / 50 / false)으로 바꿔 재시작한다 | 복구는 한 번에 한다. 이 조건에서 600초 이상 생존을 확인했다 |
| 4 | **원인 확인.** 변수를 하나씩 되돌려 재현한다(OOM → CPU → Deadlock) | 원인 확인은 하나씩 한다. 앱이 이 순서로 장애를 가리므로 앞의 것부터 확인해야 뒤의 것이 보인다 |
| 5 | **근본 수정.** 심각도 순으로 고친다: Deadlock(S1) → OOM(S1) → CPU(S2) | [4.2](#42-심각도-기준과-예방책)의 기준. 임시 조치(설정값)는 이미 3에서 적용했으므로 고치는 순서는 피해의 크기를 따른다 |

## 4.4 회고

**잘된 점**
- 기준 조건에서 변수 하나만 바꾸고, Before를 3회씩 반복해 결과가 우연이 아님을 보였다.
- 원본 기록을 모두 `evidence/`에 남겨 본문의 수치를 누구나 다시 확인할 수 있다.
- 관찰한 사실과 추론을 나눠 적었다.

**다르게 할 점** (이번에 실제로 겪은 것)

| 겪은 문제 | 결과 | 다음에는 |
|---|---|---|
| 앱 출력을 파이프로 저장했다 | 강제 종료 시 버퍼가 사라져 `SELF-TERMINATED`, `WATCHDOG` 문구가 빠졌다 | 첫 실험에서 "종료 문구가 기록되는지"부터 확인한다. 처음부터 `script`로 저장한다 |
| 2초 평균만 봤다 | 로그는 50%인데 관제는 2.5%여서, 측정 방법을 바꿔 다시 쟀다 | 현상의 주기(약 3.1초)와 길이(0.1초)를 먼저 확인하고, 측정 간격을 그보다 짧게 잡는다. 평균과 최댓값을 함께 수집한다 |
| 관제를 앱보다 늦게 켰다 | OOM·CPU는 30초 만에 끝나 앞부분을 놓쳤다 | 관제가 앱을 기다리게 했다(`monitor.sh`의 대기 기능). 관제를 먼저 켜는 것을 절차에 넣었다 |
| Deadlock 본 실험에서 스택을 받지 않았다 | 열흘 뒤 다시 재현해 받았고, 그래서 PID가 본 실험과 다르다 | 멈춘 프로세스를 만나면 **종료하기 전에 스택부터** 저장하는 것을 체크리스트 첫 줄에 둔다 |
| 반복 실험 스크립트를 지우고 수동 절차만 남겼다 | 본문 수치를 만든 스크립트가 이전 커밋에만 있고, 수동 실행에는 `result.txt`(생존 시간, 종료 코드)가 없다 | 수집 스크립트를 저장소에 남기고, 수동 절차와 같은 명령을 쓰게 한다 |

**자동화 보완안**
- `collect.sh <시나리오> <횟수>` 하나로 관제 시작 → 앱 실행 → 종료 코드·생존 시간을 `result.txt`에 기록 → 다음 회차를 반복한다.
- `monitor.sh`의 `HANG` 경보는 이미 `ps -L`, `ctxt`, `top -H`를 자동 저장한다([4.1](#41-관제-개선-제안)). 수집 스크립트는 여기에 root 권한의 `py-spy dump`와 종료까지 이어서 하게 한다. 사람이 타이밍을 맞출 필요가 없다.
- 끝나면 회차별 생존 시간과 종료 코드를 표로 출력해, 2부의 비교표를 손으로 옮기지 않게 한다.

**문서화 개선**
- 세 리포트는 같은 섹션 제목(Description, Evidence & Logs, Root Cause Analysis, Workaround & Verification)을 쓰지만, 증거의 순서와 모양은 리포트마다 조금씩 다르다. 다음에는 "PID → 관제 기록 → 앱 로그 → 종료 코드" 같은 틀을 Issue 템플릿으로 먼저 만들고 채운다.
- 문서가 길어졌다. 따라 하기, 리포트, 질문을 별도 파일로 나누면 필요한 부분만 찾기 쉽다.
- GitHub Issue 본문과 README의 리포트가 따로 관리되어 어긋날 수 있다. 한쪽을 원본으로 정하고 다른 쪽은 링크만 둔다.

---

# 부록

## 폴더 구조

```text
.
├── README.md             이 문서
├── Dockerfile            이미지를 만드는 방법
├── docker-compose.yml    컨테이너를 실행하는 설정
├── app/                  과제 제공 앱 agent-leak-app-x86
├── bin/monitor.sh        프로세스의 CPU, 메모리, 스레드, 로그 정체를 2초마다 기록하고, 이상 시 경보(ALERT)와 스냅샷 저장
├── evidence/             실험별 기록과 그래프(리포트 증거)
└── runs/                 EVIDENCE_DIR 로 빈 폴더에서 시작할 때의 기록(git 제외, 직접 만든 경우만 있음)
```

`monitor.sh`와 설정 파일에는 줄 단위 설명을 주석으로 달았다.

## 앱 실행 조건 충족

| 요구 조건 | 구성 | 직접 확인(컨테이너 안) | 기대 결과 | 부트 로그 |
|---|---|---|---|---|
| root가 아닌 계정 | `agent`(uid 1000) | `id` | `uid=1000(agent)` | `[1/6] Checking User Account [OK]` |
| 환경변수 | `Dockerfile`의 `ENV`, 나머지 3개는 실행할 때 `export` | `env \| grep ^AGENT_` | `AGENT_HOME`, `AGENT_KEY_PATH`, `AGENT_LOG_DIR`, `AGENT_PORT=15034`, `AGENT_UPLOAD_DIR` 5개 | `[2/6] Verifying Environment Variables [OK]` |
| `secret.key` | `$AGENT_HOME/api_keys/secret.key` | `ls -l $AGENT_KEY_PATH/secret.key` | `-rw------- 1 agent agent` | `[3/6] Checking Required Files [OK]` |
| 15034 포트 | 컨테이너 안에서만 사용 | `ss -ltn \| grep 15034` | 앱 실행 전에는 출력 없음, 실행 중에는 `LISTEN … 0.0.0.0:15034` | `[4/6] Checking Port Availability [OK]` |
| 로그 폴더 쓰기 권한 | `/var/log/agent-app`(소유자 `agent`) | `test -w $AGENT_LOG_DIR && echo writable` | `writable` | `[5/6] Verifying Log Permission [OK]` |
| 3개 제한값의 범위 | 실험별로 지정 | `grep "MEMORY_LIMIT=" /evidence/my_oom/app.log` | 부트 로그의 `MEMORY_LIMIT=256MB, CPU_MAX_OCCUPY=50%, MULTI_THREAD_ENABLE=False` | `[6/6] Verifying Mission Environment [OK]` |

장애를 일부러 일으키는 앱이므로 컨테이너에 메모리 1GB, CPU 2코어의 상한을 두고 포트는 호스트에 공개하지 않았다.
바이너리는 실행만 했으며 디컴파일이나 리버스 엔지니어링은 하지 않았다.

## 관제 기록 읽는 법

```text
[2026-12-22 11:31:40] PROCESS:agent-leak-app PID:29 CPU:0.9% SYS_CPU:4.2% MEM:0.33% RSS:213.9MB THR:1 STATE:S LOG_IDLE:2s DISK:1% CPU_MAX:17.9% LOAD:-%
[2026-12-22 11:31:40] ALERT:MEM_HIGH PID:29 RSS:213.9MB >= 80% of MEMORY_LIMIT 256MB
```

- `CPU`는 이 프로세스(코어 1개 = 100%), `SYS_CPU`는 시스템 전체(모든 코어 = 100%)의 사용률이다.
- `RSS`는 실제 RAM에 올라와 있는 양이고, `MEM`은 이를 시스템 메모리 16GB로 나눈 비율이다.
- `LOG_IDLE`은 앱이 마지막으로 로그를 남긴 뒤 지난 시간이다.
- `CPU_MAX`는 간격 안을 0.1초씩 나눠 잰 CPU 중 최댓값이고, `LOAD`는 앱 로그의 마지막 `Current Load`다(없으면 `-`).
- `ALERT:이름`은 경보가 켜진 순간, `RESOLVED:이름`은 풀린 순간에 한 번씩 나온다. 종류는 [4.1](#41-관제-개선-제안)에 있다.
- 2026-12-12의 기록(`healthy`, `oom_*`, `cpu_*`, `deadlock_*`, `manual_*`)은 경보 기능을 넣기 전의 `monitor.sh`로 남겨 `CPU_MAX`, `LOAD`, `ALERT` 줄이 없다.

## evidence/의 기록

| 폴더 | 내용 |
|---|---|
| `manual_*` | 1부의 순서대로 실행한 기록. 따라 할 때 만들어지는 `my_*`와 비교해 볼 수 있다 |
| `healthy`, `oom_*`, `cpu_*`, `deadlock_*` | 리포트 본문의 수치를 얻은 반복 실험 15회의 기록 |
| `deadlock_stack` | Deadlock 재현 후 `py-spy`로 받은 스레드 스택(2026-12-22) |
| `combined`, `combined_cpu_dl` | 나쁜 조건을 둘 이상 함께 준 실험([동시 장애](#43-동시-장애의-우선순위와-대응-순서)) |
| `alert_*` | 경보 기능을 넣은 `monitor.sh`로 네 조건을 실행한 기록. `hang_snapshot.txt`, `exit_last_log.txt`는 경보가 자동으로 저장한 파일(2026-12-22) |

반복 실험은 같은 명령을 묶은 자동화 스크립트로 수집했다. 지금은 `monitor.sh`만 남기고 정리했으며, 당시 스크립트는 [이전 커밋](https://github.com/aha645/B4-2/tree/c13c230/bin)에서 볼 수 있다.
그 기록에만 있는 파일은 `result.txt`(조건, 생존 시간, 종료 코드)와 `burst.log`(커널의 나노초 단위 CPU 시간으로 잰 0.1초 간격 사용률)이다. 그래프(SVG)도 이 기록으로 그렸다.

`manual_*`의 결과는 다음과 같다.

| 테스트 | 결과 | 기록 |
|---|---|---|
| OOM | 32.6초, 종료 코드 137 | [manual_oom](evidence/manual_oom) |
| CPU 과점유 | 30.3초, 36.5초(2회), 종료 코드 143 | [manual_cpu_run1](evidence/manual_cpu_run1), [manual_cpu](evidence/manual_cpu) |
| Deadlock | 스레드 3개 모두 `futex_wait`, 10초간 전환 0회 | [manual_deadlock](evidence/manual_deadlock) |
| 정상(After) | 153초 동안 생존, 메모리 정리 2회. 관찰 후 직접 종료 | [manual_healthy](evidence/manual_healthy) |

## 확인용 명령어 모음

컨테이너 안에서 실행한다.

| 명령어 | 설명 | 볼 것 |
|---|---|---|
| `ps -ef \| grep "[a]gent-leak-app"` | `-e` 모든 프로세스, `-f` 자세히. `[a]`로 쓰면 grep 자신은 결과에서 빠진다 | PID가 있으면 살아 있음 |
| `PID=$(pgrep -n -x agent-leak-app)` | 이름이 정확히 같은(`-x`) 프로세스 중 가장 나중에 시작된(`-n`) 것의 번호를 변수에 저장. 앱은 부모와 자식으로 뜨며 실제 작업은 자식이 한다 | 아래 명령에 `$PID`로 사용 |
| `ps -L -o tid,stat,time,wchan:20 -p $PID` | `-L` 스레드마다 한 줄, `-o` 출력할 항목, `-p` 대상. `wchan`은 잠든 커널 함수 | `futex_wait`이면 락 대기 |
| `top -H -p $PID` | `-H` 스레드별 표시. `q`로 종료 | `%CPU`, `RES`, `TIME+`의 변화 |
| `grep VmRSS /proc/$PID/status` | 커널이 알려 주는 물리 메모리 사용량 | 반복 실행하며 증가 확인 |
| `grep ctxt /proc/$PID/task/*/status` | 스레드별로 CPU를 받았다 놓은 횟수 | 늘지 않으면 실행된 적 없음 |
| `docker exec -u root agent-leak bash -c 'py-spy dump --pid $(pgrep -n -x agent-leak-app) --native'` | Mac에서 실행. 스레드별 파이썬·C 함수 호출 스택 | `acquire_lock`에 멈춘 스레드 |
| `tail -f $AGENT_LOG_DIR/agent_app.log` | `-f` 새로 추가되는 줄을 계속 표시. `Ctrl+C`로 종료 | 로그가 멈췄는지 |
| `kill -TERM $PID` | 종료 요청(SIGTERM, 15번) | 듣지 않을 때만 `kill -KILL`(9번) |

---

# 한계

- 원인 분석은 로그와 시스템 도구의 관찰에 근거한 추론이다. 소스 코드로 확인하지 않았다.
- After는 600초까지만 관찰했으므로 그 이후의 안정성은 확인하지 않았다.
- 앱 출력을 파이프로 바로 받으면 `SELF-TERMINATED`, `WATCHDOG` 문구가 남지 않았다. 가상 터미널을 붙여 주는 `script` 명령으로 실행해 해결했다.
- `monitor.sh`는 2초마다 한 줄을 남기므로 종료 직전 최대 2초의 변화는 기록에 없을 수 있다. CPU 급상승은 0.1초 단위의 `CPU_MAX`로 보완했다([4.1](#41-관제-개선-제안)).
- 경보 기능은 조건마다 1회씩만 검증했다.
- Deadlock 스택은 본 실험이 아니라 2026-12-22의 재현에서 받았다. 동시 장애 실험은 조건마다 1회만 했다.
- `top -d 0.1`의 CPU 값은 측정 구간에 따라 나뉘어 찍히므로 실행할 때마다 최댓값이 다를 수 있다.
