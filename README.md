# B4-2 시스템 장애 분석 리포트

제공 앱 `agent-leak-app-x86`을 Docker 컨테이너(Ubuntu 22.04)에서 실행해 OutOfMemory, CPU 과점유, Deadlock을 재현하고 원인을 분석한 기록이다.
수치와 로그는 2026-12-12에 컨테이너에서 직접 얻은 것이며(Deadlock 스택 추적과 동시 장애 실험은 2026-12-22, 경보 때 스택 자동 저장 검증은 2026-12-23), 원본은 [evidence/](evidence/)에 있다.

| 읽는 목적 | 위치 |
|---|---|
| 평가 항목별로 확인하기 | [요구사항과 확인 방법](docs/requirements.md) (20개 항목) |
| 직접 실행해 보기 | [1부. 순서대로 따라 하기](#1부-순서대로-따라-하기) |
| 장애 원인과 조치 | [2부. 분석 리포트](#2부-분석-리포트): [OutOfMemory](#리포트-1-outofmemory) · [CPU 과점유](#리포트-2-cpu-과점유) · [Deadlock](#리포트-3-deadlock) · [보너스](#보너스-스케줄링-알고리즘-추론) |
| 질문에 대비하기 | [3부. 핵심 질문과 답변](docs/qna.md) (25문항) |
| 관제 개선, 심각도, 동시 장애, 회고 | [4부. 운영 개선과 회고](docs/operations.md) |
| 환경, 기록 파일, 명령어 | [부록](docs/appendix.md) |
| 분석의 한계 | [한계](docs/limitations.md) |

2부 리포트와 1부 실행 방법은 이 문서에 있고, 나머지는 [docs/](docs/) 폴더에 나눠 두었다.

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
| [2단계](#2단계-outofmemory-테스트) | OutOfMemory 테스트 | 1분 |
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
- [관제] 멈추고 약 12초 뒤 `ALERT:HANG`과 `SNAPSHOT saved /evidence/my_deadlock/hang_snapshot.txt`가 나온다. 아래 ④, ⑤를 하지 않아도 멈춘 상태와 스레드 스택이 자동으로 저장된다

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
| OutOfMemory | `MEMORY_LIMIT` 256 → 512 | 약 33초에 강제 종료(137) | 계속 실행 |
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
| [OutOfMemory](#리포트-1-outofmemory) | `MEMORY_LIMIT` 256 → 512 | 32.7 / 32.5 / 32.7초, 강제 종료(137) | 600초 이상 | 13176 | [#1](https://github.com/aha645/B4-2/issues/1) |
| [CPU 과점유](#리포트-2-cpu-과점유) | `CPU_MAX_OCCUPY` 100 → 50 | 33.6 / 36.6 / 36.7초, Watchdog 종료(143) | 600초 이상 | 17768 | [#2](https://github.com/aha645/B4-2/issues/2) |
| [Deadlock](#리포트-3-deadlock) | `MULTI_THREAD_ENABLE` true → false | 약 7초에 멈춤(3회 모두), 프로세스는 남음 | 600초 이상 로그 계속 기록 | 20596 | [#3](https://github.com/aha645/B4-2/issues/3) |

After의 600초는 관찰을 마친 시간이다. 앱이 끝난 것이 아니라 관찰 후 직접 종료시켰다.

아래 수치는 조건마다 최대 3회 반복하고 정상 조건을 600초 관찰한 본 실험의 결과다.

---

# 리포트 1. OutOfMemory

> GitHub Issue: [#1](https://github.com/aha645/B4-2/issues/1)

**[Bug] OutOfMemory - 메모리가 해제되지 않고 쌓여 약 33초 만에 MemoryGuard가 프로세스를 강제 종료**

## 1. Description (현상 설명)

`MEMORY_LIMIT=256`으로 실행하면 메모리가 3초마다 25MB씩 늘다가, 약 33초에 `SELF-TERMINATED` 메시지와 함께 프로세스가 사라진다.
사용자의 조작 없이 매번 발생하며, 3회의 생존 시간은 32.7초, 32.5초, 32.7초로 거의 같았다.

## 2. Evidence & Logs (증거 자료)

**재현 방법:** [2단계](#2단계-outofmemory-테스트)를 따라 한다. 조건은 `MEMORY_LIMIT=256`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`이다.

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

**MemoryGuard의 보호 정책** (로그와 실험으로 추론한 것이다. 소스 코드로 확인하지 않았다)

| 항목 | 정책 | 근거 |
|---|---|---|
| 종료시키는 주체 | 커널이 아니라 앱 자신(`MemoryGuard`) | 종료 직전 시스템 메모리 사용률 1.65%, 컨테이너 상한 1GB로 여유가 있었다. 종료를 알린 로그의 주체가 `[MemoryGuard]`다 |
| 기준 | `MEMORY_LIMIT`(MB)을 한도로 삼는다 | 한도 100에서는 `(100MB >= 100MB)`, 256에서는 `(275MB >= 256MB)`에서 종료했다 |
| 검사 시점 | 25MB씩 할당한 직후에 검사한다 | 한도 256에서 250MB는 통과하고 275MB에서 걸렸다 |
| 한도 ≤ 256(권장값 미만) | SIGKILL로 즉시 종료(종료 코드 137) | `Self-terminating process 13176`, 3회 모두 137 |
| 한도 ≥ 257 | 종료하지 않고 캐시를 비운 뒤 계속 실행 | `Memory Usage Reached Limit (525MB). Starting cleanup...`(아래 4절) |

**강제 종료하는 이유**
- 누수는 스스로 멈추지 않는다. 그대로 두면 커널의 OutOfMemory Killer가 나서는데, 커널은 누수와 무관한 프로세스를 고를 수도 있다(아래 "관련 OS 동작 원리").
- 그래서 앱이 그 전에 **문제의 프로세스만** 끝내 피해를 그 프로세스 하나로 묶는다. SIGKILL은 가로챌 수 없어 확실히 끝나지만, 저장이나 정리 작업은 하지 못한다.
- 권장값보다 낮은 한도는 정리할 여유가 없다고 보고 종료를, 권장값 이상은 정리로 버틸 수 있다고 보고 계속 실행을 고르는 것으로 보인다.

**관련 OS 동작 원리**
- 프로세스의 메모리는 코드, 데이터, 힙, 스택으로 나뉜다. 실행 중 만든 데이터는 힙에 쌓이며, 참조가 남아 있으면 가비지 컬렉터도 회수하지 못한다.
- 누수를 방치하면 다른 프로세스가 쓸 메모리가 줄고, 커널이 파일 캐시를 비우고 스왑을 쓰면서 시스템 전체가 느려진다. 그래도 부족하면 커널의 OutOfMemory Killer가 프로세스를 골라 죽이는데, 그 대상이 누수와 무관한 프로세스일 수도 있다.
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
- 경보 때 스택을 자동으로 저장하게 바꾼 뒤(2026-12-23) 다시 재현했을 때도, `HANG` 경보의 [hang_snapshot.txt](evidence/alert_deadlock_stack/hang_snapshot.txt)에 세 스레드가 같은 위치(`os_pbl.py:693`, `:712`, `:725`)로 기록되었다(PID 39).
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

```python
import threading, time, random

LOCK_A = threading.Lock()   # Shared_Memory_A
LOCK_B = threading.Lock()   # Socket_Pool_B

# ① 순서 고정: 어느 스레드든 A → B 순서로만 잡는다. 서로 상대의 락을 쥔 채 기다리는 상황이 생기지 않는다.
#    with 는 블록을 나갈 때(예외가 나도) 락을 반드시 놓는다.
def worker():
    with LOCK_A:
        with LOCK_B:
            ...  # 두 자원을 함께 쓰는 작업

# ② 제한 시간: 둘째 락을 5초 안에 못 얻으면 쥔 락까지 놓고, 잠깐 쉰 뒤 처음부터 다시 시도한다.
#    순서를 지키지 못하는 코드가 섞여 있어도 영원히 멈추지는 않는다(점유 대기를 깬다).
def worker_with_timeout(first, second):
    while True:
        with first:
            if second.acquire(timeout=5):
                try:
                    ...  # 작업
                    return
                finally:
                    second.release()
        time.sleep(random.uniform(0.01, 0.1))   # 두 스레드가 같은 박자로 다시 부딪치지 않게
```

두 방식을 각각 두 스레드로 돌려 확인했다. ①은 두 스레드가 2만 번씩, ②는 일부러 한 스레드는 A → B, 다른 스레드는 B → A로 잡게 하고(제한 시간 0.05초) 2천 번씩 실행했다. 둘 다 멈추지 않고 끝났다.
- 프로세스는 살아 있어 일반적인 생존 점검으로는 잡히지 않는다. 그래서 `monitor.sh`에 `LOG_IDLE`과 `ctxt`가 함께 10초 넘게 멈추면 알리는 `HANG` 경보를 넣었다([4.1 구현과 검증](docs/operations.md#41-관제-개선-제안)). 경보가 울리면 스레드 상태와 `py-spy` 스택을 `hang_snapshot.txt`에 자동으로 저장한다. 스택은 root 권한이 필요해, `sudo`로 허용한 `py-spy dump` 한 명령만 root로 실행한다(관제 자체는 `agent` 계정).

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

# 관련 문서

| 문서 | 내용 |
|---|---|
| [요구사항과 확인 방법](docs/requirements.md) | 평가 20개 항목별 충족 위치, 확인 명령, 기대 결과 |
| [3부. 핵심 질문과 답변](docs/qna.md) | 미션 목표와 관제 방법에 대한 Q1~Q25 |
| [4부. 운영 개선과 회고](docs/operations.md) | 관제 개선과 경보 기능 검증, 심각도와 예방책, 동시 장애 대응 순서, 회고 |
| [부록](docs/appendix.md) | 폴더 구조, 앱 실행 조건, 관제 기록 읽는 법, evidence 설명, 명령어 모음 |
| [한계](docs/limitations.md) | 분석과 검증에서 확인하지 못한 것 |
