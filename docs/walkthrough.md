# 따라 하기

[← README로 돌아가기](../README.md)

README의 [이슈 리포트 3건](../README.md#deliverables)에 실린 장애를 직접 재현하는 절차(0~7단계)와, 로그 패턴으로 앱의 스케줄링 알고리즘을 추론한 보너스 분석이다. 원래 README에 함께 있던 내용을 2026-12-25에 README를 과제 결과물 형식으로 다시 쓰면서 이 문서로 옮겼다.

| 읽는 목적 | 위치 |
|---|---|
| 직접 실행해 보기 | [1부. 순서대로 따라 하기](#1부-순서대로-따라-하기) |
| 장애 원인과 조치 | README의 [리포트 1. OutOfMemory](../README.md#report-1) · [리포트 2. CPU 과점유](../README.md#report-2) · [리포트 3. Deadlock](../README.md#report-3) |
| 스케줄링 알고리즘 추론 | [보너스](#보너스-스케줄링-알고리즘-추론) |
| 평가 항목별로 확인하기 | [요구사항과 확인 방법](requirements.md) (20개 항목) |

---

<a id="part-1"></a>

# 1부. 순서대로 따라 하기

0단계부터 7단계까지 **위에서 아래로** 진행한다. 전체 약 15분이 걸린다.

- 코드 블록은 하나씩 통째로 복사해 붙여 넣는다. `#`으로 시작하는 줄은 설명이므로 함께 붙여 넣어도 된다.
- 블록 위의 **[관제]**, **[앱]**, **[확인]** 은 어느 터미널에 붙여 넣을지를 뜻한다.
- **✅ 확인**에 적힌 화면이 나온 뒤 다음으로 넘어간다.

| 단계 | 할 일 | 걸리는 시간 |
|---|---|---|
| [0단계](#0단계-준비) | 내려받기, 컨테이너 실행 | 3분 |
| [1단계](#1단계-터미널-3개-열기) | 터미널 3개 열기 | 1분 |
| [2단계](#2단계-outofmemory-테스트) | OutOfMemory 테스트 | 1분 |
| [3단계](#3단계-cpu-과점유-테스트) | CPU 과점유 테스트 | 2분 |
| [4단계](#4단계-deadlock-테스트) | Deadlock 테스트 | 2분 |
| [5단계](#5단계-정상-조건-테스트) | 정상 조건 테스트(세 장애의 After) | 3분 |
| [6단계](#6단계-결과-비교) | Before & After 비교 | 1분 |
| [7단계](#7단계-정리) | 컨테이너 정리 | 1분 |

<a id="step-0"></a>

## 0단계. 준비

Mac의 터미널에서 실행한다.

```bash
# 저장소를 내려받고 그 폴더로 이동한다. 제공 앱도 app/ 에 들어 있다
git clone https://github.com/aha645/B4-2.git
cd B4-2

# 이미지를 빌드하고 컨테이너를 시작한다
#   up 컨테이너를 만들고 시작   -d 백그라운드로 실행   --build 이미지를 새로 빌드
docker compose up -d --build

# 실행 중인 컨테이너를 확인한다
docker ps
```

✅ **확인:** `docker ps` 목록에 `agent-leak`이 있다.

> `docker: command not found`가 나오면 아래를 실행하고 다시 한다(OrbStack의 명령 폴더를 현재 터미널에 등록).
> `export PATH=$PATH:/Applications/OrbStack.app/Contents/MacOS/xbin`

**깨끗한 상태로 시작하려면(선택)**

컨테이너의 `/evidence`는 저장소의 `evidence/` 폴더를 그대로 연결한 것(bind mount)이라, 처음부터 리포트 증거(`oom_mem*`, `cpu_mem*`, `deadlock_mem*`, 그래프 SVG 등)가 보인다. 1부의 명령은 새 폴더 `my_*`에만 쓰므로 그대로 따라 해도 섞이지 않는다. 기존 기록이 아예 보이지 않는 빈 폴더에서 시작하고 싶으면 연결할 폴더를 바꾼다.

```bash
# 빈 폴더를 먼저 만든다. 없는 폴더를 Docker가 만들면 root 소유가 되어 agent 계정이 쓰지 못한다
mkdir -p runs/clean
# EVIDENCE_DIR 로 연결할 호스트 폴더를 고른다(지정하지 않으면 ./evidence)
docker compose down
EVIDENCE_DIR=./runs/clean docker compose up -d --build
docker exec agent-leak ls -A /evidence    # 아무것도 나오지 않으면 성공
```

결과는 호스트의 `runs/clean/`에 바로 생기므로 복사할 필요가 없다. `runs/`는 `.gitignore`에 있어 커밋되지 않는다. 원래대로 돌아가려면 `EVIDENCE_DIR` 없이 `docker compose down && docker compose up -d`를 실행한다.

<a id="step-1"></a>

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

<a id="step-2"></a>

## 2단계. OutOfMemory 테스트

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

<details>
<summary><b>이 명령의 의미</b> (<code>time script -qefc ...</code>, 펼쳐 보기)</summary>

<br>

두 명령을 겹쳐 쓴 것이다. 3~5단계의 앱 실행도 저장할 폴더만 다르고 같은 명령이다.

```text
time  script -qefc ./agent-leak-app /evidence/my_oom/app.log ; echo "exit_code=$?"
└┬─┘  └───────────────────────┬───────────────────────────┘   └───────┬────────┘
 ③ 걸린 시간 재기            ② 화면 출력을 파일에도 저장하며 ① 앱 실행  ④ 종료 코드 표시
```

**`time`** 은 뒤의 명령이 끝날 때까지 걸린 시간을 잰다. 끝나면 세 줄이 터미널에만 나온다(`app.log`에는 남지 않는다).

| 줄 | 뜻 |
|---|---|
| `real` | 실제로 흐른 시간. **앱의 생존 시간**이다(리포트의 32.7초 등) |
| `user` | CPU가 앱의 코드를 실행한 시간 |
| `sys` | CPU가 앱을 위해 커널 작업(시스템 호출)을 한 시간 |

**`script`** 는 앱에 가짜 터미널을 붙여 실행하고, 화면에 나오는 내용을 그대로 파일에도 저장한다.

| 옵션 | 뜻 |
|---|---|
| `-q` | 시작과 끝 안내 문구를 화면에 찍지 않는다(파일에는 `Script started`, `Script done` 줄이 남는다) |
| `-e` | 앱의 종료 코드를 `script`의 종료 코드로 그대로 돌려준다. 없으면 항상 0이 되어 장애를 구분할 수 없다 |
| `-f` | 출력이 나올 때마다 바로 파일에 쓴다. 강제 종료되어도 그때까지의 내용이 남는다 |
| `-c 명령` | 실행할 명령(`./agent-leak-app`) |
| 마지막 인자 | 저장할 파일(`/evidence/my_oom/app.log`). `/evidence`는 Mac의 `evidence/`와 연결되어 있어 컨테이너를 지워도 남는다 |

**`echo "exit_code=$?"`** 의 `$?`는 바로 앞 명령의 종료 코드다. `-e` 덕분에 앱의 종료 코드와 같다. 137은 128 + 9(SIGKILL, MemoryGuard), 143은 128 + 15(SIGTERM, Watchdog 또는 직접 종료)다.

**왜 `> app.log`나 `| tee`가 아니라 `script`인가**

출력하는 곳이 터미널이 아니면 앱은 일반 출력을 버퍼에 모았다가 한꺼번에 내보낸다. SIGKILL로 끝나면 그 버퍼가 사라진다. 같은 조건(`MEMORY_LIMIT=256`)으로 세 방식을 실행해 비교했다(2026-12-23, 세 방식 모두 종료 코드 137).

| 실행 방식 | 남은 줄 | `>>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<` |
|---|---|---|
| `./agent-leak-app > app.log 2>&1` | 42 | 없음 |
| `./agent-leak-app 2>&1 \| tee app.log` | 42 | 없음 |
| `script -qefc ./agent-leak-app app.log` | 50 | **있음** |

시각이 붙은 로그 줄(`[CRITICAL] [MemoryGuard] Self-terminating ...`)은 세 방식 모두 남았다. 빠진 것은 종료 직전에 찍는 배너다. `script`가 붙인 가짜 터미널에서는 앱이 한 줄씩 바로 내보내므로 이 배너까지 남는다.

**앱 로그와의 관계**

앱은 이와 별도로 `/var/log/agent-app/agent_app.log`에도 시각이 붙은 로그 줄을 쓴다. `monitor.sh`는 이 파일로 `LOG_IDLE`과 `LOAD`를 계산한다. 다만 이 파일에는 부팅 단계와 위 배너가 없으므로, 종료 원인은 `app.log`로 확인한다.

</details>

**③ 약 33초 기다린다.** 앱이 스스로 종료된다.

✅ **확인**
- [앱] `SELF-TERMINATED (Memory Limit Exceeded)`, `real 0m32초 안팎`, `exit_code=137`
- [관제] `RSS`가 10MB대에서 260MB대까지 늘다가 `NOT RUNNING`이 나오고 관제도 끝난다
- [관제] 종료 전에 `ALERT:MEM_GROWTH`(누수 의심)와 `ALERT:MEM_HIGH`(한도의 80%), 종료 뒤 `ALERT:EXIT`가 나온다

<a id="step-3"></a>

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

**④ 20~40초 기다린다.** 앱이 스스로 종료된다(시간은 매번 다르다. 지금까지 21.1~39.7초).

✅ **확인:** [앱] `Current Load`가 50%를 넘은 직후 `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`, `exit_code=143`. [관제] 종료 뒤 `ALERT:EXIT`. 부하가 45~50% 사이를 한 번 거치면 그 직후 `ALERT:CPU_HIGH`도 나온다(45% 아래에서 한 번에 50%를 넘으면 나오지 않는다. 9회 중 5회만 나왔다)

**⑤ [확인]** `Ctrl+C`를 눌러 `top`을 멈춘 뒤, CPU를 쓴 순간만 골라 본다.

```bash
# 시각과 CPU 를 쓴 값만 출력한다. awk 의 $3 은 셋째 칸(시각), $9 는 아홉째 칸(%CPU)
awk '/^top/ { t = $3 } /agent-l/ && $9 > 0 { print t, $9 "%" }' /evidence/my_cpu/top.log
```

✅ **확인:** 약 3초마다 값이 찍히고 대체로 커진다. 맨 첫 값은 시작 직후의 누적 평균이므로 무시한다. 같은 시각에 두 값이 나오면 한 번의 급상승이 나뉜 것이므로 더해서 본다. 최댓값은 실행마다 다르며 50%가 보이지 않아도 정상이다.

<a id="step-4"></a>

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

**③ 약 9초 뒤 앱이 멈춘다.** 종료되지 않으므로 그대로 두고 30초쯤 지켜본다.

✅ **확인**
- [앱] `Status: BLOCKED`가 **두 줄** 나온 뒤 아무것도 나오지 않는다
- [관제] `CPU:0.0%`가 이어지고 `LOG_IDLE`만 계속 커진다
- [관제] 멈추고 약 11초 뒤 `ALERT:HANG`과 `SNAPSHOT saved /evidence/my_deadlock/hang_snapshot.txt`가 나온다. 아래 ④, ⑤를 하지 않아도 멈춘 상태와 스레드 스택이 자동으로 저장된다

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

**⑤ [Mac]** 스레드별 스택을 저장한다. `HANG` 경보가 이미 `hang_snapshot.txt`의 `### stack` 부분에 같은 스택을 저장했으므로, 이 단계는 직접 한 번 더 받아 비교해 보는 용도다. Mac에서 **새 터미널 창**을 열고 `B4-2` 폴더에서 실행한다.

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

<a id="step-5"></a>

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

**④ [Mac]** 앱이 잠들어 있는 순간의 스레드 스택을 받아, 4단계 ⑤의 Deadlock 스택과 비교한다. 4단계와 같은 명령을 **새 터미널 창**에서 `B4-2` 폴더 기준으로 실행한다. 두 상태 모두 스레드는 `S`(잠듦)이고 CPU는 0%에 가깝다. 차이는 **무엇을 기다리며 잠들었는가**뿐이다.

```bash
# 3초 간격으로 두 번 받는다. 정상이면 두 번 모두 잠든 순간에 걸릴 가능성이 높다(작업은 약 3초마다 0.1초 안에 끝난다)
#   ps -L     스레드별 커널 대기 위치(WCHAN)
#   py-spy    파이썬 함수와 줄 번호, --native 로 C 함수까지
for i in 1 2; do
  docker exec -u root agent-leak bash -c 'PID=$(pgrep -n -x agent-leak-app); date +%T; ps -L -o tid,stat,wchan:22,comm -p $PID; py-spy dump --pid $PID --native'
  sleep 3
done | tee evidence/my_healthy/stack.txt
```

✅ **확인:** 워커 두 개가 락이 아니라 `select`에서 잠들어 있다. 제한 시간이 끝나면 커널이 깨우는 대기라서, 4단계의 Deadlock과 달리 스스로 깨어난다.

| 스레드 | 정상 (이 단계) | Deadlock (4단계 ⑤) |
|---|---|---|
| 워커 | `select` ← `increase_memory (os_pbl.py:602)`, `occupy_cpu (os_pbl.py:644)` | `PyThread_acquire_lock_timed` ← `thread_1_logic (os_pbl.py:693)`, `thread_2_logic (os_pbl.py:712)` |
| 워커의 WCHAN | `do_select` (제한 시간이 있는 대기) | `futex_wait_queue` (락 대기, 깨워 줄 스레드가 없음) |
| 메인 | `join` ← `run_scenario (os_pbl.py:777)` | `join` ← `trigger_deadlock (os_pbl.py:725)` |
| 3초 뒤 다시 받으면 | 같은 위치지만, 그사이 앱 로그가 새로 써졌다 | 같은 위치이고, 앱 로그도 그대로다 |

위 표는 2026-12-25에 받은 이전 기록([정상](https://github.com/aha645/B4-2/blob/bcd9701/evidence/stack_compare/healthy.txt), [Deadlock](https://github.com/aha645/B4-2/blob/bcd9701/evidence/stack_compare/deadlock.txt), 이전 커밋)의 내용이다. Deadlock 쪽 스택은 이번 기록의 [hang_snapshot.txt](../evidence/deadlock_mem512_cpu50_multitrue_run1/hang_snapshot.txt)에도 같은 함수와 줄 번호로 남아 있다. WCHAN 이름은 커널에 따라 조금 달라 이번 기록에는 `futex_wait`으로 나온다.
메인 스레드는 두 상태 모두 `join`에서 워커를 기다리므로 메인만 보고는 구분되지 않는다. 워커가 기다리는 대상을 봐야 한다.

<details>
<summary><code>select</code>와 <code>do_select</code>, <code>PyThread_acquire_lock_timed</code>와 <code>futex_wait_queue</code>의 관계와 확인 명령</summary>

`py-spy`는 프로세스 안(파이썬 코드와 C 라이브러리)의 함수를, `ps`의 WCHAN은 커널 안에서 잠든 함수를 보여 준다. 둘 사이를 잇는 것이 시스템 콜이고, 같은 대기를 위와 아래에서 본 이름이다.

```text
정상 워커                                    Deadlock 워커
increase_memory (os_pbl.py:602)              thread_1_logic (os_pbl.py:693)     파이썬 코드
select (libc)                                PyThread_acquire_lock_timed → libc  커널로 들어가기 직전 (py-spy 의 맨 아래)
── 시스템 콜 pselect6(번호 270) ──           ── 시스템 콜 futex(번호 202) ──
do_select                                    futex_wait_queue                    커널에서 잠든 곳 (ps 의 WCHAN)
깨우는 쪽: 커널 타이머(항상 온다)            깨우는 쪽: 락을 쥔 상대 스레드(상대도 잠들어 오지 않는다)
```

스레드가 지금 어느 시스템 콜에서 멈췄는지는 `/proc/PID/task/TID/syscall`로 읽는다. root만 읽을 수 있다. Mac의 새 터미널 창에서 실행한다.

```bash
# 스레드마다 커널 대기 위치(wchan)와 시스템 콜 번호, 첫째·둘째 인자를 출력한다
docker exec -u root agent-leak bash -c 'PID=$(pgrep -n -x agent-leak-app); for t in /proc/$PID/task/*; do echo "TID ${t##*/} wchan=$(cat $t/wchan) syscall=$(cut -d" " -f1-3 $t/syscall)"; done'
```

2026-12-25의 [실행 결과](https://github.com/aha645/B4-2/blob/bcd9701/evidence/stack_compare/syscall.txt)(이전 커밋)는 다음과 같다.
- 정상 워커는 `270 0x0 0x0`이다. 감시할 파일이 0개인 `select`라서 제한 시간만 기다린다. 파이썬 3.10의 `time.sleep()`이 이렇게 동작하므로 `os_pbl.py:602`, `:644`는 `time.sleep`으로 보인다(소스로 확인하지는 않았다).
- Deadlock 워커는 `202 주소 0x189`, 즉 그 주소의 락이 풀리기를 기다리는 `futex`다. 두 워커의 주소가 `0x34190900`과 `0x3415dcc0`으로 서로 다르다. 각자 상대가 쥔 다른 락(`Socket_Pool_B`, `Shared_Memory_A`)을 기다린다는 뜻이다.
- 메인 스레드는 두 상태 모두 `futex`다. `join`이 "워커가 끝났는지"를 락으로 기다리기 때문이다.

</details>

**⑤ [확인]** 관찰을 마치고 앱을 종료시킨다.

```bash
# 종료 요청(SIGTERM)을 보낸다
pkill -TERM -x agent-leak-app
```

<a id="step-6"></a>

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
| OutOfMemory | `MEMORY_LIMIT` 256 → 512 | 약 33초에 강제 종료(137) | 계속 실행 |
| CPU | `CPU_MAX_OCCUPY` 100 → 50 | 20~37초에 Watchdog 종료(143) | 계속 실행 |
| Deadlock | `MULTI_THREAD_ENABLE` true → false | 약 9초에 멈춤 | 계속 실행 |

왜 이런 결과가 나오는지는 README의 [이슈 리포트 3건](../README.md#deliverables)에 있다.

<a id="step-7"></a>

## 7단계. 정리

세 터미널에서 `exit`를 입력해 컨테이너에서 나온 뒤, Mac의 터미널에서 실행한다.

```bash
# 저장된 기록을 확인한다. 컨테이너를 지워도 Mac 에 남는다
ls evidence/my_oom evidence/my_cpu evidence/my_deadlock evidence/my_healthy

# 컨테이너를 삭제한다
docker compose down
```

## 잘 안 될 때

| 증상 | 원인과 해결 |
|---|---|
| 앱이 `Checking Port Availability`에서 실패 | 이전 앱이 남아 있다. [확인]에서 `pkill -TERM -x agent-leak-app`을 실행하고 다시 한다 |
| 관제에 `did not start within 120s` | 앱을 실행하기 전에 대기 시간이 끝났다. 관제부터 다시 켠다 |
| `LOG_IDLE`이 처음부터 큰 값이다 | 이전 앱 로그가 남아 있다. [앱] 블록의 `rm -f` 줄까지 함께 붙여 넣는다 |
| 테스트를 다시 하고 싶다 | 해당 단계의 ①부터 다시 한다. 같은 폴더의 이전 기록은 덮어쓴다 |

---


# 보너스. 스케줄링 알고리즘 추론

**[Analysis] 로그 패턴 분석을 통한 스케줄링 알고리즘 추론: Round-Robin**

## 1. 관찰 개요

기준 조건에서는 시작 직후 `Scheduler`가 Thread-A, B, C를 번갈아 실행한다. 이 로그의 시각과 진행률로 실행 순서와 교체 주기를 분석했다([app.log](../evidence/deadlock_mem512_cpu50_multifalse_run1/app.log)).

## 2. 증거 자료

```text
16:04:43,511 [Thread-A] Task Started. Calculating... (20%)
16:04:43,563 [Thread-A] Calculating... (40%)
16:04:43,614 [Thread-A] Preempted. Progress saved at (40%)
16:04:43,665 [Thread-B] Task Started. Calculating... (20%)     <-- A 가 끝나지 않았는데 B 시작
16:04:43,717 [Thread-B] Calculating... (40%)
16:04:43,769 [Thread-B] Preempted. Progress saved at (40%)
16:04:43,821 [Thread-C] Task Started. Calculating... (20%)
  ...
16:04:43,975 [Thread-A] Resumed. Calculating... (60%)          <-- 한 바퀴 돌아 A 가 이어서 실행
```

| 바퀴 | A | B | C | 다음 작업이 시작되기까지 |
|---|---|---|---|---|
| 1 | 0 → 40% | 0 → 40% | 0 → 40% | 154~156ms |
| 2 | 40 → 80% | 40 → 80% | 40 → 80% | 153~156ms |
| 3 | 80 → 100% | 80 → 100% | 80 → 100% | 52ms(남은 작업이 한 단계뿐) |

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

# 관련 문서

| 문서 | 내용 |
|---|---|
| [요구사항과 확인 방법](requirements.md) | 평가 20개 항목별 충족 위치, 확인 명령, 기대 결과 |
| [3부. 핵심 질문과 답변](qna.md) | 미션 목표와 관제 방법에 대한 Q1~Q25 |
| [4부. 운영 개선과 회고](operations.md) | 관제 개선과 경보 기능 검증, 심각도와 예방책, 동시 장애 대응 순서, 회고 |
| [부록](appendix.md) | 폴더 구조, 앱 실행 조건, 관제 기록 읽는 법, evidence 설명, 명령어 모음 |
| [한계](limitations.md) | 분석과 검증에서 확인하지 못한 것 |
