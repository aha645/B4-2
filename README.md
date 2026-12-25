# B4-2 시스템 장애 분석 및 이슈 리포트

제공 앱 `agent-leak-app-x86`을 Docker 컨테이너(Ubuntu 22.04)에서 실행해 세 가지 장애(OutOfMemory, CPU 과점유, Deadlock)를 재현하고, 관제 데이터와 로그를 근거로 원인을 분석한 GitHub Issue 형태의 리포트다.

- 수치와 로그는 2026-12-23에 [`bin/monitor.sh`](bin/monitor.sh)로 모든 실험(31회)을 실행해 얻었다. 원본 기록은 [evidence/](evidence/)에 있다.
- 실행 환경: Docker 컨테이너(Ubuntu 22.04), 메모리 상한 1GB, CPU 한도 2코어(`cpus: 2`)
- 직접 재현하는 절차는 [docs/walkthrough.md 1부](docs/walkthrough.md#part-1)에 있다. 질문과 답변, 운영 개선, 부록, 한계는 [docs/](docs/)에 있다.

<a id="deliverables"></a>

## 최종 결과물

| 결과물 | 위치 |
|---|---|
| 시스템 장애 분석 및 이슈 리포트 3건 | [리포트 1. OutOfMemory](#리포트-1-outofmemory) · [리포트 2. CPU 과점유](#리포트-2-cpu-과점유) · [리포트 3. Deadlock](#리포트-3-deadlock) |
| 이슈 리포트 마크다운 템플릿 | [아래](#이슈-리포트-마크다운-템플릿). 세 리포트 모두 이 구조를 그대로 따른다 |
| 케이스별 필수 증거 최소 요건 | [아래 표](#케이스별-필수-증거-최소-요건). 요건마다 리포트의 위치와 원본 파일을 적었다 |

**리포트의 필수 포함 항목과 위치** (세 리포트 공통)

| 필수 포함 항목 | 리포트의 절 |
|---|---|
| 발생 현상: 장애가 어떻게 관측되었는지 | 1. Description |
| 재현 경로 및 증거: 로그, 명령어 출력 등 객관적 증거 | 1절의 "재현 경로", 2. Evidence & Logs |
| 근본 원인: 장애의 기술적 원인 | 3. Root Cause Analysis |
| 조치 내용: 환경변수 조정 등 임시 조치와 그 결과 | 4절의 "어떤 환경변수를 어떻게 조정했는가" |
| 결과 확인: 조치 후 Before & After 비교 | 4절의 "Before & After 비교" |

**세 장애 요약** – 기준 조건(`MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`)에서 변수 하나만 바꿨다.

| 장애 | 바꾼 변수 | Before | After(기준 조건) | 대표 PID |
|---|---|---|---|---|
| OutOfMemory | `MEMORY_LIMIT` 256 → 512 | 3회 모두 32.7초에 강제 종료(137) | 600초 이상 계속 실행 | 49826 |
| CPU 과점유 | `CPU_MAX_OCCUPY` 100 → 50 | 21.1 / 30.5 / 33.6초에 Watchdog 종료(143) | 600초 이상 계속 실행 | 68186 |
| Deadlock | `MULTI_THREAD_ENABLE` true → false | 3회 모두 약 9초 뒤 멈춤, 프로세스는 남음 | 600초 이상 로그 계속 기록 | 92278 |

After의 600초는 관찰을 마친 시간이다. 앱이 끝난 것이 아니라 관찰 후 직접 종료시켰다.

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

각 리포트의 2절은 템플릿의 세 항목을 **2-1 관제 로그, 2-2 실행 로그, 2-3 시스템 도구 출력**으로 나눠 담고, **2-4**에 대표 실행의 시각 순서, **2-5**에 3회 반복 실행의 회차별 기록(시작 설정, 종료 로그, 생존 시간, 종료 코드)을 정리했다.

<a id="minimum-evidence"></a>

### 케이스별 필수 증거 최소 요건

| 케이스 | 최소 요건 | 리포트 위치 | 핵심 증거 | 원본 |
|---|---|---|---|---|
| OutOfMemory | monitor.sh 결과(메모리 상승 수치) | 리포트 1의 2-1 | PID 49826의 RSS가 2초마다 늘어 13.9MB → 263.9MB | [monitor.log](evidence/oom_256_run1/monitor.log) |
| | 종료 직전/직후 실행 로그 | 리포트 1의 2-2 | `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED` → `Killed`, 종료 코드 137 | [app.log](evidence/oom_256_run1/app.log) |
| | `MEMORY_LIMIT` 변경 전후 비교(최소 2회 실행) | 리포트 1의 2-5, 4절 | 256으로 3회 모두 32.7초에 종료, 512로 600초 이상 실행(100, 257도 비교) | [result.txt](evidence/oom_256_run1/result.txt), [정상 조건](evidence/healthy/result.txt) |
| CPU | CPU 사용률 급상승 구간(top/ps/관제) | 리포트 2의 2-1, 2-3 | 관제 `CPU_MAX` 39.2%, `top -d 0.1` 60.0%, 0.1초 실측 54.1% | [monitor.log](evidence/cpu_100_run1/monitor.log), [top.log](evidence/manual_cpu_run1/top.log), [burst.log](evidence/cpu_burst_100/burst.log) |
| | 종료 로그(`WATCHDOG… SIGTERM`) | 리포트 2의 2-2 | `CPU Threshold Violated! (50.63%)` → `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`, 종료 코드 143 | [app.log](evidence/cpu_100_run1/app.log) |
| | `CPU_MAX_OCCUPY` 변경 전후 비교 | 리포트 2의 2-5, 4절 | 100으로 3회 21.1 / 30.5 / 33.6초에 종료, 50으로 600초 이상 실행 | [result.txt](evidence/cpu_100_run1/result.txt), [정상 조건](evidence/healthy/result.txt) |
| Deadlock | PID 존재 증거(`ps -ef \| grep …`) | 리포트 3의 2-3 ① | 멈추고 171초 뒤에도 PID 92278이 살아 있음 | [snapshot.txt](evidence/deadlock_run1/snapshot.txt) |
| | CPU/MEM 변화 정체 증거(`top -H`, `ps -L`) | 리포트 3의 2-1, 2-3 ②③ | 스레드 3개 모두 `%CPU 0.0`, `futex_wait_queue`, 10초 동안 문맥 전환 13 / 18 / 26 그대로, RSS 14.0~14.1MB | [snapshot.txt](evidence/deadlock_run1/snapshot.txt), [monitor.log](evidence/deadlock_run1/monitor.log) |
| | 마지막 로그 지점(`WAITING… BLOCKED`) | 리포트 3의 2-2 | `18:57:05,758` 두 스레드의 `WAITING for … (Status: BLOCKED)` 뒤 로그 없음 | [app.log](evidence/deadlock_run1/app.log) |
| | 스레드/락 대기 추론 근거 | 리포트 3의 2-3 ④, 3절 | 두 워커가 락 획득 함수에서 멈춘 스택, 순환 대기 그림, 교착상태 4대 조건 | [hang_snapshot.txt](evidence/deadlock_run1/hang_snapshot.txt) |

---

<a id="report-1"></a>

# 리포트 1. OutOfMemory

**[Bug] OutOfMemory - 메모리가 해제되지 않고 쌓여 약 33초 만에 MemoryGuard가 프로세스를 강제 종료**

## 1. Description (현상 설명)

**어떤 현상이 발생했는가?**
- 앱의 메모리(RSS)가 3초마다 약 25MB씩 늘다가, 약 33초 뒤 `SELF-TERMINATED (Memory Limit Exceeded)`를 남기고 프로세스가 사라진다.
- 종료 코드는 137(128 + 9), 즉 SIGKILL로 강제 종료됐다.
- 사용자의 조작 없이 매번 발생했고, 3회의 생존 시간은 모두 32.7초였다(회차별 기록은 2-5).

**언제, 어떤 조건에서 발생했는가?**
- 조건: `MEMORY_LIMIT=256`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`
- 대표 실행: 2026-12-23 18:48:09에 시작, 18:48:41에 종료(PID 49826)
- 재현 경로: [docs/walkthrough.md 2단계](docs/walkthrough.md#step-2). 관제(`monitor.sh`)를 먼저 켜고, 위 조건으로 앱을 실행한다.

## 2. Evidence & Logs (증거 자료)

### 2-1. monitor.sh 관제 로그

([monitor.log](evidence/oom_256_run1/monitor.log) 발췌) PID 49826의 RSS만 13.9MB에서 263.9MB로 늘고, CPU는 0~2.5%에 머문다. 종료 전에 관제가 경보를 두 번 남겼다.

```text
[18:48:11] PID:49826 CPU:2.5% MEM:0.02% RSS:13.9MB   STATE:S
[18:48:19] PID:49826 CPU:1.5% MEM:0.14% RSS:88.9MB   STATE:S
[18:48:19] ALERT:MEM_GROWTH PID:49826 RSS rising for 5 samples (13MB -> 88MB)
[18:48:27] PID:49826 CPU:1.0% MEM:0.26% RSS:163.9MB  STATE:S
[18:48:33] PID:49826 CPU:1.0% MEM:0.33% RSS:213.9MB  STATE:S
[18:48:33] ALERT:MEM_HIGH PID:49826 RSS:213.9MB >= 80% of MEMORY_LIMIT 256MB
[18:48:39] PID:49826 CPU:1.0% MEM:0.41% RSS:263.9MB  STATE:S
[18:48:41] PID:49826 NOT RUNNING
```

`MEM`은 호스트 전체 메모리(약 64GB) 대비 비율이라 작게 나온다. 관제는 2초 간격이라 종료 직전의 마지막 25MB는 기록되지 않았다.

### 2-2. 프로그램 실행 로그 핵심 구간

([app.log](evidence/oom_256_run1/app.log)) 종료 직전과 직후

```text
18:48:38,797 [INFO] [MemoryWorker] Current Heap: 250MB
18:48:41,834 [INFO] [MemoryWorker] Current Heap: 275MB
18:48:41,835 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
18:48:41,835 [CRITICAL] [MemoryGuard] Self-terminating process 49826 to prevent system instability.
>>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<
Killed
```

종료 코드는 137이었다([result.txt](evidence/oom_256_run1/result.txt)). 로그의 `Self-terminating process 49826`과 관제의 `PID:49826 NOT RUNNING`이 같은 프로세스를 가리킨다.

### 2-3. 시스템 도구(top) 출력

([top.log](evidence/oom_256_run1/top.log)) 앱이 살아 있는 동안 약 5초마다 `top -b -d1 -n2 -p PID`를 실행해, 1초 간격으로 찍은 두 화면 중 두 번째 화면을 남겼다(1초 측정 + 4초 쉼). 7번 기록한 앱의 줄 전체다.

```text
시각       PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
18:48:10 49826 agent     30  10   22756  14200   5872 S   0.0   0.0   0:00.07 agent-l+
18:48:15 49826 agent     30  10   73964  65408   5872 S   0.0   0.1   0:00.10 agent-l+
18:48:20 49826 agent     30  10  125172 116616   5872 S   2.0   0.2   0:00.15 agent-l+
18:48:26 49826 agent     30  10  150776 142220   5872 S   0.0   0.2   0:00.17 agent-l+
18:48:31 49826 agent     30  10  201984 193428   5872 S   0.0   0.3   0:00.22 agent-l+
18:48:36 49826 agent     30  10  253192 244636   5872 S   3.0   0.4   0:00.27 agent-l+
18:48:41 49826 agent     30  10  278796 270240   5872 S   0.0   0.4   0:00.29 agent-l+
```

| 열 | 뜻 | 이 기록에서 보이는 것 |
|---|---|---|
| RES | 실제로 RAM에 올라와 있는 메모리(KiB). 관제의 RSS와 같은 값 | 14,200 → 270,240KiB(약 264MB)로 한 번도 줄지 않고 늘었다. 앱이 3초마다 25MB씩 늘리므로, 약 5초 사이에 할당이 두 번 들어가면 약 50MB, 한 번이면 약 25MB가 늘었다 |
| SHR | RES 중 파일(프로그램, 라이브러리)에서 읽어 와 다른 프로세스와 나눠 쓸 수 있는 부분 | 5872로 그대로다. 늘어난 것은 프로그램 파일이 아니라 실행 중에 만든 데이터다 |
| %CPU | 그 기록을 찍은 1초 동안의 CPU 사용률 | 0~3%. 메모리를 늘리는 데 CPU는 거의 쓰지 않는다 |
| TIME+ | 프로세스가 시작한 뒤 지금까지 쓴 CPU 시간의 누적값(분:초.100분의1초). 시각이 아니다 | 31초 동안 0.07초 → 0.29초, 즉 CPU를 0.22초(평균 0.7%) 썼다 |

### 2-4. 시각 순서

| 시각 | PID 49826의 상태 | 출처 |
|---|---|---|
| 18:48:09.437 | 앱 시작(`Agent listening at port 15034`) | app.log |
| 18:48:11 | RSS 13.9MB, 관제의 첫 기록 | monitor.log |
| 18:48:19 | `ALERT:MEM_GROWTH`(5회 연속 증가, 누수 의심) | monitor.log |
| 18:48:33 | `ALERT:MEM_HIGH`(RSS 213.9MB, 한도의 80% 이상) | monitor.log |
| 18:48:41.835 | Heap 275MB ≥ 256MB, MemoryGuard 종료 선언 | app.log |
| 18:48:41 | `NOT RUNNING`, 종료 코드 137 | monitor.log, result.txt |

### 2-5. 3회 반복 재현 기록

같은 조건으로 3번 실행했다. 회차마다 앱이 부팅할 때 받은 설정을 스스로 출력했고, 3회 모두 같은 지점(Heap 275MB)에서 같은 방식(SIGKILL, 137)으로 종료됐다.

```text
[6/6] Verifying Mission Environment       [OK]
   ... MEMORY_LIMIT=256MB, CPU_MAX_OCCUPY=50%, MULTI_THREAD_ENABLE=False
 [ MEMORY ] Limit: 256MB 		[ WARNING: Recommend Over 256MB ]
```

| 회차 | PID | 시작 설정(앱 부팅 로그) | 앱 시작 | 관제 경보 | 종료 로그 | 최대 RSS | 생존 시간 | 종료 코드 | 원본 |
|---|---|---|---|---|---|---:|---:|---:|---|
| 1 | 49826 | `MEMORY_LIMIT=256MB` | 18:48:09.437 | `MEM_GROWTH` 18:48:19, `MEM_HIGH` 18:48:33 | 18:48:41.835 `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED` → `Killed` | 263.9MB | 32.7초 | 137 | [run1](evidence/oom_256_run1) |
| 2 | 52478 | `MEMORY_LIMIT=256MB` | 18:48:44.300 | `MEM_GROWTH` 18:48:54, `MEM_HIGH` 18:49:08 | 18:49:16.688 `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED` → `Killed` | 263.8MB | 32.7초 | 137 | [run2](evidence/oom_256_run2) |
| 3 | 55132 | `MEMORY_LIMIT=256MB` | 18:49:19.163 | `MEM_GROWTH` 18:49:29, `MEM_HIGH` 18:49:43 | 18:49:51.556 `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED` → `Killed` | 263.9MB | 32.7초 | 137 | [run3](evidence/oom_256_run3) |

- 각 회차 폴더의 `app.log`에 부팅 설정, 앱 시작, 종료 로그가, `monitor.log`에 RSS 증가와 경보가, `result.txt`에 조건, 생존 시간, 종료 코드가 있다.
- 생존 시간은 앱을 실행한 순간부터 프로세스가 끝날 때까지다(`result.txt`). 부팅 검사(약 0.3초)가 포함되어, 앱 시작 로그부터 종료 로그까지(32.4초)보다 조금 길다.
- 25MB씩 3초마다 늘어 275MB에서 걸리는 구조라, 세 번의 생존 시간이 0.1초까지 같다.

## 3. Root Cause Analysis (원인 분석)

### 수집된 증거를 바탕으로 한 기술적 원인

**메모리 누수로 판단한 근거**
- 로그의 Heap이 25, 50, … 275MB로 한 번도 줄지 않고 일정하게 늘었다(약 8MB/초).
- 관제의 RSS와 `top`의 RES도 함께 늘었다. 숫자만 예약된 것이 아니라 물리 메모리를 실제로 차지했다.
- 따라서 할당한 데이터를 계속 참조해 해제하지 못하는 누수로 추론했다. 소스 코드로 확인한 것은 아니다.

**MemoryGuard의 보호 정책** (로그와 실험으로 추론했다)

| 항목 | 정책 | 근거 |
|---|---|---|
| 종료시키는 주체 | 커널이 아니라 앱 자신(`MemoryGuard`) | 종료 직전 시스템 메모리 사용률 0.41%, 컨테이너 상한 1GB로 여유가 있었다. 종료를 알린 로그의 주체가 `[MemoryGuard]`다 |
| 기준 | `MEMORY_LIMIT`(MB)을 한도로 삼는다 | 한도 100에서는 `(100MB >= 100MB)`, 256에서는 `(275MB >= 256MB)`에서 종료했다 |
| 검사 시점 | 25MB를 **할당한 뒤에** 검사한다. 그래서 걸리는 순간에는 이미 한도를 넘어 있을 수 있다(최대 25MB 가까이) | 한도 256에서 250MB는 통과하고 275MB에서 걸렸다(19MB 초과). 257은 275MB(18MB 초과), 512는 525MB(13MB 초과)에서 걸렸다 |
| 한도 ≤ 256(권장값 미만) | SIGKILL로 즉시 종료(종료 코드 137) | `Self-terminating process 49826`, 3회 모두 137 |
| 한도 ≥ 257 | 종료하지 않고 캐시를 비운 뒤 계속 실행 | `Memory Usage Reached Limit (525MB). Starting cleanup...`(4절) |

**강제 종료하는 이유**
- 누수는 스스로 멈추지 않는다. 그대로 두면 커널의 OutOfMemory Killer가 나서는데, 커널은 누수와 무관한 프로세스를 고를 수도 있다.
- 그래서 앱이 그 전에 **문제의 프로세스만** 끝내 피해를 그 프로세스 하나로 묶는다.
- 권장값보다 낮은 한도는 정리할 여유가 없다고 보고 종료를, 권장값 이상은 정리로 버틸 수 있다고 보고 계속 실행을 고르는 것으로 보인다.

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

![메모리 추이](evidence/oom.svg)

| MEMORY_LIMIT | 실행 횟수 | 생존 시간 | 관측한 최대 RSS | 결과 |
|---:|---:|---:|---:|---|
| 100 | 1 | 11.5초 | 88.8MB | MemoryGuard 강제 종료(137) |
| **256 (Before)** | **3** | **32.7 / 32.7 / 32.7초** | 263.9 / 263.8 / 263.9MB | MemoryGuard 강제 종료(137) |
| 257 | 1 | 약 120초(관찰을 마칠 때까지 살아 있음) | 264.2MB | 한도를 18MB 넘은 275MB에서 정리하고 계속 실행(120초 동안 3번) |
| **512 (After)** | **1** | **600초 이상(관찰 종료)** | 514.1MB | 한도를 13MB 넘은 525MB에서 정리하고 계속 실행(600초 동안 9번) |

After에서는 Heap이 한도를 넘어도 종료하지 않고 메모리를 비운다. 600초 동안 이 정리가 약 66초 간격으로 9번 일어났고, 정리 직후 RSS는 처음 크기(약 14MB)로 돌아갔다.

```text
18:38:46,142 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
18:38:46,209 [INFO] [System] Memory Cache Flushed. Process Stabilized.
```

한도를 올려서 시간만 번 것이 아니다. 100에서 256으로 올렸을 때는 수명이 한도에 비례해 늘었을 뿐 결국 종료됐다. 257부터는 한도를 넘었을 때의 동작 자체가 "종료"에서 "정리 후 계속"으로 바뀐다. 256과 257은 같은 275MB에서 걸렸는데 결과가 달랐으므로, 경계는 Heap 크기가 아니라 한도가 256 이하인지 257 이상인지다. 다만 257은 120초까지만 관찰했다. 오래 버티는 것을 확인한 값은 512다.

### 근본적 해결을 위한 추가 제안

- 쌓인 데이터를 한도 도달 전에 주기적으로 해제하거나, 최대 크기가 정해진 캐시(LRU 등)로 바꾼다.
- 할당하기 **전에** 한도를 검사해, 할당하면 한도를 넘을 때는 할당하지 않거나 먼저 정리한다. 지금은 할당한 뒤에 검사해 한도를 최대 25MB 가까이 넘는다. 그만큼 메모리를 잡아 줄 때는 `MEMORY_LIMIT` + 25MB까지 쓴다고 보고 여유를 둬야 한다.
- 권장값보다 낮은 `MEMORY_LIMIT`은 경고에 그치지 말고 부팅 단계에서 막는다.
- 한도의 80% 같은 지점에서 미리 경고해 종료 전에 대응할 시간을 확보한다(`monitor.sh`의 `MEM_HIGH`, `MEM_GROWTH` 경보가 이 역할을 한다).

---

<a id="report-2"></a>

# 리포트 2. CPU 과점유

**[Bug] CPU 과점유 - CpuWorker 부하가 50%를 넘어 Watchdog이 프로세스를 SIGTERM으로 종료**

## 1. Description (현상 설명)

**어떤 현상이 발생했는가?**
- CpuWorker의 부하(`Current Load`)가 5%에서 약 3.1초마다 오르다가, 50%를 넘는 순간 `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`과 함께 프로세스가 종료된다.
- 종료 코드는 143(128 + 15), 즉 SIGTERM으로 종료됐다.
- 3회 모두 발생했고 생존 시간은 21.1초, 30.5초, 33.6초였다. 부하가 오르는 폭이 매번 달라 시간도 다르다(회차별 기록은 2-5).

**언제, 어떤 조건에서 발생했는가?**
- 조건: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=100`, `MULTI_THREAD_ENABLE=false`
- 대표 실행: 2026-12-23 18:52:06에 시작, 18:52:27에 종료(PID 68186)
- 재현 경로: [docs/walkthrough.md 3단계](docs/walkthrough.md#step-3)

## 2. Evidence & Logs (증거 자료)

### 2-1. monitor.sh 관제 로그

([monitor.log](evidence/cpu_100_run1/monitor.log) 발췌) 처음부터 끝까지 같은 PID 68186을 기록했다.

```text
[18:52:08] PID:68186 CPU:0.0% SYS_CPU:0.9% RSS:13.9MB THR:1 STATE:S CPU_MAX:10.6% LOAD:5.00%
[18:52:24] PID:68186 CPU:2.0% SYS_CPU:0.8% RSS:13.9MB THR:1 STATE:S CPU_MAX:39.2% LOAD:42.30%
[18:52:26] PID:68186 CPU:0.0% SYS_CPU:0.6% RSS:13.9MB THR:1 STATE:S CPU_MAX:0.0%  LOAD:42.30%
[18:52:27] PID:68186 NOT RUNNING
```

- `LOAD`는 앱 로그의 마지막 `Current Load`, `CPU`는 2초 평균, `CPU_MAX`는 그 2초를 0.1초 칸으로 나눠 잰 값 중 최댓값이다.
- 2초 평균 `CPU`는 최대 2.0%였지만, `CPU_MAX`에는 39.2%가 보였다. 앱이 약 3.1초마다 한 번, 0.1초 안에 CPU를 몰아 쓰기 때문이다(2-3).
- `SYS_CPU`(호스트 전체)는 0.6~0.9%였다. 시스템 전체가 아니라 이 앱만 부하를 올렸다.

### 2-2. 프로그램 실행 로그 핵심 구간

([app.log](evidence/cpu_100_run1/app.log)) PID 68186이 남긴 마지막 줄들

```text
18:52:21,139 [INFO] [CpuWorker] Current Load: 33.96%
18:52:24,255 [INFO] [CpuWorker] Current Load: 42.30%
18:52:27,371 [INFO] [CpuWorker] Current Load: 50.63%
18:52:27,472 [CRITICAL] [CpuWorker] CPU Threshold Violated! (50.629999999999995%).
>>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<
Terminated
```

종료 코드는 143이었다([result.txt](evidence/cpu_100_run1/result.txt)).

### 2-3. 시스템 도구(top) 출력과 급상승 구간

**`top`(1초 평균)으로는 급상승이 거의 보이지 않았다.** 최대 2.0%였다([top.log](evidence/cpu_100_run1/top.log)). 리포트 1의 2-3과 같은 방법으로, 약 5초마다 `top -b -d1 -n2 -p PID`를 실행해 1초 간격의 두 번째 화면을 남겼다. 앱이 21초 만에 종료돼 남은 4개의 %CPU는 0.0, 0.0, 2.0, 0.0이고, 아래는 그중 가장 큰 줄이다.

```text
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
  68186 agent     30  10   23780  14272   5860 S   2.0   0.0   0:00.13 agent-l+
```

**측정 간격을 0.1초로 줄이면 급상승이 보인다.** 같은 CPU 사용량을 몇 초로 나누느냐의 차이다.

① **같은 1초를 0.1초 칸 10개로 보면** ([top.log](evidence/manual_cpu_run1/top.log)의 마지막 10줄)

기록에 쓴 명령은 다음과 같다([walkthrough.md 3단계](docs/walkthrough.md#step-3)).

```text
top -b -d 0.1 -n 600 -p 149194 | grep --line-buffered -E "^top|agent-l" > top.log
```

<details>
<summary>명령의 각 부분 설명 (눌러서 펼치기)</summary>

```text
top -b -d 0.1 -n 600 -p 149194 | grep --line-buffered -E "^top|agent-l" > top.log
 │   │   │      │      │          │                      │                  │
 │   │   │      │      │          │                      │                  └→ 결과를 top.log 파일에 저장한다
 │   │   │      │      │          │                      └→ 화면마다 맨 윗줄(시각)과 앱 줄만 남긴다
 │   │   │      │      │          └→ 한 줄이 나올 때마다 바로 파일에 쓴다(모았다가 쓰지 않음)
 │   │   │      │      └→ 프로세스 149194(실제로 일하는 앱 자식 프로세스) 하나만 본다
 │   │   │      └→ 최대 600번(약 60초) 찍고 끝낸다. 앱이 먼저 죽으면 기록도 거기서 끝난다
 │   │   └→ 0.1초마다 화면을 새로 찍는다. %CPU는 이 0.1초 동안의 사용률이 된다
 │   └→ batch 모드: 키보드 조작 화면 대신 글자로 계속 출력해 파일에 남길 수 있다
 └→ 프로세스별 CPU·메모리 사용량을 보여 주는 도구
```

</details>

출력된 줄은 다음과 같다.

```text
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
 149194 agent     30  10   24156  14372   5956 S  60.0   0.0   0:00.32 agent-l+
```

<details>
<summary>%CPU와 TIME+ 열 설명 (눌러서 펼치기)</summary>

```text
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
 149194 agent     30  10   24156  14372   5956 S  60.0   0.0   0:00.32 agent-l+
                                                   │              │
                                                   │              └→ TIME+: 시작한 뒤 CPU를 쓴 시간의 누적(분:초.100분의1초). 시각이 아니다
                                                   └→ %CPU: 직전 화면 이후 CPU를 쓴 비율 = (TIME+ 증가량) ÷ (화면 간격). 코어 1개를 꽉 쓰면 100
```

</details>

이 두 열로 마지막 1초를 0.1초 칸 10개로 펼치면 다음과 같다. [실측]은 `top`이 출력한 값, [검산]·[계산]은 TIME+로 직접 계산한 값이다.

```text
0.1초 칸               1     2     3     4     5     6     7     8     9    10
top %CPU     [실측]   0.0   0.0   0.0   0.0   0.0   0.0   0.0   0.0   0.0  60.0   ← 마지막 칸에 몰려 있다
TIME+(누적)  [실측]  0.26  0.26  0.26  0.26  0.26  0.26  0.26  0.26  0.26  0.32   ← 이 칸에서만 0.06초 늘었다

0.1초로 나누면 [검산]  0.06초 ÷ 0.1초 = 60%   ← top이 찍은 60.0과 같다(같은 순간 앱 로그: Current Load 53.51%)
1초로 나누면   [계산]  0.06초 ÷ 1초   =  6%   ← 1초 top(-d 1)이었다면 이렇게 보였을 값
```

`top`은 `-d`에 적은 값이 아니라 실제로 흐른 시간으로 나누므로, 간격이 조금 늘어나면 검산 값과 약간 다를 수 있다. 이 줄은 간격이 거의 정확히 0.1초여서 같았다.

CpuWorker는 약 3.1초마다 0.1초 안에 일을 몰아서 하고 나머지는 쉰다. 1초 평균은 그 일을 1초 전체에 고르게 펴 버리므로 값이 약 10분의 1로 줄어든다. 그래서 1초 `top`에서는 최대 2.0%로 보였다. 6%보다도 낮은 것은 `top`을 약 5초마다 한 번씩만 찍어, 작업이 있던 1초를 대부분 지나쳤기 때문이다.

② **장애 동안의 모든 작업을 세 가지 눈금으로 비교하면** (같은 실행 [manual_cpu_run1](evidence/manual_cpu_run1/)의 앱 로그와 `top -d 0.1`. 1초 평균은 `top -d 0.1`의 사용량을 1초로 나눠 계산한 값)

| 앱 로그 시각 | 앱이 기록한 Current Load | `top -d 0.1` %CPU | 1초 평균으로 보면 |
|---|---:|---:|---:|
| 19:09:00.3 | 5.00% | 10.0 | 1% |
| 19:09:03.4 | 7.56% | **0.0** (눈금 미달) | 0% |
| 19:09:06.5 | 15.88% | 20.0 | 2% |
| 19:09:09.6 | 21.76% | 20.0 | 2% |
| 19:09:12.7 | 23.09% | 30.0 | 3% |
| 19:09:15.9 | 31.78% | 30.0 | 3% |
| 19:09:19.0 | 37.01% | 40.0 | 4% |
| 19:09:22.1 | 44.78% | 40.0 | 4% |
| 19:09:25.2 | **53.51%** → Watchdog 종료 | 60.0 | 6% |

- **1초 평균은 급상승을 숨긴다.** 마지막 작업이 기준 50%를 넘었는데도 1초 평균으로는 6%다.
- **`top -d 0.1`은 급상승을 보여 주지만 값이 거칠다.** `-d 0.1`은 `top`이 **얼마나 자주** 들여다보는지(화면 간격)를 정할 뿐이다. 들여다본 CPU 시간(TIME+)은 커널이 `/proc/PID/stat`에 틱 단위 정수로 적어 둔 값이고, 1틱은 0.01초다(`getconf CLK_TCK` = 100). 그래서 아무리 자주 봐도 TIME+는 0.01초 단위로만 늘어난다. 분 단위만 나오는 시계를 10초마다 봐도 초는 알 수 없는 것과 같다. 0.1초 칸에서 0.01초는 10%이므로 값이 0, 10, 20 … 60처럼 10% 단위로만 나온다. 15.88%와 21.76%가 똑같이 20.0으로 나오고, 7.56%짜리 작업(약 0.008초)은 TIME+가 다음 눈금(0.01초)에 닿지 못해 그 칸에서는 0.0으로 찍혔다. 쓴 시간이 없어진 것은 아니어서, 다음 작업(15.88%) 때 합쳐져 TIME+가 0.08에서 0.10으로 두 칸 올라갔다.

③ **나노초 단위로 재면 앱이 기록한 값과 거의 같다.** [`bin/cpu_burst.sh`](bin/cpu_burst.sh)는 0.1초마다 커널의 나노초 단위 CPU 시간(`/proc/PID/task/*/schedstat`)으로 사용률을 남긴다([burst.log](evidence/cpu_burst_100/burst.log), 다른 실행). 바쁜 칸은 약 3.1초마다 한 번씩 나오고, 값이 앱 로그의 `Current Load`와 0.7%p 안에서 일치했다. `top -d 0.1`의 10% 단위와 달리 소수점까지 맞는다.

| 앱 로그 시각 | 로그의 Current Load | 0.1초 실측 CPU (burst.log) |
|---|---:|---:|
| 18:54:16.4 | 16.39% | 16.7% |
| 18:54:22.7 | 21.93% | 22.0% (칸 경계에 걸쳐 6.3 + 15.7) |
| 18:54:25.8 | 26.89% | 26.9% |
| 18:54:28.9 | 35.46% | 35.3% |
| 18:54:35.1 | 46.68% | 46.2% |
| 18:54:41.3 | **54.71%** | **54.1%** → 직후 Watchdog 종료 |

### 2-4. 시각 순서

| 시각 | PID 68186의 상태 | 출처 |
|---|---|---|
| 18:52:06.681 | 앱 시작(`Agent listening at port 15034`) | app.log |
| 18:52:24.255 | Current Load 42.30% | app.log, monitor.log |
| 18:52:27.371 | Current Load 50.63%, 임계치 50% 초과 | app.log |
| 18:52:27.472 | `CPU Threshold Violated` → `WATCHDOG … (SIGTERM)` | app.log |
| 18:52:27 | `PID:68186 NOT RUNNING`, 종료 코드 143 | monitor.log, result.txt |

### 2-5. 3회 반복 재현 기록

같은 조건으로 3번 실행했다. 3회 모두 부하가 50%를 넘은 첫 측정에서 Watchdog이 SIGTERM으로 종료했다. 넘은 값과 시간은 부하가 오르는 폭에 따라 회차마다 달랐다.

```text
[6/6] Verifying Mission Environment       [OK]
   ... MEMORY_LIMIT=512MB, CPU_MAX_OCCUPY=100%, MULTI_THREAD_ENABLE=False
```

| 회차 | PID | 시작 설정(앱 부팅 로그) | 앱 시작 | 종료 로그 | 생존 시간 | 종료 코드 | 원본 |
|---|---|---|---|---|---:|---:|---|
| 1 | 68186 | `CPU_MAX_OCCUPY=100%` | 18:52:06.681 | 18:52:27.472 `CPU Threshold Violated! (50.63%)` → `WATCHDOG … (SIGTERM)` | 21.1초 | 143 | [run1](evidence/cpu_100_run1) |
| 2 | 69897 | `CPU_MAX_OCCUPY=100%` | 18:52:29.882 | 18:53:00.038 `CPU Threshold Violated! (51.27%)` → `WATCHDOG … (SIGTERM)` | 30.5초 | 143 | [run2](evidence/cpu_100_run2) |
| 3 | 72374 | `CPU_MAX_OCCUPY=100%` | 18:53:01.184 | 18:53:34.435 `CPU Threshold Violated! (53.32%)` → `WATCHDOG … (SIGTERM)` | 33.6초 | 143 | [run3](evidence/cpu_100_run3) |

- 각 회차 폴더에 `app.log`(부팅 설정, 부하 변화, 종료 로그), `monitor.log`(같은 PID의 기록과 `NOT RUNNING`), `top.log`, `result.txt`(조건, 생존 시간, 종료 코드)가 있다.
- 회차마다 관제가 같은 PID를 처음부터 `NOT RUNNING`까지 기록했다.

## 3. Root Cause Analysis (원인 분석)

### 수집된 증거를 바탕으로 한 기술적 원인

`CPU_MAX_OCCUPY`는 CpuWorker가 부하를 어디까지 올릴지 정하는 값이고, Watchdog의 기준은 이와 별개로 **50%에 고정**되어 있는 것으로 보인다.

| CPU_MAX_OCCUPY | 종료 시점의 부하 | 해석 |
|---:|---|---|
| 100 | 50.63 / 51.27 / 53.32% | 설정값 100에 한참 못 미쳤는데 종료 |
| 51 | 50.64% | 설정값 51에 닿기 전, 50을 넘긴 첫 값에서 종료 |
| 50 | 50.00%에서 스스로 낮춤 | 초과하지 않아 종료되지 않음 |

상한을 50보다 크게 잡으면 부하가 스스로 멈추기 전에 Watchdog 기준을 먼저 넘는다. 앱도 부팅 때 `WARNING: Recommend Under 50%`로 알린다.

**오류가 아닌 보호 조치였다는 근거**
- 예외나 비정상 종료(segfault 등)의 흔적이 없고, `CPU Threshold Violated` 판정 → `WATCHDOG` 종료 안내 → SIGTERM 순서로 진행됐다.
- 종료 코드 143이 안내 문구의 SIGTERM과 일치한다.
- 4회(설정값 100과 51) 모두 50%를 넘긴 첫 측정에서만 발동했다.

### 관련 OS 동작 원리

- CPU 스케줄러는 실행할 준비가 된 프로세스들에 CPU 시간을 나눠 준다. 한 프로세스가 CPU를 계속 차지하면 다른 프로세스가 차례를 기다리는 시간(실행 큐 대기)이 길어져 시스템 전체의 응답이 느려진다.
- Watchdog은 기준을 넘긴 프로세스를 끝내 이를 예방한다. SIGTERM은 SIGKILL과 달리 프로세스가 받아서 정리할 기회가 있는 신호다.
- 이 앱은 `nice=10`으로 우선순위도 낮춰 두었다(`top`의 NI 열). CPU가 부족할 때 다른 프로세스에 양보한다.
- 1초 이상의 평균으로 보는 도구(`ps`, `top`)는 0.1초 안에 끝나는 급상승을 평균에 묻어 버린다. 그래서 2-3처럼 간격을 줄여 재야 보인다.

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
| 실행 횟수 | 3 | 1 (600초 관찰) |
| 생존 시간 | 21.1 / 30.5 / 33.6초 | 600초 이상(관찰 종료) |
| 부하의 변화 | 50%를 넘을 때까지 상승 | 5~50% 사이를 반복 |
| 종료 | Watchdog SIGTERM(143) | 없음 |

After에서는 50%에 닿으면 스스로 부하를 낮춘다. 600초 동안 9번 반복했다.

```text
18:38:12,470 [INFO] [CpuWorker] Peak reached (50.00%). Starting cooldown...
18:38:37,390 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
```

After에서는 MemoryWorker도 함께 돌아, 두 작업이 겹친 순간 프로세스 전체의 0.1초 실측이 79.4%까지 올랐지만 종료되지 않았다([burst.log](evidence/cpu_burst_50/burst.log)). Watchdog이 보는 값은 프로세스 전체가 아니라 CpuWorker의 부하로 추정된다.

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
- 앱 시작 약 9초 뒤(두 스레드가 락을 하나씩 잡고 2초 뒤) `Status: BLOCKED` 로그 두 줄을 끝으로 모든 출력이 멈춘다.
- 프로세스는 그대로 살아 있고, 오류 메시지도 종료도 없다. CPU 사용률은 0%다.
- 3회 모두 같은 지점에서 멈췄고, 1회차는 180초, 2·3회차는 30초를 지켜봐도 풀리지 않았다(회차별 기록은 2-5).

**언제, 어떤 조건에서 발생했는가?**
- 조건: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=true`
- 대표 실행: 2026-12-23 18:56:56에 시작, 18:57:05에 멈춤, 19:00:06에 관찰을 마치고 직접 종료(PID 92278)
- 재현 경로: [docs/walkthrough.md 4단계](docs/walkthrough.md#step-4)

## 2. Evidence & Logs (증거 자료)

### 2-1. monitor.sh 관제 로그

([monitor.log](evidence/deadlock_run1/monitor.log) 발췌) 멈춘 뒤 `CPU`는 0.0%, RSS는 14.0~14.1MB로 그대로이고, 앱 로그가 마지막으로 쓰인 뒤 지난 시간(`LOG_IDLE`)만 계속 커진다. 멈추고 약 11초 뒤 `HANG` 경보와 함께 스레드 상태와 스택을 자동으로 저장했다.

```text
[18:57:06] PID:92278 CPU:0.0% RSS:14.0MB THR:3 STATE:S LOG_IDLE:1s
[18:57:14] PID:92278 CPU:0.0% RSS:14.0MB THR:3 STATE:S LOG_IDLE:9s
[18:57:16] ALERT:HANG PID:92278 LOG_IDLE:11s, no context switch for 10s
[18:57:17] SNAPSHOT saved /evidence/deadlock_run1/hang_snapshot.txt
[18:57:36] PID:92278 CPU:0.0% RSS:14.1MB THR:3 STATE:S LOG_IDLE:31s
[19:00:06] PID:92278 CPU:0.0% RSS:14.1MB THR:3 STATE:S LOG_IDLE:181s
[19:00:07] PID:92278 NOT RUNNING
```

실행 내내 관제 기록 95회 모두 `CPU`가 0.0%였다.

### 2-2. 프로그램 실행 로그 핵심 구간

([app.log](evidence/deadlock_run1/app.log)) 마지막 로그 지점. 이후 아무것도 기록되지 않았다.

```text
18:57:03,746 [AgentWorker] Waiting for worker threads to complete transactions...
18:57:03,746 [Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
18:57:03,746 [Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
18:57:05,757 [Worker-Thread-1] Need resource [Socket_Pool_B] to finish job.
18:57:05,758 [Worker-Thread-2] Need resource [Shared_Memory_A] to write logs.
18:57:05,758 [Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
18:57:05,758 [Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
```

### 2-3. 시스템 도구(ps, top) 출력

①~③은 멈추고 171초 뒤(18:59:56) 받은 [snapshot.txt](evidence/deadlock_run1/snapshot.txt), ④는 `HANG` 경보가 18:57:16에 자동으로 받은 [hang_snapshot.txt](evidence/deadlock_run1/hang_snapshot.txt)다. 모두 같은 실행(PID 92278)이다.

**① 프로세스는 살아 있다** (`ps -ef | grep agent-leak-app`)

```text
agent      92267   92266  0 18:56 pts/0    00:00:00 ./agent-leak-app
agent      92278   92267  0 18:56 pts/0    00:00:00 ./agent-leak-app
```

**② CPU와 메모리를 쓰지 않는다** (`top -H -p 92278`, 스레드별)

```text
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
  92278 agent     30  10  170220  14420   6020 S   0.0   0.0   0:00.07 agent-l+
  92851 agent     30  10  170220  14420   6020 S   0.0   0.0   0:00.00 agent-l+
  92852 agent     30  10  170220  14420   6020 S   0.0   0.0   0:00.00 agent-l+
```

**③ 10초 동안 어떤 스레드도 실행되지 않았다** (`ps -L`과 `/proc/PID/task/*/status`의 문맥 전환 횟수)

| 스레드(TID) | 잠든 위치(WCHAN) | 자발적 전환 18:59:56 → 19:00:06 | 비자발적 전환 |
|---|---|---|---|
| 92278 | `futex_wait_queue` | 13 → 13 | 0 → 0 |
| 92851 | `futex_wait_queue` | 18 → 18 | 0 → 0 |
| 92852 | `futex_wait_queue` | 26 → 26 | 0 → 0 |

문맥 전환 수는 스레드가 CPU를 받았다가 내려올 때마다 늘어나는 누적값이다. 10초 동안 그대로라는 것은 그사이 어떤 스레드도 깨어나지 않았다는 뜻이다. 정상 실행에서는 같은 10초 동안 워커의 전환 수가 635 → 645로 늘었다([healthy/snapshot.txt](evidence/healthy/snapshot.txt)).

**④ 스레드 스택** (`py-spy dump --native`, libc 주소 줄은 생략)

```text
Thread 92278 (idle): "MainThread"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
    _wait_for_tstate_lock (threading.py:1116)
    join (threading.py:1096)
    trigger_deadlock (os_pbl.py:725)
Thread 92851 (idle): "Worker-Thread-1"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
    thread_1_logic (os_pbl.py:693)
Thread 92852 (idle): "Worker-Thread-2"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
    thread_2_logic (os_pbl.py:712)
```

- 두 워커가 모두 **락을 얻는 함수(`PyThread_acquire_lock_timed`) 안에서** 멈춰 있다. 로그의 `WAITING for … (Status: BLOCKED)`가 실제로 락 획득 대기라는 직접 증거다.
- 메인 스레드는 `join`, 즉 워커가 끝나기를 기다린다. 워커가 끝나지 않으므로 메인도 영원히 기다린다.
- Deadlock 조건으로 실행한 7회 모두 `HANG` 경보가 한 번 울렸고, 세 스레드가 같은 위치(`os_pbl.py:693`, `:712`, `:725`)로 기록되었다.
- 스택은 실행 중인 프로세스의 메모리를 읽은 것이다. 바이너리를 수정하거나 디컴파일하지 않았다.

### 2-4. 시각 순서

| 시각 | PID 92278의 상태 | 출처 |
|---|---|---|
| 18:56:56.709 | 앱 시작(`Agent listening at port 15034`) | app.log |
| 18:57:03.746 | Thread-1이 `Shared_Memory_A`, Thread-2가 `Socket_Pool_B`를 잡음 | app.log |
| 18:57:05.758 | 두 스레드가 서로의 락을 기다림(`Status: BLOCKED`). 이후 로그 없음 | app.log |
| 18:57:16 | `ALERT:HANG`(`LOG_IDLE:11s`, 10초간 문맥 전환 없음), 스택 자동 저장 | monitor.log, hang_snapshot.txt |
| 18:59:56 → 19:00:06 | 스레드 3개 모두 `futex_wait_queue`, 문맥 전환 수 변화 없음 | snapshot.txt |
| 19:00:06 | `LOG_IDLE:181s`, 관찰을 마치고 `kill -TERM` | monitor.log |
| 19:00:07 | `PID:92278 NOT RUNNING`, 종료 코드 143 | monitor.log, result.txt |

### 2-5. 3회 반복 재현 기록

같은 조건으로 3번 실행했다. 3회 모두 앱 시작 7.0초 뒤 두 스레드가 락을 하나씩 잡았고, 9.0~9.1초 뒤 같은 두 줄(`WAITING … BLOCKED`)을 끝으로 멈췄다. 스스로 끝나지 않아 관찰을 마친 뒤 `kill -TERM`으로 종료했다.

```text
[6/6] Verifying Mission Environment       [OK]
   ... MEMORY_LIMIT=512MB, CPU_MAX_OCCUPY=50%, MULTI_THREAD_ENABLE=True
```

| 회차 | PID | 시작 설정(앱 부팅 로그) | 앱 시작 | 멈춘 시각(마지막 로그) | `HANG` 경보 | 관찰 시간 | 최대 `LOG_IDLE` | 종료 | 원본 |
|---|---|---|---|---|---|---:|---:|---|---|
| 1 | 92278 | `MULTI_THREAD_ENABLE=True` | 18:56:56.709 | 18:57:05.758 (+9.0초) | 18:57:16 | 180초 | 181초 | 관찰자가 SIGTERM(143) | [run1](evidence/deadlock_run1) |
| 2 | 107459 | `MULTI_THREAD_ENABLE=True` | 19:00:07.949 | 19:00:16.999 (+9.1초) | 19:00:27 | 30초 | 31초 | 관찰자가 SIGTERM(143) | [run2](evidence/deadlock_run2) |
| 3 | 110650 | `MULTI_THREAD_ENABLE=True` | 19:00:49.577 | 19:00:58.626 (+9.0초) | 19:01:09 | 30초 | 31초 | 관찰자가 SIGTERM(143) | [run3](evidence/deadlock_run3) |

- 각 회차 폴더에 `app.log`(부팅 설정과 마지막 로그), `monitor.log`(`CPU:0.0%`, `LOG_IDLE` 증가, `HANG` 경보), `hang_snapshot.txt`(경보 때 받은 스레드 상태와 스택), `result.txt`(조건, 관찰 시간, 종료 방법)가 있다.
- 1회차만 180초를 관찰하고 시스템 도구 출력(`snapshot.txt`, 2-3 ①~③)을 받았다. 2·3회차는 30초만 관찰했지만, `hang_snapshot.txt`에 세 스레드가 1회차와 같은 위치(`os_pbl.py:693`, `:712`, `:725`)에서 멈춘 스택이 있다.

## 3. Root Cause Analysis (원인 분석)

### 수집된 증거를 바탕으로 한 기술적 원인

로그(2-2)에서 각 스레드가 가진 것과 기다리는 것을 정리하면 원이 만들어진다. 스택(2-3 ④)으로 보면 Thread-1은 `os_pbl.py:693`, Thread-2는 `os_pbl.py:712`에서 각각 상대가 가진 락을 얻으려다 멈췄다. 아래 그림의 두 "기다림" 화살표가 이 두 줄이다.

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
| 비선점 | 남의 자원을 빼앗을 수 없다 | 180초 동안 락이 회수되지 않음 |
| 순환 대기 | 기다림이 원을 이룬다 | T1 → B → T2 → A → T1 |

### 관련 OS 동작 원리

- 스케줄러가 CPU를 나눠 주는 대상은 **실행할 준비가 된 스레드**뿐이다. 락을 기다리는 스레드는 실행 큐에서 빠져 잠들고(`futex_wait`), 락을 쥔 스레드가 풀어 줘야 다시 깨어난다. 여기서는 깨워 줄 스레드도 잠들어 있어 아무도 깨어나지 않는다.
- 그래서 CPU는 0%, 상태는 `S`(잠듦), 문맥 전환 수는 그대로다. 프로세스는 살아 있으므로 "프로세스가 있는가"만 보는 점검으로는 잡히지 않는다.
- 정상 실행에서도 스레드는 대부분 잠들어 있다. 차이는 **무엇을 기다리느냐**다. 정상 워커는 제한 시간이 끝나면 커널이 깨우는 `select`(`do_select`)에서, Deadlock 워커는 상대가 쥔 락(`futex_wait_queue`)에서 잠든다([evidence/stack_compare](evidence/stack_compare)).
- 식사하는 철학자들 문제에서 모두가 왼쪽 포크를 든 채 오른쪽 포크를 기다리는 상황과 같다.

<a id="report-3-workaround"></a>

## 4. Workaround & Verification (조치 및 검증)

### 어떤 환경변수를 어떻게 조정했는가

멈춘 프로세스를 `kill -TERM`으로 종료하고(종료 코드 143), `MULTI_THREAD_ENABLE`을 **false**로 바꿔 다시 실행했다. 동시 실행을 끄면 두 락을 엇갈려 잡는 일이 없어 순환 대기가 생기지 않는다. 대신 동시 처리 능력을 포기하는 임시 조치다.

```bash
pkill -TERM -x agent-leak-app
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
./agent-leak-app
```

### Before & After 비교

![로그 정체 시간](evidence/deadlock.svg)

| | Before (true) | After (false) |
|---|---|---|
| 실행 횟수 | 3 | 1 (600초 관찰) |
| 프로세스 | 살아 있음 | 살아 있음 |
| 마지막 로그 이후 시간(`LOG_IDLE`) | 181초까지 계속 증가 | 최대 3초 |
| 10초간 문맥 전환 | 모든 스레드 0회 증가 | 워커 스레드에서 증가(635 → 645) |
| 작업 진행 | 약 9초 뒤 멈춤 | 600초 동안 계속 |
| `HANG` 경보 | 울림 | 없음 |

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
