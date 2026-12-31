# B4-2 시스템 장애 분석 및 이슈 리포트

제공 앱 `agent-leak-app-x86`을 Docker 컨테이너(Ubuntu 22.04)에서 실행해 세 가지 장애(OutOfMemory, CPU 과점유, Deadlock)를 재현하고, 관제 데이터와 로그를 근거로 원인을 분석한 GitHub Issue 형태의 리포트다.

- 본문의 수치와 로그는 2026-12-31에 [`bin/monitor.sh`](bin/monitor.sh)로 관제하며 새로 실행한 **8회**의 기록이다. 다른 날의 보조 기록을 쓴 곳에는 날짜를 적었다.
- 실행 환경: Mac(코어 6개)의 OrbStack, Docker 컨테이너(Ubuntu 22.04), 컨테이너마다 메모리 상한 1GB, CPU 한도 2코어(`cpus: 2`)
- 직접 재현하는 절차는 [docs/walkthrough.md 1부](docs/walkthrough.md#part-1)에 있다. 질문과 답변, 운영 개선, 부록, 한계는 [docs/](docs/)에 있다.

<a id="deliverables"></a>

## 최종 결과물

| 결과물 | 위치 |
|---|---|
| 시스템 장애 분석 및 이슈 리포트 3건 | [리포트 1. OutOfMemory](#report-1) · [리포트 2. CPU 과점유](#report-2) · [리포트 3. Deadlock](#report-3) |
| 이슈 리포트 마크다운 템플릿 | [아래](#template). 세 리포트 모두 이 구조를 그대로 따른다 |
| 케이스별 필수 증거 최소 요건 | [아래 표](#minimum-evidence). 요건마다 리포트의 위치와 원본 파일을 적었다 |

**리포트의 필수 포함 항목과 위치** (세 리포트 공통)

| 필수 포함 항목 | 리포트의 절 |
|---|---|
| 발생 현상: 장애가 어떻게 관측되었는지 | 1. Description |
| 재현 경로 및 증거: 로그, 명령어 출력 등 객관적 증거 | 1절의 "재현 경로", 2. Evidence & Logs |
| 근본 원인: 장애의 기술적 원인 | 3. Root Cause Analysis |
| 조치 내용: 환경변수 조정 등 임시 조치와 그 결과 | 4절의 "어떤 환경변수를 어떻게 조정했는가" |
| 결과 확인: 조치 후 Before & After 비교 | 4절의 "Before & After 비교" |

**세 장애 요약** – 변수 하나만 바꿔 전후를 비교했다.

| 장애 | 바꾼 변수 | Before | After |
|---|---|---|---|
| OutOfMemory | `MEMORY_LIMIT` 256 → 512 | 2회 모두 약 33초에 강제 종료(137) | 2회 모두 140초 동안 계속 실행 |
| CPU 과점유 | `CPU_MAX_OCCUPY` 100 → 50 | 39.7초에 Watchdog이 종료(143) | 140초 동안 계속 실행 |
| Deadlock | `MULTI_THREAD_ENABLE` true → false | 약 9초 뒤 멈춤, 프로세스는 남음 | 140초 동안 로그 계속 기록 |

After의 140초는 관찰을 마친 시간이다. 앱이 끝난 것이 아니라 관찰 후 `kill -TERM`으로 직접 종료시켰다.

<a id="test-runs"></a>

### 실행한 테스트와 기록 폴더

폴더 이름은 `장애_설정값_회차`다. `mem`은 `MEMORY_LIMIT`(MB), `cpu`는 `CPU_MAX_OCCUPY`(%), `multi`는 `MULTI_THREAD_ENABLE`이고, OutOfMemory와 CPU 폴더는 모두 `MULTI_THREAD_ENABLE=false`다.

| 장애 | 순서 | 구분 | 폴더 | 생존 시간 | 끝난 이유 | 종료 코드 |
|---|---:|---|---|---:|---|---:|
| OutOfMemory | 1 | Before | [oom_mem256_cpu50_run1](evidence/oom_mem256_cpu50_run1) | 32.7초 | 앱(MemoryGuard) | 137 |
| | 2 | After | [oom_mem512_cpu50_run1](evidence/oom_mem512_cpu50_run1) | 140초 이상 | 관찰 종료 | 143 |
| | 3 | Before | [oom_mem256_cpu50_run2](evidence/oom_mem256_cpu50_run2) | 32.6초 | 앱(MemoryGuard) | 137 |
| | 4 | After | [oom_mem512_cpu50_run2](evidence/oom_mem512_cpu50_run2) | 140초 이상 | 관찰 종료 | 143 |
| CPU 과점유 | 1 | Before | [cpu_mem512_cpu100_run1](evidence/cpu_mem512_cpu100_run1) | 39.7초 | 앱(Watchdog) | 143 |
| | 2 | After | [cpu_mem512_cpu50_run1](evidence/cpu_mem512_cpu50_run1) | 140초 이상 | 관찰 종료 | 143 |
| Deadlock | 1 | Before | [deadlock_mem512_cpu50_multitrue_run1](evidence/deadlock_mem512_cpu50_multitrue_run1) | 60초 이상(멈춘 채) | 관찰 종료 | 143 |
| | 2 | After | [deadlock_mem512_cpu50_multifalse_run1](evidence/deadlock_mem512_cpu50_multifalse_run1) | 140초 이상 | 관찰 종료 | 143 |

- 같은 장애 안에서는 한 컨테이너에서 위 순서대로 실행했다. 서로 다른 세 장애는 컨테이너를 나눠 동시에 실행했다.
- 종료 코드 143은 SIGTERM이다. CPU의 Before는 앱의 Watchdog이, 나머지는 관찰자가 보냈다. `result.txt`의 `ended_by`로 구분한다.

| 파일 | 내용 | 있는 폴더 |
|---|---|---|
| `app.log` | 앱이 화면에 출력한 원본(부팅 설정, 종료 문구 포함) | 전부 |
| `monitor.log` | `monitor.sh`가 2초마다 남긴 관제 기록과 경보 | 전부 |
| `top.log` | `top` 출력. CPU 폴더는 0.1초 간격, 나머지는 약 5초마다 한 번 | 전부 |
| `result.txt` | 조건, 생존 시간, 끝난 이유, 종료 코드 | 전부 |
| `snapshot.txt` | `ps -ef`, `ss -ltn`, 10초 간격의 `ps -L` 2회, `top -H` | 관찰자가 끝낸 5회 |
| `hang_snapshot.txt` | `HANG` 경보가 자동 저장한 스레드 상태와 스택 | Deadlock Before |
| `burst.log` | 0.1초 간격으로 잰 CPU 사용률(나노초 단위 원본) | CPU |

<a id="template"></a>

### 이슈 리포트 마크다운 템플릿

```markdown
[Bug] {장애 유형} - {한 줄 요약}

## 1. Description (현상 설명)
- 어떤 현상이 발생했는가?
- 언제, 어떤 조건에서 발생했는가?

## 2. Evidence & Logs (증거 자료)
- monitor.sh 관제 로그 데이터 (수치/그래프/스크린샷)
- 프로그램 실행 로그 중 핵심 구간 발췌
- 시스템 도구(ps, top 등) 출력 결과

## 3. Root Cause Analysis (원인 분석)
- 수집된 증거를 바탕으로 한 기술적 원인 분석
- 관련 OS 동작 원리 설명

## 4. Workaround & Verification (조치 및 검증)
- 어떤 환경변수를 어떻게 조정했는가?
- Before & After 비교 결과 (수치 또는 스크린샷)
- 근본적 해결을 위한 추가 제안 (선택)
```

각 리포트의 2절은 템플릿의 세 항목을 **2-1 관제 로그, 2-2 실행 로그, 2-3 시스템 도구 출력**으로 나눠 담고, **2-4**에 시각 순서를 정리했다.

<a id="minimum-evidence"></a>

### 케이스별 필수 증거 최소 요건

| 케이스 | 최소 요건 | 리포트 위치 | 핵심 증거 | 원본 |
|---|---|---|---|---|
| OutOfMemory | monitor.sh 결과(메모리 상승 수치) | 리포트 1의 2-1 | PID 40의 RSS가 28초 동안 18.1MB → 263.7MB | [monitor.log](evidence/oom_mem256_cpu50_run1/monitor.log) |
| | 종료 직전/직후 실행 로그 | 리포트 1의 2-2 | `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED` → `Killed`, 종료 코드 137 | [app.log](evidence/oom_mem256_cpu50_run1/app.log) |
| | `MEMORY_LIMIT` 변경 전후 비교(최소 2회 실행) | 리포트 1의 4절 | **변경 전(256) 2회**: `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED`, 32.7 / 32.6초에 종료<br>**변경 후(512) 2회**: `Memory Usage Reached Limit (525MB). Starting cleanup...` → `Memory Cache Flushed. Process Stabilized.`, 2회 모두 140초 동안 계속 실행 | **변경 전 1회** [app.log](evidence/oom_mem256_cpu50_run1/app.log), [monitor.log](evidence/oom_mem256_cpu50_run1/monitor.log), [result.txt](evidence/oom_mem256_cpu50_run1/result.txt)<br>**변경 후 1회** [app.log](evidence/oom_mem512_cpu50_run1/app.log), [monitor.log](evidence/oom_mem512_cpu50_run1/monitor.log), [result.txt](evidence/oom_mem512_cpu50_run1/result.txt)<br>**변경 전 2회** [app.log](evidence/oom_mem256_cpu50_run2/app.log), [monitor.log](evidence/oom_mem256_cpu50_run2/monitor.log), [result.txt](evidence/oom_mem256_cpu50_run2/result.txt)<br>**변경 후 2회** [app.log](evidence/oom_mem512_cpu50_run2/app.log), [monitor.log](evidence/oom_mem512_cpu50_run2/monitor.log), [result.txt](evidence/oom_mem512_cpu50_run2/result.txt) |
| CPU | CPU 사용률 급상승 구간(top/ps/관제) | 리포트 2의 2-1, 2-3 | `top -d 0.1`에서 0.0% → 50.0%, 관제 `CPU_MAX` 39.3% | [top.log](evidence/cpu_mem512_cpu100_run1/top.log), [monitor.log](evidence/cpu_mem512_cpu100_run1/monitor.log), [burst.log](evidence/cpu_mem512_cpu100_run1/burst.log) |
| | 종료 로그(`WATCHDOG… SIGTERM`) | 리포트 2의 2-2 | `CPU Threshold Violated! (50.58%)` → `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`, 종료 코드 143 | [app.log](evidence/cpu_mem512_cpu100_run1/app.log) |
| | `CPU_MAX_OCCUPY` 변경 전후 비교 | 리포트 2의 4절 | **변경 전(100)**: `CPU Threshold Violated!` → `WATCHDOG… (SIGTERM)`, 39.7초에 종료<br>**변경 후(50)**: `Peak reached (50.00%). Starting cooldown...`, 140초 동안 계속 실행 | **변경 전** [app.log](evidence/cpu_mem512_cpu100_run1/app.log), [monitor.log](evidence/cpu_mem512_cpu100_run1/monitor.log), [result.txt](evidence/cpu_mem512_cpu100_run1/result.txt)<br>**변경 후** [app.log](evidence/cpu_mem512_cpu50_run1/app.log), [monitor.log](evidence/cpu_mem512_cpu50_run1/monitor.log), [result.txt](evidence/cpu_mem512_cpu50_run1/result.txt) |
| Deadlock | PID 존재 증거(`ps -ef \| grep …`) | 리포트 3의 2-3 ① | 멈추고 39초 뒤에도 PID 39가 살아 있음 | [snapshot.txt](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt) |
| | CPU/MEM 변화 정체 증거(`top -H`, `ps -L`) | 리포트 3의 2-1, 2-3 ②③ | 스레드 3개 모두 `%CPU 0.0`, `futex_wait`, 10초 동안 문맥 전환 수와 `VmRSS`(13,104kB) 그대로 | [snapshot.txt](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt), [monitor.log](evidence/deadlock_mem512_cpu50_multitrue_run1/monitor.log) |
| | 마지막 로그 지점(`WAITING… BLOCKED`) | 리포트 3의 2-2 | `15:41:15,307` 두 스레드의 `WAITING for … (Status: BLOCKED)` 뒤 로그 없음 | [app.log](evidence/deadlock_mem512_cpu50_multitrue_run1/app.log) |
| | 스레드/락 대기 추론 근거 | 리포트 3의 2-3 ③④, 3절 | 락 대기(`futex_wait`)로 잠든 스레드, 순환 대기 그림, 교착상태 4대 조건 | [app.log](evidence/deadlock_mem512_cpu50_multitrue_run1/app.log), [hang_snapshot.txt](evidence/deadlock_mem512_cpu50_multitrue_run1/hang_snapshot.txt) |

`MULTI_THREAD_ENABLE`의 전후 비교(재현/회피)는 [리포트 3의 4절](#report-3-workaround)에 있다.

---

<a id="report-1"></a>

# 리포트 1. OutOfMemory

**[Bug] OutOfMemory - 메모리가 해제되지 않고 쌓여 약 33초 만에 MemoryGuard가 프로세스를 강제 종료**

## 1. Description (현상 설명)

**어떤 현상이 발생했는가?**
- 앱의 메모리(RSS)가 약 3초마다 25MB쯤 늘다가, 약 33초 뒤 `SELF-TERMINATED (Memory Limit Exceeded)`를 남기고 프로세스가 사라진다.
- 종료 코드는 137(128 + 9), 즉 SIGKILL로 강제 종료됐다.
- 사용자의 조작 없이 2회 모두 발생했고, 생존 시간은 32.7초와 32.6초였다.

**언제, 어떤 조건에서 발생했는가?**
- 조건: `MEMORY_LIMIT=256`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`
- 대표 실행: 2026-12-31 15:41:06에 시작, 15:41:38에 종료(PID 40, [oom_mem256_cpu50_run1](evidence/oom_mem256_cpu50_run1))
- 재현 경로: [docs/walkthrough.md 2단계](docs/walkthrough.md#step-2). 관제(`monitor.sh`)를 먼저 켜고, 위 조건으로 앱을 실행한다.

## 2. Evidence & Logs (증거 자료)

### 2-1. monitor.sh 관제 로그

([monitor.log](evidence/oom_mem256_cpu50_run1/monitor.log) 발췌, 일부 항목 생략) RSS만 18.1MB에서 263.7MB로 늘고, CPU는 0~2.5%에 머문다. 종료 전에 관제가 경보를 두 번 남겼다.

```text
[15:41:08] PID:40 CPU:1.5% MEM:0.11% RSS:18.1MB   STATE:S
[15:41:16] PID:40 CPU:2.0% MEM:0.58% RSS:93.1MB   STATE:S
[15:41:16] ALERT:MEM_GROWTH PID:40 RSS rising for 5 samples (18MB -> 93MB)
[15:41:24] PID:40 CPU:1.5% MEM:1.05% RSS:168.1MB  STATE:S
[15:41:30] PID:40 CPU:2.5% MEM:1.36% RSS:218.1MB  STATE:S
[15:41:30] ALERT:MEM_HIGH PID:40 RSS:218.1MB >= 80% of MEMORY_LIMIT 256MB
[15:41:38] PID:40 CPU:0.0% MEM:1.64% RSS:263.7MB  STATE:S
[15:41:38] PID:40 NOT RUNNING
```

`MEM`은 시스템 전체 메모리(약 16GB) 대비 비율이라 작게 나온다. 관제는 2초 간격이라 종료 직전의 마지막 25MB는 기록되지 않았다.

### 2-2. 프로그램 실행 로그 핵심 구간

([app.log](evidence/oom_mem256_cpu50_run1/app.log)) 종료 직전과 직후

```text
15:41:35,704 [INFO] [MemoryWorker] Current Heap: 250MB
15:41:38,725 [INFO] [MemoryWorker] Current Heap: 275MB
15:41:38,725 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
15:41:38,726 [CRITICAL] [MemoryGuard] Self-terminating process 40 to prevent system instability.
>>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<
Killed
```

종료 코드는 137이었다([result.txt](evidence/oom_mem256_cpu50_run1/result.txt)). 로그의 `Self-terminating process 40`과 관제의 `PID:40 NOT RUNNING`이 같은 프로세스를 가리킨다.

### 2-3. 시스템 도구(top) 출력

([top.log](evidence/oom_mem256_cpu50_run1/top.log)) 앱이 살아 있는 동안 약 5초마다 `top -b -d1 -n2 -p PID`를 실행해 두 번째 화면을 남겼다. 기록한 7번의 앱 줄 전체다.

```text
시각       PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
15:41:07    40 agent     30  10   23156  18516   9992 S   0.0   0.1   0:00.05 agent-l+
15:41:12    40 agent     30  10   74364  69724   9992 S   0.0   0.4   0:00.12 agent-l+
15:41:17    40 agent     30  10  125572 120932   9992 S   4.0   0.7   0:00.20 agent-l+
15:41:22    40 agent     30  10  151176 146536   9992 S   0.0   0.9   0:00.25 agent-l+
15:41:27    40 agent     30  10  202384 197744   9992 S   0.0   1.2   0:00.31 agent-l+
15:41:33    40 agent     30  10  253592 248952   9992 S   4.0   1.5   0:00.40 agent-l+
15:41:38    40 agent     30  10  279196 270064   5500 S   0.0   1.6   0:00.40 agent-l+
```

| 열 | 뜻 | 이 기록에서 보이는 것 |
|---|---|---|
| RES | 실제로 RAM에 올라와 있는 메모리(KiB). 관제의 RSS와 같은 값 | 18,516 → 270,064KiB(약 264MB)로 한 번도 줄지 않고 늘었다 |
| SHR | RES 중 파일(프로그램, 라이브러리)에서 읽어 와 다른 프로세스와 나눠 쓸 수 있는 부분 | 늘지 않았다(마지막에는 오히려 줄었다). 늘어난 것은 프로그램 파일이 아니라 실행 중에 만든 데이터다 |
| %CPU | 그 기록을 찍은 1초 동안의 CPU 사용률 | 0~4%. 메모리를 늘리는 데 CPU는 거의 쓰지 않는다 |
| TIME+ | 시작한 뒤 지금까지 쓴 CPU 시간의 누적값(분:초.100분의1초). 시각이 아니다 | 31초 동안 0.05초 → 0.40초, 즉 CPU를 0.35초(평균 약 1.1%) 썼다 |

### 2-4. 시각 순서

| 시각 | PID 40의 상태 | 출처 |
|---|---|---|
| 15:41:06.217 | 앱 시작(`Agent listening at port 15034`) | app.log |
| 15:41:08 | RSS 18.1MB, 관제의 첫 기록 | monitor.log |
| 15:41:16 | `ALERT:MEM_GROWTH`(5회 연속 줄지 않고 증가, 누수 의심) | monitor.log |
| 15:41:30 | `ALERT:MEM_HIGH`(RSS 218.1MB, 한도의 80% 이상) | monitor.log |
| 15:41:38.725 | Heap 275MB ≥ 256MB, MemoryGuard 종료 선언 | app.log |
| 15:41:38 | `NOT RUNNING`, 종료 코드 137 | monitor.log, result.txt |

## 3. Root Cause Analysis (원인 분석)

### 수집된 증거를 바탕으로 한 기술적 원인

**메모리 누수로 판단한 근거**
- 로그의 Heap이 25, 50, … 275MB로 한 번도 줄지 않고 일정하게 늘었다(약 8MB/초).
- 관제의 RSS와 `top`의 RES도 함께 늘었다. 숫자만 예약된 것이 아니라 물리 메모리를 실제로 차지했다.
- 따라서 할당한 데이터를 계속 참조해 해제하지 못하는 누수로 추론했다. 소스 코드로 확인한 것은 아니다.

**MemoryGuard의 보호 정책** (로그와 실험으로 추론했다)

| 항목 | 정책 | 근거 |
|---|---|---|
| 종료시키는 주체 | 커널이 아니라 앱 자신(`MemoryGuard`) | 종료 직전 시스템 메모리 사용률은 1.64%, 컨테이너 상한은 1GB로 여유가 있었다. 종료를 알린 로그의 주체가 `[MemoryGuard]`다 |
| 기준 | `MEMORY_LIMIT`(MB)을 한도로 삼는다 | `(275MB >= 256MB)`에서 종료했다 |
| 검사 시점 | 25MB를 **할당한 뒤에** 검사한다. 걸리는 순간에는 이미 한도를 넘어 있을 수 있다 | 한도 256에서 250MB는 통과하고 275MB에서 걸렸다(19MB 초과). 512는 525MB에서 걸렸다(13MB 초과) |
| 한도 256 | SIGKILL로 즉시 종료(종료 코드 137) | `Self-terminating process …`, 2회 모두 137 |
| 한도 512 | 종료하지 않고 캐시를 비운 뒤 계속 실행 | `Memory Usage Reached Limit (525MB). Starting cleanup...`(4절) |

두 동작이 갈리는 경계는 256과 257 사이다. 2026-12-23의 보조 실험에서 한도 257은 같은 275MB에 걸리고도 종료하지 않고 메모리를 비웠다([oom_257](evidence/oom_257)). 앱의 안내 문구 `Recommend Over 256MB`와도 맞는다.

**강제 종료하는 이유**
- 누수는 스스로 멈추지 않는다. 그대로 두면 커널의 OutOfMemory Killer가 나서는데, 커널은 누수와 무관한 프로세스를 고를 수도 있다.
- 그래서 앱이 그 전에 **문제의 프로세스만** 끝내 피해를 그 프로세스 하나로 묶는다.

### 관련 OS 동작 원리

- 프로세스의 메모리는 코드, 데이터, 힙, 스택으로 나뉜다. 실행 중 만든 데이터는 힙에 쌓이며, 참조가 남아 있으면 가비지 컬렉터도 회수하지 못한다.
- 누수를 방치하면 다른 프로세스가 쓸 메모리가 줄고, 커널이 파일 캐시를 비우고 스왑을 쓰면서 시스템 전체가 느려진다. 그래도 부족하면 커널의 OutOfMemory Killer가 프로세스를 골라 죽인다.
- SIGKILL은 프로세스가 가로챌 수 없어 확실히 종료되지만, 저장이나 정리 작업도 하지 못한다.

## 4. Workaround & Verification (조치 및 검증)

### 어떤 환경변수를 어떻게 조정했는가

`MEMORY_LIMIT`을 256에서 **512**로 올렸다(앱이 안내하는 권장값 `Recommend Over 256MB` 이상). 나머지 변수는 그대로 두었다.

```bash
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
./agent-leak-app
```

### Before & After 비교

변경 전 → 변경 후를 한 묶음으로 **2번 반복**했다.

![메모리 추이](evidence/oom.svg)

| 순서 | 구분 | MEMORY_LIMIT | PID | 앱 시작 | 한도에 걸린 순간의 로그 | 생존 시간 | 최대 RSS | 종료 코드 | 원본 |
|---:|---|---:|---:|---|---|---:|---:|---:|---|
| 1 | Before | 256 | 40 | 15:41:06.217 | 15:41:38.725 `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED` | 32.7초 | 263.7MB | 137 | [run1](evidence/oom_mem256_cpu50_run1) |
| 2 | **After** | **512** | 3633 | 15:41:43.939 | 15:42:48.061, 15:43:53.976 `Memory Usage Reached Limit (525MB). Starting cleanup...` | **140초 이상** | 528.1MB | 143(관찰 종료) | [run1](evidence/oom_mem512_cpu50_run1) |
| 3 | Before | 256 | 18616 | 15:44:10.097 | 15:44:42.500 `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED` | 32.6초 | 266.0MB | 137 | [run2](evidence/oom_mem256_cpu50_run2) |
| 4 | **After** | **512** | 22186 | 15:44:47.829 | 15:45:51.984, 15:46:58.141 `Memory Usage Reached Limit (525MB). Starting cleanup...` | **140초 이상** | 517.0MB | 143(관찰 종료) | [run2](evidence/oom_mem512_cpu50_run2) |

**변경 전 로그** ([app.log](evidence/oom_mem256_cpu50_run1/app.log)): 한도를 넘으면 종료한다.

```text
15:41:38,725 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
15:41:38,726 [CRITICAL] [MemoryGuard] Self-terminating process 40 to prevent system instability.
>>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<
```

**변경 후 로그** ([app.log](evidence/oom_mem512_cpu50_run1/app.log)): 한도를 넘으면 메모리를 비우고 계속 실행한다.

```text
15:42:48,061 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
15:42:48,070 [INFO] [System] Memory Cache Flushed. Process Stabilized.
```

같은 순간 관제에서도 RSS가 516.7MB에서 16.7MB로 떨어졌다([monitor.log](evidence/oom_mem512_cpu50_run1/monitor.log)).

```text
[15:42:47] PID:3633 RSS:516.7MB
[15:42:49] PID:3633 RSS:16.7MB
[15:42:49] RESOLVED:MEM_HIGH PID:3633
```

이 정리는 약 66초 간격으로 회차마다 2번 일어났다. 한도를 올려 시간만 번 것이 아니라, 한도를 넘었을 때의 동작이 "종료"에서 "정리 후 계속"으로 바뀌었다. 다만 140초까지만 관찰했으므로 그 뒤의 안정성은 확인하지 않았다.

### 근본적 해결을 위한 추가 제안

- 쌓인 데이터를 한도 도달 전에 주기적으로 해제하거나, 최대 크기가 정해진 캐시(LRU 등)로 바꾼다.
- 할당하기 **전에** 한도를 검사한다. 지금은 할당한 뒤에 검사해 한도를 최대 25MB 가까이 넘는다.
- 권장값보다 낮은 `MEMORY_LIMIT`은 경고에 그치지 말고 부팅 단계에서 막는다.
- 한도의 80% 같은 지점에서 미리 경고해 대응할 시간을 확보한다(`monitor.sh`의 `MEM_HIGH`, `MEM_GROWTH` 경보가 이 역할을 한다).

---

<a id="report-2"></a>

# 리포트 2. CPU 과점유

**[Bug] CPU 과점유 - CpuWorker 부하가 50%를 넘어 Watchdog이 프로세스를 SIGTERM으로 종료**

## 1. Description (현상 설명)

**어떤 현상이 발생했는가?**
- CpuWorker의 부하(`Current Load`)가 5%에서 약 3.1초마다 오르다가, 50%를 넘는 순간 `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`과 함께 프로세스가 종료된다.
- 종료 코드는 143(128 + 15), 즉 SIGTERM으로 종료됐다. 생존 시간은 39.7초였다.

**언제, 어떤 조건에서 발생했는가?**
- 조건: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=100`, `MULTI_THREAD_ENABLE=false`
- 실행: 2026-12-31 15:41:06에 시작, 15:41:45에 종료(PID 38, [cpu_mem512_cpu100_run1](evidence/cpu_mem512_cpu100_run1))
- 재현 경로: [docs/walkthrough.md 3단계](docs/walkthrough.md#step-3). 부하가 오르는 폭이 매번 달라 생존 시간도 실행마다 다르다.

## 2. Evidence & Logs (증거 자료)

### 2-1. monitor.sh 관제 로그

([monitor.log](evidence/cpu_mem512_cpu100_run1/monitor.log) 발췌, 일부 항목 생략) 처음부터 끝까지 같은 PID 38을 기록했다.

```text
[15:41:12] PID:38 CPU:0.5% SYS_CPU:8.2% RSS:17.9MB THR:1 STATE:S CPU_MAX:11.5% LOAD:11.87%
[15:41:24] PID:38 CPU:1.5% SYS_CPU:8.7% RSS:17.9MB THR:1 STATE:S CPU_MAX:27.1% LOAD:29.29%
[15:41:38] PID:38 CPU:1.5% SYS_CPU:7.5% RSS:13.9MB THR:1 STATE:S CPU_MAX:32.5% LOAD:34.47%
[15:41:44] PID:38 CPU:2.0% SYS_CPU:7.9% RSS:13.9MB THR:1 STATE:S CPU_MAX:39.3% LOAD:41.69%
[15:41:45] PID:38 NOT RUNNING
```

- `LOAD`는 앱 로그의 마지막 `Current Load`, `CPU`는 2초 평균, `CPU_MAX`는 그 2초를 0.1초 칸으로 나눠 잰 값 중 최댓값이다.
- 2초 평균 `CPU`는 최대 2.0%였지만, `CPU_MAX`는 11.5%에서 39.3%까지 올랐다. 앱이 약 3.1초마다 한 번, 0.1초 안에 CPU를 몰아 쓰기 때문이다(2-3).
- 시스템 전체(`SYS_CPU`)는 5.4~8.7% 사이에 머물렀고 앱의 부하를 따라 오르지 않았다. 시스템 전체가 아니라 이 프로세스의 부하가 오른 것이다. (다른 두 장애의 컨테이너를 동시에 실행한 값이 포함되어 있다.)

### 2-2. 프로그램 실행 로그 핵심 구간

([app.log](evidence/cpu_mem512_cpu100_run1/app.log)) 마지막 줄들

```text
15:41:39,422 [INFO] [CpuWorker] Current Load: 38.17%
15:41:42,541 [INFO] [CpuWorker] Current Load: 41.69%
15:41:45,658 [INFO] [CpuWorker] Current Load: 50.58%
15:41:45,759 [CRITICAL] [CpuWorker] CPU Threshold Violated! (50.58000000000001%).
>>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<
Terminated
```

종료 코드는 143이었다([result.txt](evidence/cpu_mem512_cpu100_run1/result.txt)).

### 2-3. 시스템 도구(top) 출력과 급상승 구간

① **급상승 순간** ([top.log](evidence/cpu_mem512_cpu100_run1/top.log)) 화면 간격을 0.1초로 줄여 기록했다.

```bash
# -b 글자로 출력  -d 0.1 화면 간격(초)  -n 최대 횟수  -p 대상 프로세스
top -b -d 0.1 -n 3000 -p 38 | grep --line-buffered -E "^top|agent-l" > top.log
```

종료 직전 1초를 0.1초 칸 10개로 펼치면, 0%이던 CPU가 마지막 칸에서 갑자기 50%로 뛴다.

```text
0.1초 칸       1     2     3     4     5     6     7     8     9    10
%CPU         0.0   0.0   0.0   0.0   0.0   0.0   0.0   0.0   0.0  50.0   ← 급상승
TIME+(누적) 0.37  0.37  0.37  0.37  0.37  0.37  0.37  0.37  0.37  0.42   ← 이 칸에서만 0.05초 늘었다
```

그 마지막 줄의 원본이다. 같은 순간 앱 로그는 `Current Load: 50.58%`였다.

```text
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
     38 agent     30  10   24180  14232   5660 S  50.0   0.1   0:00.42 agent-l+
```

**1초 이상의 평균으로는 보이지 않는다.** 같은 0.05초를 0.1초로 나누면 50%지만, 1초로 나누면 5%다. 2-1에서 2초 평균 `CPU`가 최대 2.0%였던 이유다.

② **부하가 오르는 과정** 같은 실행의 앱 로그, `top`, 0.1초 실측을 나란히 놓았다. 실측은 [`bin/cpu_burst.sh`](bin/cpu_burst.sh)가 커널의 나노초 단위 CPU 시간(`/proc/PID/task/*/schedstat`)으로 잰 값이다([burst.log](evidence/cpu_mem512_cpu100_run1/burst.log)).

| 앱 로그 시각 | 앱이 기록한 Current Load | `top -d 0.1` %CPU | 0.1초 실측 CPU |
|---|---:|---:|---:|
| 15:41:08.256 | 5.00% | 10.0 | 5.3% |
| 15:41:11.367 | 11.87% | 10.0 | 12.1% |
| 15:41:14.483 | 15.97% | 20.0 | 16.0% (13.6 + 2.4) |
| 15:41:17.601 | 18.38% | 20.0 | 18.1% |
| 15:41:20.719 | 25.19% | 20.0 | 24.8% (17.7 + 7.1) |
| 15:41:23.838 | 29.29% | 30.0 | 28.8% |
| 15:41:26.955 | 30.16% | 30.0 | 29.6% |
| 15:41:30.074 | 32.88% | 30.0 | 30.8% (1.6 + 29.2) |
| 15:41:33.191 | 32.90% | 40.0 (10.0 + 30.0) | 32.2% |
| 15:41:36.304 | 34.47% | 30.0 (20.0 + 10.0) | 33.9% (24.6 + 9.3) |
| 15:41:39.422 | 38.17% | 40.0 | 37.1% |
| 15:41:42.541 | 41.69% | 40.0 | 41.0% |
| 15:41:45.658 | **50.58%** → Watchdog 종료 | **50.0** | 11.8%까지만 기록(측정 중 종료) |

- 작업이 0.1초 칸 두 개에 걸치면 값이 나뉘어 찍히므로, 괄호처럼 이웃한 두 값을 더했다.
- `top`이 10% 단위로만 나오는 것은 커널이 `/proc/PID/stat`에 CPU 시간을 0.01초(1틱) 단위로 적기 때문이다. 0.1초 칸에서 0.01초는 10%다.
- 나노초 단위 실측은 끝까지 잰 12번 모두 앱이 기록한 부하와 2.1%p 안에서 일치했다. 앱의 `Current Load`가 실제 CPU 사용량이라는 뜻이다.

### 2-4. 시각 순서

| 시각 | PID 38의 상태 | 출처 |
|---|---|---|
| 15:41:06.246 | 앱 시작(`Agent listening at port 15034`) | app.log |
| 15:41:08.256 | Current Load 5.00%, 상승 시작 | app.log |
| 15:41:42.541 | Current Load 41.69% | app.log, monitor.log |
| 15:41:45.658 | Current Load 50.58%, 기준 50% 초과 | app.log |
| 15:41:45.759 | `CPU Threshold Violated` → `WATCHDOG … (SIGTERM)` | app.log |
| 15:41:45 | `PID:38 NOT RUNNING`, 종료 코드 143 | monitor.log, result.txt |

부하가 41.69%에서 50.58%로 한 번에 올라, 45%를 기준으로 하는 관제의 `CPU_HIGH` 경보는 울리지 않았다([4.1 관제 개선](docs/operations.md#ops-4-1)).

## 3. Root Cause Analysis (원인 분석)

### 수집된 증거를 바탕으로 한 기술적 원인

`CPU_MAX_OCCUPY`는 CpuWorker가 부하를 어디까지 올릴지 정하는 값이고, Watchdog의 기준은 이와 별개로 **50%에 고정**되어 있는 것으로 보인다.

| CPU_MAX_OCCUPY | 관찰한 부하 | 해석 |
|---:|---|---|
| 100 | 50.58%에서 종료 | 설정값 100에 한참 못 미쳤는데 종료됐다 |
| 50 | 50.00%에서 스스로 낮춤 | 초과하지 않아 종료되지 않았다 |

2026-12-23의 보조 실험에서 51로 설정했을 때도 51에 닿기 전인 50.64%에서 종료됐다([cpu_51](evidence/cpu_51)). 상한을 50보다 크게 잡으면 부하가 스스로 멈추기 전에 Watchdog 기준을 먼저 넘는다. 앱도 부팅 때 `WARNING: Recommend Under 50%`로 알린다.

**오류가 아닌 보호 조치였다는 근거**
- 예외나 비정상 종료(segfault 등)의 흔적이 없고, `CPU Threshold Violated` 판정 → `WATCHDOG` 종료 안내 → SIGTERM 순서로 진행됐다.
- 종료 코드 143이 안내 문구의 SIGTERM과 일치한다.
- 50%를 넘긴 첫 측정에서만 발동했고, 그 전의 12번(최대 41.69%)에는 발동하지 않았다.

### 관련 OS 동작 원리

- CPU 스케줄러는 실행할 준비가 된 프로세스들에 CPU 시간을 나눠 준다. 한 프로세스가 CPU를 계속 차지하면 다른 프로세스가 차례를 기다리는 시간(실행 큐 대기)이 길어져 시스템 전체의 응답이 느려진다.
- Watchdog은 기준을 넘긴 프로세스를 끝내 이를 예방한다. SIGTERM은 SIGKILL과 달리 프로세스가 받아서 정리할 기회가 있는 신호다.
- 이 앱은 `nice=10`으로 우선순위도 낮춰 두었다(`top`의 NI 열). CPU가 부족할 때 다른 프로세스에 양보한다.

## 4. Workaround & Verification (조치 및 검증)

### 어떤 환경변수를 어떻게 조정했는가

`CPU_MAX_OCCUPY`를 100에서 **50**으로 낮췄다(앱이 안내하는 권장값 `Recommend Under 50%`). 나머지 변수는 그대로 두었다.

```bash
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
./agent-leak-app
```

### Before & After 비교

![CPU 부하 추이](evidence/cpu.svg)

| | Before (100) | After (50) |
|---|---|---|
| 생존 시간 | 39.7초 | 140초 이상(관찰 종료) |
| 부하의 변화 | 50%를 넘을 때까지 상승 | 5~50% 사이를 반복 |
| `CPU Threshold Violated` | 1번 | 없음 |
| 종료 | Watchdog의 SIGTERM(143) | 관찰자의 SIGTERM(143) |
| 원본 | [cpu_mem512_cpu100_run1](evidence/cpu_mem512_cpu100_run1) | [cpu_mem512_cpu50_run1](evidence/cpu_mem512_cpu50_run1) |

**변경 전 로그** ([app.log](evidence/cpu_mem512_cpu100_run1/app.log)): 50%를 넘어 종료된다.

```text
15:41:45,658 [INFO] [CpuWorker] Current Load: 50.58%
15:41:45,759 [CRITICAL] [CpuWorker] CPU Threshold Violated! (50.58000000000001%).
>>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<
```

**변경 후 로그** ([app.log](evidence/cpu_mem512_cpu50_run1/app.log)): 50%에 닿으면 스스로 부하를 낮춘다. 140초 동안 2번 반복했다.

```text
15:42:17,906 [INFO] [CpuWorker] Peak reached (50.00%). Starting cooldown...
15:42:49,063 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
```

After에서는 MemoryWorker도 함께 돌아, 프로세스 전체의 `CPU_MAX`가 67.9%까지 오른 순간이 있었지만 종료되지 않았다([monitor.log](evidence/cpu_mem512_cpu50_run1/monitor.log)). Watchdog이 보는 값은 프로세스 전체가 아니라 CpuWorker의 부하로 추정된다.

### 근본적 해결을 위한 추가 제안

- 무거운 계산을 작게 나누고 사이에 쉬게 하거나, 작업량 제한(rate limit)을 둔다.
- `CPU_MAX_OCCUPY`가 Watchdog 기준을 넘지 못하게 부팅 단계에서 막는다.
- 1초 이상의 평균만 보는 관제는 짧은 급상승을 놓친다. 순간 최댓값도 수집한다(`monitor.sh`의 `CPU_MAX`).

---

<a id="report-3"></a>

# 리포트 3. Deadlock

**[Bug] Deadlock - 두 스레드가 서로의 락을 기다려 프로세스가 살아 있는 채로 무응답**

## 1. Description (현상 설명)

**어떤 현상이 발생했는가?**
- 앱 시작 약 9초 뒤(두 스레드가 락을 하나씩 잡고 2초 뒤) `Status: BLOCKED` 로그를 끝으로 모든 출력이 멈춘다.
- 프로세스는 그대로 살아 있고, 오류 메시지도 종료도 없다. CPU 사용률은 0%다.
- 실행 후 60초까지 지켜봐도 풀리지 않아 직접 종료시켰다.

**언제, 어떤 조건에서 발생했는가?**
- 조건: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=true`
- 실행: 2026-12-31 15:41:06에 시작, 15:41:15에 멈춤, 15:42:06에 관찰을 마치고 직접 종료(PID 39, [deadlock_mem512_cpu50_multitrue_run1](evidence/deadlock_mem512_cpu50_multitrue_run1))
- 재현 경로: [docs/walkthrough.md 4단계](docs/walkthrough.md#step-4)

## 2. Evidence & Logs (증거 자료)

### 2-1. monitor.sh 관제 로그

([monitor.log](evidence/deadlock_mem512_cpu50_multitrue_run1/monitor.log) 발췌, 일부 항목 생략) 멈춘 뒤 `CPU`는 계속 0.0%이고, 앱 로그가 마지막으로 쓰인 뒤 지난 시간(`LOG_IDLE`)만 커진다. 멈추고 약 11초 뒤 `HANG` 경보가 울렸다.

```text
[15:41:16] PID:39 CPU:0.0% RSS:18.0MB THR:3 STATE:S LOG_IDLE:1s
[15:41:24] PID:39 CPU:0.0% RSS:18.0MB THR:3 STATE:S LOG_IDLE:9s
[15:41:26] ALERT:HANG PID:39 LOG_IDLE:11s, no context switch for 10s
[15:41:36] PID:39 CPU:0.0% RSS:12.8MB THR:3 STATE:S LOG_IDLE:21s
[15:42:04] PID:39 CPU:0.0% RSS:12.8MB THR:3 STATE:S LOG_IDLE:49s
[15:42:06] PID:39 NOT RUNNING
```

15:41:34에 RSS가 18.4MB에서 12.8MB로 한 번 줄고 그 뒤로는 그대로다. 앱이 움직인 것이 아니라 커널이 프로그램 파일의 캐시를 회수한 것으로 보인다. `top -H`의 RES는 18,440 → 13,104KiB로 줄었지만, 파일에서 온 부분(SHR 9,816 → 4,480KiB)을 빼면 앱이 만든 데이터는 두 번 모두 **8,624KiB로 같다**.

### 2-2. 프로그램 실행 로그 핵심 구간

([app.log](evidence/deadlock_mem512_cpu50_multitrue_run1/app.log) 발췌) 마지막 로그 지점. 이후 앱은 아무것도 기록하지 않았다.

```text
15:41:13,295 [INFO] [AgentWorker][Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
15:41:13,296 [INFO] [AgentWorker][Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
15:41:15,306 [INFO] [AgentWorker][Worker-Thread-1] Need resource [Socket_Pool_B] to finish job.
15:41:15,307 [INFO] [AgentWorker][Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
15:41:15,307 [INFO] [AgentWorker][Worker-Thread-2] Need resource [Shared_Memory_A] to write logs.
15:41:15,307 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
```

### 2-3. 시스템 도구(ps, top) 출력

①~③은 멈추고 39초 뒤(15:41:54)부터 받은 [snapshot.txt](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt)다.

**① 프로세스는 살아 있다** (`ps -ef | grep agent-leak-app`)

```text
agent         29      27  0 15:41 pts/0    00:00:00 ./agent-leak-app
agent         39      29  0 15:41 pts/0    00:00:00 ./agent-leak-app
```

29는 압축을 푸는 부모, 39는 실제로 일하는 자식 프로세스다. 자식 하나 안에 스레드 3개(메인 1개, 워커 2개)가 있다.

**② CPU를 쓰지 않는다** (`top -H -p 39`, 스레드별)

```text
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
     39 agent     30  10  170620  13104   4480 S   0.0   0.1   0:00.05 agent-l+
    810 agent     30  10  170620  13104   4480 S   0.0   0.1   0:00.00 agent-l+
    811 agent     30  10  170620  13104   4480 S   0.0   0.1   0:00.00 agent-l+
```

**③ 10초 동안 어떤 스레드도 실행되지 않았다** (`ps -L`과 `/proc/PID/task/*/status`의 문맥 전환 횟수)

| 스레드(TID) | 잠든 위치(WCHAN) | 자발적 전환 15:41:54 → 15:42:04 | 비자발적 전환 |
|---|---|---|---|
| 39 (메인) | `futex_wait` | 18 → 18 | 2 → 2 |
| 810 (워커) | `futex_wait` | 4 → 4 | 2 → 2 |
| 811 (워커) | `futex_wait` | 7 → 7 | 2 → 2 |

- `futex_wait`는 락이 풀리기를 기다리며 커널 안에서 잠든 상태다.
- 문맥 전환 수는 스레드가 CPU를 받았다가 내려올 때마다 늘어나는 누적값이다. 그대로라는 것은 10초 동안 아무도 깨어나지 않았다는 뜻이다.
- 같은 10초 동안 `VmRSS`도 13,104kB로 같았다.

**④ 보조 증거: 스레드 스택** ([hang_snapshot.txt](evidence/deadlock_mem512_cpu50_multitrue_run1/hang_snapshot.txt), `HANG` 경보가 15:41:26에 자동 저장. 일부 줄 생략)

```text
Thread 39 (idle): "MainThread"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
    join (threading.py:1096)
Thread 810 (idle): "Worker-Thread-1"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
Thread 811 (idle): "Worker-Thread-2"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
```

- 두 워커가 모두 **락을 얻는 함수 안에서** 멈춰 있고, 메인은 `join`으로 워커가 끝나기를 기다린다. ③의 `futex_wait`가 락 대기라는 것과 일치한다.
- 스택은 리눅스 표준 명령이 아닌 `py-spy`로 받았다. ①~③의 표준 명령과 앱 로그만으로도 결론은 같다. 실행 중인 프로세스의 상태를 읽었을 뿐, 바이너리를 수정하거나 디컴파일하지 않았다.

### 2-4. 시각 순서

| 시각 | PID 39의 상태 | 출처 |
|---|---|---|
| 15:41:06.284 | 앱 시작(`Agent listening at port 15034`) | app.log |
| 15:41:13.295 | Thread-1이 `Shared_Memory_A`를 잡음 | app.log |
| 15:41:13.296 | Thread-2가 `Socket_Pool_B`를 잡음 | app.log |
| 15:41:15.307 | 두 스레드가 서로의 락을 기다림(`Status: BLOCKED`). 이후 로그 없음 | app.log |
| 15:41:26 | `ALERT:HANG`(`LOG_IDLE:11s`, 10초간 문맥 전환 없음) | monitor.log |
| 15:41:54 → 15:42:04 | 스레드 3개 모두 `futex_wait`, 문맥 전환 수 변화 없음 | snapshot.txt |
| 15:42:06 | 관찰을 마치고 `kill -TERM`, 종료 코드 143 | monitor.log, result.txt |

## 3. Root Cause Analysis (원인 분석)

### 수집된 증거를 바탕으로 한 기술적 원인

로그(2-2)에서 각 스레드가 가진 것과 기다리는 것을 정리하면 원이 만들어진다.

```text
Worker-Thread-1 ──기다림──▶ Socket_Pool_B
      ▲                          │
   보유 중                     보유 중
      │                          ▼
Shared_Memory_A ◀──기다림── Worker-Thread-2
```

Thread-1이 끝나야 A가 풀리고, A가 풀려야 Thread-2가 끝나고, Thread-2가 끝나야 B가 풀리고, B가 풀려야 Thread-1이 끝난다. 누구도 먼저 끝날 수 없다.

**교착상태 4대 조건이 모두 성립한다**

| 조건 | 의미 | 근거 |
|---|---|---|
| 상호 배제 | 자원을 한 번에 하나만 쓴다 | `Strict resource locking is enabled`, 상대가 가진 락을 얻지 못함 |
| 점유 대기 | 가진 채로 다른 것을 기다린다 | `LOCK ACQUIRED … (Holding...)` 뒤 `WAITING for …` |
| 비선점 | 남의 자원을 빼앗을 수 없다 | 멈춘 뒤 약 50초 동안 락이 회수되지 않음 |
| 순환 대기 | 기다림이 원을 이룬다 | T1 → B → T2 → A → T1 |

### 관련 OS 동작 원리

- 스케줄러가 CPU를 나눠 주는 대상은 **실행할 준비가 된 스레드**뿐이다. 락을 기다리는 스레드는 실행 큐에서 빠져 잠들고(`futex_wait`), 락을 쥔 스레드가 풀어 줘야 다시 깨어난다. 여기서는 깨워 줄 스레드도 잠들어 있어 아무도 깨어나지 않는다.
- 그래서 CPU는 0%, 상태는 `S`(잠듦), 문맥 전환 수는 그대로다. 프로세스는 살아 있으므로 "프로세스가 있는가"만 보는 점검으로는 잡히지 않는다.
- 정상 실행에서도 스레드는 대부분 잠들어 있다. 차이는 **무엇을 기다리느냐**다. 정상 워커는 제한 시간이 끝나면 커널이 깨우는 `do_select`에서, Deadlock 워커는 상대가 쥔 락(`futex_wait`)에서 잠든다(4절의 비교 표).
- 식사하는 철학자들 문제에서 모두가 왼쪽 포크를 든 채 오른쪽 포크를 기다리는 상황과 같다.

<a id="report-3-workaround"></a>

## 4. Workaround & Verification (조치 및 검증)

### 어떤 환경변수를 어떻게 조정했는가

멈춘 프로세스를 `kill -TERM`으로 종료하고(종료 코드 143), `MULTI_THREAD_ENABLE`을 **false**로 바꿔 다시 실행했다. 그러면 서로의 락을 엇갈려 잡는 Worker-Thread 2개가 실행되지 않아 순환 대기가 생기지 않는다. 락 순서 자체를 고친 것이 아니므로 임시 조치다.

```bash
pkill -TERM -x agent-leak-app
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
./agent-leak-app
```

### Before & After 비교

![로그 정체 시간](evidence/deadlock.svg)

| | Before (true) | After (false) |
|---|---|---|
| 작업 진행 | 약 9초 뒤 멈춤 | 140초 동안 계속 |
| 마지막 로그 이후 시간(`LOG_IDLE`) | 49초까지 계속 증가(관찰 종료) | 최대 3초 |
| 스레드 | 3개(메인, 락을 잡는 워커 2개) | 3개(메인, 메모리 작업, CPU 작업) |
| 워커가 잠든 위치 | `futex_wait`(락 대기) | `do_select`(제한 시간 대기) |
| 10초간 워커의 자발적 문맥 전환 | 4 → 4, 7 → 7 | 50 → 53, 144 → 155 |
| `HANG` 경보 | 울림 | 없음 |
| 원본 | [deadlock_mem512_cpu50_multitrue_run1](evidence/deadlock_mem512_cpu50_multitrue_run1) | [deadlock_mem512_cpu50_multifalse_run1](evidence/deadlock_mem512_cpu50_multifalse_run1) |

**변경 전 로그** ([app.log](evidence/deadlock_mem512_cpu50_multitrue_run1/app.log)): 이 줄을 끝으로 멈춘다.

```text
15:41:15,307 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
```

**변경 후 로그** ([app.log](evidence/deadlock_mem512_cpu50_multifalse_run1/app.log)): `BLOCKED` 없이 작업이 이어진다.

```text
15:42:11,844 [INFO] >>> Scenario Selected: [Healthy System Monitoring]
15:44:19,728 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
15:44:19,735 [INFO] [System] Memory Cache Flushed. Process Stabilized.
```

### 근본적 해결을 위한 추가 제안

- 모든 스레드가 **같은 순서(A → B)로** 락을 잡게 한다. 순환 대기가 원천적으로 사라진다.
- 락에 제한 시간을 두고(`lock.acquire(timeout=5)`), 실패하면 가진 락을 놓고 재시도한다.

```python
import threading, time, random

LOCK_A = threading.Lock()   # Shared_Memory_A
LOCK_B = threading.Lock()   # Socket_Pool_B

# ① 순서 고정: 어느 스레드든 A → B 순서로만 잡는다. with 는 블록을 나갈 때(예외가 나도) 락을 놓는다.
def worker():
    with LOCK_A:
        with LOCK_B:
            ...  # 두 자원을 함께 쓰는 작업

# ② 제한 시간: 둘째 락을 5초 안에 못 얻으면 쥔 락까지 놓고, 잠깐 쉰 뒤 다시 시도한다(점유 대기를 깬다).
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

두 방식을 각각 두 스레드로 돌려 확인했다. ①은 2만 번씩, ②는 일부러 한 스레드는 A → B, 다른 스레드는 B → A로 잡게 하고(제한 시간 0.05초) 2천 번씩 실행했다. 둘 다 멈추지 않고 끝났다.

- 프로세스가 살아 있어 일반적인 생존 점검으로는 잡히지 않는다. 그래서 `monitor.sh`에 `LOG_IDLE`과 문맥 전환 수가 함께 10초 넘게 멈추면 알리고 스택까지 저장하는 `HANG` 경보를 넣었다([4.1 관제 개선](docs/operations.md#ops-4-1)).

---

## 더 보기

| 내용 | 위치 |
|---|---|
| 직접 재현하는 절차(0~7단계), 스케줄링 알고리즘 추론(보너스) | [docs/walkthrough.md](docs/walkthrough.md) |
| 평가 항목별 충족 위치와 확인 명령 | [docs/requirements.md](docs/requirements.md) |
| 핵심 질문과 답변 | [docs/qna.md](docs/qna.md) |
| 관제 개선, 심각도, 동시 장애, 회고 | [docs/operations.md](docs/operations.md) |
| 환경, 기록 파일, 명령어 | [docs/appendix.md](docs/appendix.md) |
| 분석의 한계 | [docs/limitations.md](docs/limitations.md) |
