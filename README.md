# B4-2 시스템 장애 분석 및 이슈 리포트

제공 앱 `agent-leak-app-x86`을 Docker 컨테이너(Ubuntu 22.04)에서 실행해 세 가지 장애(OutOfMemory, CPU 과점유, Deadlock)를 재현하고, 관제 데이터와 로그를 근거로 원인을 분석한 GitHub Issue 형태의 리포트다.

- 본문의 수치와 로그는 2026-12-31에 [`bin/monitor.sh`](bin/monitor.sh)로 관제하며 처음부터 **한 번에 하나씩 차례로** 실행한 8회의 기록이다. 원본은 [evidence/](evidence/)에 있다.
- 실행 환경: Mac(코어 6개)의 OrbStack, Docker 컨테이너(Ubuntu 22.04) 하나, 메모리 상한 1GB, CPU 한도 2코어(`cpus: 2`)
- 직접 실행해 보려면 [실행해보기](#try-it)를 본다. 질문과 답변, 운영 개선, 부록, 한계는 [docs/](docs/)에 있다.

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
| OutOfMemory | `MEMORY_LIMIT` 256 → 512 | 1회차 32.7초, 2회차 32.8초에 강제 종료(137) | 1회차, 2회차 모두 140초 동안 계속 실행 |
| CPU 과점유 | `CPU_MAX_OCCUPY` 100 → 50 | 30.3초에 Watchdog이 종료(143) | 140초 동안 계속 실행 |
| Deadlock | `MULTI_THREAD_ENABLE` true → false | 약 9초 뒤 멈춤, 프로세스는 남음 | 140초 동안 로그 계속 기록 |

After의 140초는 관찰을 마친 시간이다. 앱이 끝난 것이 아니라 관찰 후 `kill -TERM`으로 직접 종료시켰다. **과제가 정한 시간이 아니라 직접 정한 값**이다. 512에서는 앱이 약 66초마다 메모리를 비우므로, 이 동작이 두 번 반복되는 것까지 볼 수 있게 140초로 했다. Deadlock의 Before는 약 9초에 멈춘 뒤 50초쯤 더 지켜보려고 60초로 했다.

<a id="test-runs"></a>

### 실행한 테스트와 기록 폴더

폴더 이름은 `장애_설정값_회차`다. `mem`은 `MEMORY_LIMIT`(MB), `cpu`는 `CPU_MAX_OCCUPY`(%), `multi`는 `MULTI_THREAD_ENABLE`이고, OutOfMemory와 CPU 폴더는 모두 `MULTI_THREAD_ENABLE=false`다.

| 순서 | 장애 | 구분 | 폴더 | 시작 | 생존 시간 | 끝난 이유 | 종료 코드 |
|---:|---|---|---|---|---:|---|---:|
| 1 | OutOfMemory 1회차 | Before | [oom_mem256_cpu50_run1](evidence/oom_mem256_cpu50_run1) | 17:05:36 | 32.7초 | 앱(MemoryGuard) | 137 |
| 2 | OutOfMemory 1회차 | After | [oom_mem512_cpu50_run1](evidence/oom_mem512_cpu50_run1) | 17:06:14 | 140초 이상 | 관찰 종료 | 143 |
| 3 | OutOfMemory 2회차 | Before | [oom_mem256_cpu50_run2](evidence/oom_mem256_cpu50_run2) | 17:08:40 | 32.8초 | 앱(MemoryGuard) | 137 |
| 4 | OutOfMemory 2회차 | After | [oom_mem512_cpu50_run2](evidence/oom_mem512_cpu50_run2) | 17:09:18 | 140초 이상 | 관찰 종료 | 143 |
| 5 | CPU 과점유 | Before | [cpu_mem512_cpu100_run1](evidence/cpu_mem512_cpu100_run1) | 17:11:44 | 30.3초 | 앱(Watchdog) | 143 |
| 6 | CPU 과점유 | After | [cpu_mem512_cpu50_run1](evidence/cpu_mem512_cpu50_run1) | 17:12:16 | 140초 이상 | 관찰 종료 | 143 |
| 7 | Deadlock | Before | [deadlock_mem512_cpu50_multitrue_run1](evidence/deadlock_mem512_cpu50_multitrue_run1) | 17:14:38 | 60초 이상(멈춘 채) | 관찰 종료 | 143 |
| 8 | Deadlock | After | [deadlock_mem512_cpu50_multifalse_run1](evidence/deadlock_mem512_cpu50_multifalse_run1) | 17:15:41 | 140초 이상 | 관찰 종료 | 143 |

- 앞의 테스트가 끝난 뒤에 다음 테스트를 시작했다. 두 테스트가 겹친 시간은 없다.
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

원본 칸의 **줄 번호**를 누르면 GitHub에서 그 파일의 해당 줄로 이동한다.

| 케이스 | 최소 요건 | 리포트 위치 | 핵심 증거 | 원본 |
|---|---|---|---|---|
| OutOfMemory | monitor.sh 결과(메모리 상승 수치) | 리포트 1의 2-1 | PID 40의 RSS가 28초 동안 18.1MB → 267.9MB | [monitor.log](evidence/oom_mem256_cpu50_run1/monitor.log) [1~17줄](evidence/oom_mem256_cpu50_run1/monitor.log#L1-L17) |
| | 종료 직전/직후 실행 로그 | 리포트 1의 2-2 | `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED` → `Killed`, 종료 코드 137 | [app.log](evidence/oom_mem256_cpu50_run1/app.log) [41~47줄](evidence/oom_mem256_cpu50_run1/app.log#L41-L47)<br>[result.txt](evidence/oom_mem256_cpu50_run1/result.txt) [4줄](evidence/oom_mem256_cpu50_run1/result.txt#L4) |
| | `MEMORY_LIMIT` 변경 전후 비교(최소 2회 실행) | 리포트 1의 4절 | **변경 전(256)**: `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED`, 1회차 32.7초, 2회차 32.8초에 종료<br>**변경 후(512)**: `Memory Usage Reached Limit (525MB). Starting cleanup...` → `Memory Cache Flushed. Process Stabilized.`, 1회차, 2회차 모두 140초 동안 계속 실행 | **1회차 변경 전(256)**<br>[app.log](evidence/oom_mem256_cpu50_run1/app.log) [41~47줄](evidence/oom_mem256_cpu50_run1/app.log#L41-L47)<br>[monitor.log](evidence/oom_mem256_cpu50_run1/monitor.log) [19~20줄](evidence/oom_mem256_cpu50_run1/monitor.log#L19-L20)<br>[result.txt](evidence/oom_mem256_cpu50_run1/result.txt) [2~4줄](evidence/oom_mem256_cpu50_run1/result.txt#L2-L4)<br>**1회차 변경 후(512)**<br>[app.log](evidence/oom_mem512_cpu50_run1/app.log) [103~104줄](evidence/oom_mem512_cpu50_run1/app.log#L103-L104), [152~153줄](evidence/oom_mem512_cpu50_run1/app.log#L152-L153)<br>[monitor.log](evidence/oom_mem512_cpu50_run1/monitor.log) [38줄](evidence/oom_mem512_cpu50_run1/monitor.log#L38), [79줄](evidence/oom_mem512_cpu50_run1/monitor.log#L79)<br>[result.txt](evidence/oom_mem512_cpu50_run1/result.txt) [2~4줄](evidence/oom_mem512_cpu50_run1/result.txt#L2-L4)<br>**2회차 변경 전(256)**<br>[app.log](evidence/oom_mem256_cpu50_run2/app.log) [41~47줄](evidence/oom_mem256_cpu50_run2/app.log#L41-L47)<br>[monitor.log](evidence/oom_mem256_cpu50_run2/monitor.log) [19~20줄](evidence/oom_mem256_cpu50_run2/monitor.log#L19-L20)<br>[result.txt](evidence/oom_mem256_cpu50_run2/result.txt) [2~4줄](evidence/oom_mem256_cpu50_run2/result.txt#L2-L4)<br>**2회차 변경 후(512)**<br>[app.log](evidence/oom_mem512_cpu50_run2/app.log) [102~103줄](evidence/oom_mem512_cpu50_run2/app.log#L102-L103), [152~153줄](evidence/oom_mem512_cpu50_run2/app.log#L152-L153)<br>[monitor.log](evidence/oom_mem512_cpu50_run2/monitor.log) [40줄](evidence/oom_mem512_cpu50_run2/monitor.log#L40), [79줄](evidence/oom_mem512_cpu50_run2/monitor.log#L79)<br>[result.txt](evidence/oom_mem512_cpu50_run2/result.txt) [2~4줄](evidence/oom_mem512_cpu50_run2/result.txt#L2-L4) |
| CPU | CPU 사용률 급상승 구간(top/ps/관제) | 리포트 2의 2-1, 2-3 | `top -d 0.1`에서 0.0% → 50.0%, 관제 `CPU_MAX` 46.9%, 0.1초 실측 50.5% | [top.log](evidence/cpu_mem512_cpu100_run1/top.log) [594~596줄](evidence/cpu_mem512_cpu100_run1/top.log#L594-L596)<br>[monitor.log](evidence/cpu_mem512_cpu100_run1/monitor.log) [14~15줄](evidence/cpu_mem512_cpu100_run1/monitor.log#L14-L15)<br>[burst.log](evidence/cpu_mem512_cpu100_run1/burst.log) [293~294줄](evidence/cpu_mem512_cpu100_run1/burst.log#L293-L294) |
| | 종료 로그(`WATCHDOG… SIGTERM`) | 리포트 2의 2-2 | `CPU Threshold Violated! (50.919999999999995%)` → `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`, 종료 코드 143 | [app.log](evidence/cpu_mem512_cpu100_run1/app.log) [40~45줄](evidence/cpu_mem512_cpu100_run1/app.log#L40-L45)<br>[result.txt](evidence/cpu_mem512_cpu100_run1/result.txt) [4줄](evidence/cpu_mem512_cpu100_run1/result.txt#L4) |
| | `CPU_MAX_OCCUPY` 변경 전후 비교 | 리포트 2의 4절 | **변경 전(100)**: `CPU Threshold Violated!` → `WATCHDOG… (SIGTERM)`, 30.3초에 종료<br>**변경 후(50)**: `Peak reached (50.00%). Starting cooldown...`, 140초 동안 계속 실행 | **변경 전(100)**<br>[app.log](evidence/cpu_mem512_cpu100_run1/app.log) [40~45줄](evidence/cpu_mem512_cpu100_run1/app.log#L40-L45)<br>[monitor.log](evidence/cpu_mem512_cpu100_run1/monitor.log) [17~18줄](evidence/cpu_mem512_cpu100_run1/monitor.log#L17-L18)<br>[result.txt](evidence/cpu_mem512_cpu100_run1/result.txt) [2~4줄](evidence/cpu_mem512_cpu100_run1/result.txt#L2-L4)<br>**변경 후(50)**<br>[app.log](evidence/cpu_mem512_cpu50_run1/app.log) [84줄](evidence/cpu_mem512_cpu50_run1/app.log#L84), [108줄](evidence/cpu_mem512_cpu50_run1/app.log#L108), [127줄](evidence/cpu_mem512_cpu50_run1/app.log#L127), [159줄](evidence/cpu_mem512_cpu50_run1/app.log#L159)<br>[monitor.log](evidence/cpu_mem512_cpu50_run1/monitor.log) [1~81줄](evidence/cpu_mem512_cpu50_run1/monitor.log#L1-L81)<br>[result.txt](evidence/cpu_mem512_cpu50_run1/result.txt) [2~4줄](evidence/cpu_mem512_cpu50_run1/result.txt#L2-L4) |
| Deadlock | PID 존재 증거(`ps -ef \| grep …`) | 리포트 3의 2-3 ① | 멈추고 39초 뒤에도 PID 58351이 살아 있음 | [snapshot.txt](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt) [1~5줄](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt#L1-L5), [12~13줄](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt#L12-L13) |
| | CPU/MEM 변화 정체 증거(`top -H`, `ps -L`) | 리포트 3의 2-1, 2-3 ②③ | 스레드 3개 모두 `%CPU 0.0`, `futex_wait`, 10초 동안 문맥 전환 수와 `VmRSS`(16,408kB) 그대로 | [snapshot.txt](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt) [15~24줄](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt#L15-L24), [26~35줄](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt#L26-L35), [37~47줄](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt#L37-L47)<br>[monitor.log](evidence/deadlock_mem512_cpu50_multitrue_run1/monitor.log) [6~31줄](evidence/deadlock_mem512_cpu50_multitrue_run1/monitor.log#L6-L31) |
| | 마지막 로그 지점(`WAITING… BLOCKED`) | 리포트 3의 2-2 | `17:14:47` 두 스레드의 `WAITING for … (Status: BLOCKED)` 뒤 로그 없음 | [app.log](evidence/deadlock_mem512_cpu50_multitrue_run1/app.log) [39~42줄](evidence/deadlock_mem512_cpu50_multitrue_run1/app.log#L39-L42) |
| | 스레드/락 대기 추론 근거 | 리포트 3의 2-3 ③④, 3절 | 락 대기(`futex_wait`)로 잠든 스레드, 순환 대기 그림, 교착상태 4대 조건 | [app.log](evidence/deadlock_mem512_cpu50_multitrue_run1/app.log) [33~42줄](evidence/deadlock_mem512_cpu50_multitrue_run1/app.log#L33-L42)<br>[snapshot.txt](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt) [18~20줄](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt#L18-L20)<br>[hang_snapshot.txt](evidence/deadlock_mem512_cpu50_multitrue_run1/hang_snapshot.txt) [35~59줄](evidence/deadlock_mem512_cpu50_multitrue_run1/hang_snapshot.txt#L35-L59) |

**CPU 급상승의 세 값은 같은 작업을 잰 것이 아니다.** 앱은 약 3.1초마다 한 번 CPU를 몰아 쓴다. 표의 46.9%는 마지막에서 둘째 작업, 50.0%와 50.5%는 마지막 작업의 값이다.

| 작업 시각(app.log) | 앱의 Current Load | `top` | `burst.log` | 관제 `CPU_MAX` |
|---|---:|---:|---:|---:|
| [17:12:11.235, 39줄](evidence/cpu_mem512_cpu100_run1/app.log#L39) | 49.78% | [50.0%, 534줄](evidence/cpu_mem512_cpu100_run1/top.log#L534) | [13.5% + 35.7%, 263~264줄](evidence/cpu_mem512_cpu100_run1/burst.log#L263-L264) | [**46.9%**, 15줄](evidence/cpu_mem512_cpu100_run1/monitor.log#L15) |
| [17:12:14.352, 40줄](evidence/cpu_mem512_cpu100_run1/app.log#L40) | 50.92% | [**50.0%**, 596줄](evidence/cpu_mem512_cpu100_run1/top.log#L596) | [**50.5%**, 294줄](evidence/cpu_mem512_cpu100_run1/burst.log#L294) | 기록 없음 |

관제는 2초마다 한 줄을 남긴다. `17:12:14`의 기록([16줄](evidence/cpu_mem512_cpu100_run1/monitor.log#L16))은 마지막 작업이 시작되기 직전에 남아 `CPU_MAX`가 0.0%다. 앱은 그 작업 직후(`17:12:14.453`) Watchdog이 종료시켰으므로, 이 작업이 담길 다음 기록(약 `17:12:16`)은 생기지 않았다.

`MULTI_THREAD_ENABLE`의 전후 비교(재현/회피)는 [리포트 3의 4절](#report-3-workaround)에 있다.

---

<a id="try-it"></a>

## 실행해보기

세 장애의 변경 전과 후를 직접 실행해 보는 절차다(테스트 6개). 결과는 리포트의 증거(`evidence/`)와 섞이지 않게 `runs/clean/`에 따로 저장한다(`runs/`는 커밋되지 않는다). **준비를 먼저 하고 1번부터 한 번에 하나씩** 실행한다. 제목의 화살표(▶)를 누르면 명령이 나오고, 명령 아래의 "명령 설명"을 누르면 줄마다 무슨 뜻인지 나온다. 리포트의 OutOfMemory는 1번과 2번을 한 번 더 반복해 2회차까지 기록했다. 똑같이 하려면 명령의 폴더 이름만 `run1`에서 `run2`로 바꿔 다시 실행한다.

<details>
<summary><b>준비. runs/clean 폴더와 터미널 3개</b></summary>

<br>

**① [Mac]** 저장소 폴더(`B4-2`)에서 빈 폴더를 만들고 컨테이너에 연결한다. `docker compose down`은 켜져 있던 `agent-leak` 컨테이너를 지우므로, 그 안에서 하던 작업이 있으면 먼저 끝낸다.

```bash
mkdir -p runs/clean
docker compose down
EVIDENCE_DIR=./runs/clean docker compose up -d --build
docker exec agent-leak ls -A /evidence
```

<details>
<summary>명령 설명</summary>

- `mkdir -p runs/clean`: 결과를 저장할 폴더를 먼저 만든다. Docker가 만들면 root 소유가 되어 앱 계정이 쓰지 못할 수 있다.
- `docker compose down`: 켜져 있던 컨테이너를 지운다.
- `EVIDENCE_DIR=./runs/clean docker compose up -d --build`: 이미지를 새로 만들고(`--build`) 컨테이너를 뒤에서(`-d`) 켠다. `EVIDENCE_DIR`은 컨테이너의 `/evidence`와 연결할 폴더다.
- `docker exec agent-leak ls -A /evidence`: 연결된 폴더의 내용을 본다. **아무것도 나오지 않으면 성공**이다.

</details>

컨테이너의 `/evidence`가 `runs/clean`이다. 전에 실행한 결과가 남아 있으면 폴더 이름을 `runs/clean2`처럼 바꿔 새로 시작한다. 이때는 위 명령뿐 아니라 "결과 비교와 정리"와 보너스의 `grep` 명령에 있는 `runs/clean`도 같은 이름으로 바꾼다.

**② 터미널 3개**를 열고 모두 컨테이너에 들어간다.

```bash
docker exec -it agent-leak bash
```

<details>
<summary>명령 설명</summary>

- `docker exec -it agent-leak bash`: 컨테이너 안에서 셸을 연다. `-it`는 키보드로 입력할 수 있게 터미널을 연결하는 옵션이다.

</details>

| 터미널 | 하는 일 |
|---|---|
| **[관제]** | `monitor.sh`로 2초마다 기록한다. 앱이 끝나면 함께 끝난다 |
| **[확인]** | `top`, `ps`로 기록한다(CPU 테스트는 `cpu_burst.sh`도 함께). 앱이 끝나면 함께 끝난다 |
| **[앱]** | 앱을 실행한다 |

각 테스트의 **번호 순서대로** 붙여 넣는다. [관제]는 앱이 뜰 때까지 최대 2분 기다리므로, 켠 뒤 2분 안에 [앱]을 실행한다.

**끝내는 방법은 두 가지다.** 변경 전의 OutOfMemory와 CPU는 앱이 스스로 끝난다. 나머지 네 테스트는 앱이 스스로 끝나지 않으므로, 충분히 지켜본 뒤 `pkill` 명령을 따로 실행한다. 어느 쪽이든 앱이 끝나면 기록하던 명령도 모두 끝난다. 세 창이 프롬프트로 돌아오면 다음 테스트로 넘어간다.

</details>

<a id="try-1"></a>

<details>
<summary><b>1. OutOfMemory, 변경 전</b> (<code>oom_mem256_cpu50_run1</code>)</summary>

<br>

조건: `MEMORY_LIMIT=256`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`

**① [관제]**

```bash
D=/evidence/oom_mem256_cpu50_run1
mkdir -p $D
./bin/monitor.sh /dev/stdout 2 $D | tee $D/monitor.log
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `./bin/monitor.sh /dev/stdout 2 $D`: 앱이 뜨기를 기다렸다가 상태를 기록한다. 인자는 차례로 **출력할 곳**(화면), **기록 간격**(2초), **경보 때 스냅샷을 저장할 폴더**다. 앱이 끝나면 스스로 끝난다.
- `| tee $D/monitor.log`: 화면에 보여 주면서 파일에도 저장한다.

</details>

**② [확인]**

```bash
D=/evidence/oom_mem256_cpu50_run1
mkdir -p $D
{
  until [ "$(pgrep -c -x agent-leak-app)" -ge 2 ]; do sleep 0.1; done
  PID=$(pgrep -n -x agent-leak-app)
  top -b -d 5 -p $PID > $D/top.log &
  tail --pid=$PID -f /dev/null
  pkill -x top
  wait
}
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `{ ... }`: 안의 명령을 한 묶음으로 만든다. 붙여 넣은 뒤 끝까지 차례로 실행된다.
- `until [ "$(pgrep -c -x agent-leak-app)" -ge 2 ]; do sleep 0.1; done`: 앱이 뜰 때까지 0.1초마다 확인하며 기다린다. 앱은 부모와 자식 프로세스 2개로 뜨므로 2개 이상(`-ge 2`)인지 본다. `-c`는 개수, `-x`는 이름이 정확히 같은 것만 찾는 옵션이다.
- `PID=$(pgrep -n -x agent-leak-app)`: 나중에 뜬 프로세스(`-n`), 즉 실제로 일하는 자식의 번호를 `PID`에 넣는다.
- `top -b -d 5 -p $PID > $D/top.log &`: 앱의 상태를 5초마다(`-d 5`) 글자로(`-b`) 저장한다. `&`는 뒤에서 실행하라는 표시라서 바로 다음 줄로 넘어간다.
- `tail --pid=$PID -f /dev/null`: **앱이 끝날 때까지 여기서 멈춰 기다린다.** `--pid`는 그 프로세스가 끝나면 함께 끝나는 옵션이고, `/dev/null`은 빈 파일이라 화면에는 아무것도 나오지 않는다.
- `pkill -x top`: `top`은 앱이 끝나도 계속 돌기 때문에 끝낸다. 컨테이너 안의 모든 `top`이 끝나므로, 다른 창에서 `top`을 보고 있었다면 함께 닫힌다.
- `wait`: `&`로 뒤에서 실행한 명령이 모두 끝날 때까지 기다린다. 프롬프트가 돌아오면 기록이 모두 저장된 것이다. `Terminated`나 `Done`이 나와도 정상이다.

</details>

**③ [앱]**

```bash
D=/evidence/oom_mem256_cpu50_run1
mkdir -p $D
rm -f $AGENT_LOG_DIR/agent_app.log
export MEMORY_LIMIT=256 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
SECONDS=0; script -qefc ./agent-leak-app $D/app.log; echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `rm -f $AGENT_LOG_DIR/agent_app.log`: 이전 실행의 앱 로그를 지운다. 남아 있으면 관제가 `LOG_IDLE`을 잘못 계산한다.
- `export MEMORY_LIMIT=... `: 이번 테스트의 조건을 정한다. `export`는 앱에도 값이 전달되게 한다.
- `SECONDS=0`: 셸이 1초마다 올리는 시계를 0으로 되돌린다. 앱이 끝난 뒤 이 값이 생존 시간(초)이다.
- `script -qefc ./agent-leak-app $D/app.log`: 앱을 실행하고 화면에 나오는 내용을 `app.log`에도 저장한다. `-q`는 안내 문구 줄이기, `-e`는 앱의 종료 코드 전달, `-f`는 바로바로 저장, `-c`는 실행할 명령을 뜻한다. `script`를 쓰면 종료 직전의 문구까지 남는다.
- `echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt`: 종료 코드와 생존 시간을 화면과 `result.txt`에 남긴다. `$?`는 바로 앞 명령의 종료 코드다. 137은 SIGKILL, 143은 SIGTERM으로 끝났다는 뜻이다.

</details>

✅ **확인:** 약 33초 뒤 [앱]에 `SELF-TERMINATED (Memory Limit Exceeded)`와 `exit_code=137`이 나오고, 세 창이 모두 끝난다. [관제]의 `RSS`는 10MB대에서 260MB대까지 늘어난다.

</details>

<a id="try-2"></a>

<details>
<summary><b>2. OutOfMemory, 변경 후</b> (<code>oom_mem512_cpu50_run1</code>)</summary>

<br>

조건: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`

**① [관제]**

```bash
D=/evidence/oom_mem512_cpu50_run1
mkdir -p $D
./bin/monitor.sh /dev/stdout 2 $D | tee $D/monitor.log
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `./bin/monitor.sh /dev/stdout 2 $D`: 앱이 뜨기를 기다렸다가 상태를 기록한다. 인자는 차례로 **출력할 곳**(화면), **기록 간격**(2초), **경보 때 스냅샷을 저장할 폴더**다. 앱이 끝나면 스스로 끝난다.
- `| tee $D/monitor.log`: 화면에 보여 주면서 파일에도 저장한다.

</details>

**② [확인]**

```bash
D=/evidence/oom_mem512_cpu50_run1
mkdir -p $D
{
  until [ "$(pgrep -c -x agent-leak-app)" -ge 2 ]; do sleep 0.1; done
  PID=$(pgrep -n -x agent-leak-app)
  top -b -d 5 -p $PID > $D/top.log &
  tail --pid=$PID -f /dev/null
  pkill -x top
  wait
}
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `{ ... }`: 안의 명령을 한 묶음으로 만든다. 붙여 넣은 뒤 끝까지 차례로 실행된다.
- `until [ "$(pgrep -c -x agent-leak-app)" -ge 2 ]; do sleep 0.1; done`: 앱이 뜰 때까지 0.1초마다 확인하며 기다린다. 앱은 부모와 자식 프로세스 2개로 뜨므로 2개 이상(`-ge 2`)인지 본다. `-c`는 개수, `-x`는 이름이 정확히 같은 것만 찾는 옵션이다.
- `PID=$(pgrep -n -x agent-leak-app)`: 나중에 뜬 프로세스(`-n`), 즉 실제로 일하는 자식의 번호를 `PID`에 넣는다.
- `top -b -d 5 -p $PID > $D/top.log &`: 앱의 상태를 5초마다(`-d 5`) 글자로(`-b`) 저장한다. `&`는 뒤에서 실행하라는 표시라서 바로 다음 줄로 넘어간다.
- `tail --pid=$PID -f /dev/null`: **앱이 끝날 때까지 여기서 멈춰 기다린다.** `--pid`는 그 프로세스가 끝나면 함께 끝나는 옵션이고, `/dev/null`은 빈 파일이라 화면에는 아무것도 나오지 않는다.
- `pkill -x top`: `top`은 앱이 끝나도 계속 돌기 때문에 끝낸다. 컨테이너 안의 모든 `top`이 끝나므로, 다른 창에서 `top`을 보고 있었다면 함께 닫힌다.
- `wait`: `&`로 뒤에서 실행한 명령이 모두 끝날 때까지 기다린다. 프롬프트가 돌아오면 기록이 모두 저장된 것이다. `Terminated`나 `Done`이 나와도 정상이다.

</details>

**③ [앱]**

```bash
D=/evidence/oom_mem512_cpu50_run1
mkdir -p $D
rm -f $AGENT_LOG_DIR/agent_app.log
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
SECONDS=0; script -qefc ./agent-leak-app $D/app.log; echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `rm -f $AGENT_LOG_DIR/agent_app.log`: 이전 실행의 앱 로그를 지운다. 남아 있으면 관제가 `LOG_IDLE`을 잘못 계산한다.
- `export MEMORY_LIMIT=... `: 이번 테스트의 조건을 정한다. `export`는 앱에도 값이 전달되게 한다.
- `SECONDS=0`: 셸이 1초마다 올리는 시계를 0으로 되돌린다. 앱이 끝난 뒤 이 값이 생존 시간(초)이다.
- `script -qefc ./agent-leak-app $D/app.log`: 앱을 실행하고 화면에 나오는 내용을 `app.log`에도 저장한다. `-q`는 안내 문구 줄이기, `-e`는 앱의 종료 코드 전달, `-f`는 바로바로 저장, `-c`는 실행할 명령을 뜻한다. `script`를 쓰면 종료 직전의 문구까지 남는다.
- `echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt`: 종료 코드와 생존 시간을 화면과 `result.txt`에 남긴다. `$?`는 바로 앞 명령의 종료 코드다. 137은 SIGKILL, 143은 SIGTERM으로 끝났다는 뜻이다.

</details>

**④ [Mac]** [앱]에 `Memory Cache Flushed`가 두 번 나온 뒤(약 2분 15초) 앱을 종료시킨다. 새 터미널 창을 열어 실행한다. 앱이 끝나면 [관제]와 [확인]도 함께 끝난다.

```bash
docker exec agent-leak pkill -TERM -x agent-leak-app
```

<details>
<summary>명령 설명</summary>

- `docker exec agent-leak ...`: Mac에서 컨테이너 안의 명령을 실행한다.
- `pkill -TERM -x agent-leak-app`: 이름이 정확히 같은(`-x`) 프로세스에 종료 요청(SIGTERM)을 보낸다. 그래서 종료 코드가 143(128 + 15)이다.

</details>

✅ **확인:** 약 66초마다 `Memory Cache Flushed`가 나오고 앱이 스스로 끝나지 않는다. 종료시키면 `exit_code=143`이 나온다.

</details>

<a id="try-3"></a>

<details>
<summary><b>3. CPU 과점유, 변경 전</b> (<code>cpu_mem512_cpu100_run1</code>)</summary>

<br>

조건: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=100`, `MULTI_THREAD_ENABLE=false`

**① [관제]**

```bash
D=/evidence/cpu_mem512_cpu100_run1
mkdir -p $D
./bin/monitor.sh /dev/stdout 2 $D | tee $D/monitor.log
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `./bin/monitor.sh /dev/stdout 2 $D`: 앱이 뜨기를 기다렸다가 상태를 기록한다. 인자는 차례로 **출력할 곳**(화면), **기록 간격**(2초), **경보 때 스냅샷을 저장할 폴더**다. 앱이 끝나면 스스로 끝난다.
- `| tee $D/monitor.log`: 화면에 보여 주면서 파일에도 저장한다.

</details>

**② [확인]**

```bash
D=/evidence/cpu_mem512_cpu100_run1
mkdir -p $D
{
  until [ "$(pgrep -c -x agent-leak-app)" -ge 2 ]; do sleep 0.1; done
  PID=$(pgrep -n -x agent-leak-app)
  ./bin/cpu_burst.sh $D/burst.log &
  top -b -d 0.1 -p $PID | grep --line-buffered -E "^top|agent-l" > $D/top.log &
  tail --pid=$PID -f /dev/null
  pkill -x top
  wait
}
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `{ ... }`: 안의 명령을 한 묶음으로 만든다. 붙여 넣은 뒤 끝까지 차례로 실행된다.
- `until [ "$(pgrep -c -x agent-leak-app)" -ge 2 ]; do sleep 0.1; done`: 앱이 뜰 때까지 0.1초마다 확인하며 기다린다. 앱은 부모와 자식 프로세스 2개로 뜨므로 2개 이상(`-ge 2`)인지 본다. `-c`는 개수, `-x`는 이름이 정확히 같은 것만 찾는 옵션이다.
- `PID=$(pgrep -n -x agent-leak-app)`: 나중에 뜬 프로세스(`-n`), 즉 실제로 일하는 자식의 번호를 `PID`에 넣는다.
- `./bin/cpu_burst.sh $D/burst.log &`: 0.1초마다 CPU 사용률을 나노초 단위로 재서 저장한다. `&`는 뒤에서 실행하라는 표시라서 바로 다음 줄로 넘어간다. 앱이 끝나면 스스로 끝난다.
- `top -b -d 0.1 -p $PID`: 앱의 상태를 0.1초마다(`-d 0.1`) 글자로(`-b`) 출력한다.
- `| grep --line-buffered -E "^top|agent-l" > $D/top.log &`: 시각 줄과 앱 줄만 골라 `top.log`에 저장한다. `--line-buffered`는 한 줄씩 바로 저장하는 옵션이다. 여기도 `&`로 뒤에서 실행한다.
- `tail --pid=$PID -f /dev/null`: **앱이 끝날 때까지 여기서 멈춰 기다린다.** `--pid`는 그 프로세스가 끝나면 함께 끝나는 옵션이고, `/dev/null`은 빈 파일이라 화면에는 아무것도 나오지 않는다.
- `pkill -x top`: `top`은 앱이 끝나도 계속 돌기 때문에 끝낸다. 컨테이너 안의 모든 `top`이 끝나므로, 다른 창에서 `top`을 보고 있었다면 함께 닫힌다.
- `wait`: `&`로 뒤에서 실행한 명령이 모두 끝날 때까지 기다린다. 프롬프트가 돌아오면 기록이 모두 저장된 것이다. `Terminated`나 `Done`이 나와도 정상이다.

</details>

**③ [앱]**

```bash
D=/evidence/cpu_mem512_cpu100_run1
mkdir -p $D
rm -f $AGENT_LOG_DIR/agent_app.log
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false
SECONDS=0; script -qefc ./agent-leak-app $D/app.log; echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `rm -f $AGENT_LOG_DIR/agent_app.log`: 이전 실행의 앱 로그를 지운다. 남아 있으면 관제가 `LOG_IDLE`을 잘못 계산한다.
- `export MEMORY_LIMIT=... `: 이번 테스트의 조건을 정한다. `export`는 앱에도 값이 전달되게 한다.
- `SECONDS=0`: 셸이 1초마다 올리는 시계를 0으로 되돌린다. 앱이 끝난 뒤 이 값이 생존 시간(초)이다.
- `script -qefc ./agent-leak-app $D/app.log`: 앱을 실행하고 화면에 나오는 내용을 `app.log`에도 저장한다. `-q`는 안내 문구 줄이기, `-e`는 앱의 종료 코드 전달, `-f`는 바로바로 저장, `-c`는 실행할 명령을 뜻한다. `script`를 쓰면 종료 직전의 문구까지 남는다.
- `echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt`: 종료 코드와 생존 시간을 화면과 `result.txt`에 남긴다. `$?`는 바로 앞 명령의 종료 코드다. 137은 SIGKILL, 143은 SIGTERM으로 끝났다는 뜻이다.

</details>

**④ [확인]** 세 도구의 기록을 비교한다.

```bash
grep "Current Load" $D/app.log | tail -n 3
awk -F'CPU:' '$2 + 0 >= 1' $D/burst.log | tail -n 4
awk '/^top/ { t = $3 } /agent-l/ && $9 > 0 { print t, $9 "%" }' $D/top.log | tail -n 4
sed -nE 's/^\[[^ ]+ ([^]]+)\] PROCESS.*(CPU_MAX.*)/\1 \2/p' $D/monitor.log | tail -n 4
```

<details>
<summary>명령 설명</summary>

- `grep "Current Load" $D/app.log | tail -n 3`: 앱이 약 3.1초마다 남긴 부하 중 마지막 3개를 본다.
- `awk -F'CPU:' '$2 + 0 >= 1' $D/burst.log | tail -n 4`: 줄을 `CPU:`에서 나눠 뒤쪽 값이 1 이상인 줄, 즉 0.1초 실측에서 CPU를 쓴 칸만 고른다.
- `awk '/^top/ { t = $3 } /agent-l/ && $9 > 0 { print t, $9 "%" }' $D/top.log | tail -n 4`: `top`으로 시작하는 줄에서 시각(셋째 칸)을 기억해 두고, 앱 줄의 `%CPU`(아홉째 칸)가 0보다 크면 시각과 함께 출력한다.
- `sed -nE 's/.../\1 \2/p' $D/monitor.log | tail -n 4`: 관제 기록에서 시각과 `CPU_MAX`부터 줄 끝까지만 뽑는다. `CPU_MAX`는 2초 동안의 0.1초 칸 중 가장 큰 값이다.

</details>

시각이 가까운 값끼리 비교한다. 작업이 0.1초 칸 두 개에 걸치면 값이 나뉘므로, 이웃한 두 값을 더하면 `Current Load`와 비슷해진다. `burst.log`는 앱이 끝난 뒤에 파일로 저장되므로 실행 중에는 비어 있을 수 있다. Watchdog이 측정 도중에 앱을 끝내면 마지막 작업의 값이 작게 남거나 빠질 수 있다.

✅ **확인:** 20~40초 뒤 `Current Load`가 50%를 넘고, [앱]에 `CPU Threshold Violated!`, `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`, `exit_code=143`이 나온다. 세 창이 모두 끝난다.

</details>

<a id="try-4"></a>

<details>
<summary><b>4. CPU 과점유, 변경 후</b> (<code>cpu_mem512_cpu50_run1</code>)</summary>

<br>

조건: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`

**① [관제]**

```bash
D=/evidence/cpu_mem512_cpu50_run1
mkdir -p $D
./bin/monitor.sh /dev/stdout 2 $D | tee $D/monitor.log
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `./bin/monitor.sh /dev/stdout 2 $D`: 앱이 뜨기를 기다렸다가 상태를 기록한다. 인자는 차례로 **출력할 곳**(화면), **기록 간격**(2초), **경보 때 스냅샷을 저장할 폴더**다. 앱이 끝나면 스스로 끝난다.
- `| tee $D/monitor.log`: 화면에 보여 주면서 파일에도 저장한다.

</details>

**② [확인]**

```bash
D=/evidence/cpu_mem512_cpu50_run1
mkdir -p $D
{
  until [ "$(pgrep -c -x agent-leak-app)" -ge 2 ]; do sleep 0.1; done
  PID=$(pgrep -n -x agent-leak-app)
  ./bin/cpu_burst.sh $D/burst.log &
  top -b -d 0.1 -p $PID | grep --line-buffered -E "^top|agent-l" > $D/top.log &
  tail --pid=$PID -f /dev/null
  pkill -x top
  wait
}
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `{ ... }`: 안의 명령을 한 묶음으로 만든다. 붙여 넣은 뒤 끝까지 차례로 실행된다.
- `until [ "$(pgrep -c -x agent-leak-app)" -ge 2 ]; do sleep 0.1; done`: 앱이 뜰 때까지 0.1초마다 확인하며 기다린다. 앱은 부모와 자식 프로세스 2개로 뜨므로 2개 이상(`-ge 2`)인지 본다. `-c`는 개수, `-x`는 이름이 정확히 같은 것만 찾는 옵션이다.
- `PID=$(pgrep -n -x agent-leak-app)`: 나중에 뜬 프로세스(`-n`), 즉 실제로 일하는 자식의 번호를 `PID`에 넣는다.
- `./bin/cpu_burst.sh $D/burst.log &`: 0.1초마다 CPU 사용률을 나노초 단위로 재서 저장한다. `&`는 뒤에서 실행하라는 표시라서 바로 다음 줄로 넘어간다. 앱이 끝나면 스스로 끝난다.
- `top -b -d 0.1 -p $PID`: 앱의 상태를 0.1초마다(`-d 0.1`) 글자로(`-b`) 출력한다.
- `| grep --line-buffered -E "^top|agent-l" > $D/top.log &`: 시각 줄과 앱 줄만 골라 `top.log`에 저장한다. `--line-buffered`는 한 줄씩 바로 저장하는 옵션이다. 여기도 `&`로 뒤에서 실행한다.
- `tail --pid=$PID -f /dev/null`: **앱이 끝날 때까지 여기서 멈춰 기다린다.** `--pid`는 그 프로세스가 끝나면 함께 끝나는 옵션이고, `/dev/null`은 빈 파일이라 화면에는 아무것도 나오지 않는다.
- `pkill -x top`: `top`은 앱이 끝나도 계속 돌기 때문에 끝낸다. 컨테이너 안의 모든 `top`이 끝나므로, 다른 창에서 `top`을 보고 있었다면 함께 닫힌다.
- `wait`: `&`로 뒤에서 실행한 명령이 모두 끝날 때까지 기다린다. 프롬프트가 돌아오면 기록이 모두 저장된 것이다. `Terminated`나 `Done`이 나와도 정상이다.

</details>

**③ [앱]**

```bash
D=/evidence/cpu_mem512_cpu50_run1
mkdir -p $D
rm -f $AGENT_LOG_DIR/agent_app.log
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
SECONDS=0; script -qefc ./agent-leak-app $D/app.log; echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `rm -f $AGENT_LOG_DIR/agent_app.log`: 이전 실행의 앱 로그를 지운다. 남아 있으면 관제가 `LOG_IDLE`을 잘못 계산한다.
- `export MEMORY_LIMIT=... `: 이번 테스트의 조건을 정한다. `export`는 앱에도 값이 전달되게 한다.
- `SECONDS=0`: 셸이 1초마다 올리는 시계를 0으로 되돌린다. 앱이 끝난 뒤 이 값이 생존 시간(초)이다.
- `script -qefc ./agent-leak-app $D/app.log`: 앱을 실행하고 화면에 나오는 내용을 `app.log`에도 저장한다. `-q`는 안내 문구 줄이기, `-e`는 앱의 종료 코드 전달, `-f`는 바로바로 저장, `-c`는 실행할 명령을 뜻한다. `script`를 쓰면 종료 직전의 문구까지 남는다.
- `echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt`: 종료 코드와 생존 시간을 화면과 `result.txt`에 남긴다. `$?`는 바로 앞 명령의 종료 코드다. 137은 SIGKILL, 143은 SIGTERM으로 끝났다는 뜻이다.

</details>

**④ [Mac]** [앱]에 `Starting cooldown`이 두 번 나온 뒤(약 1분 30초~2분 20초) 앱을 종료시킨다. 새 터미널 창을 열어 실행한다. 앱이 끝나면 [관제]와 [확인]도 함께 끝난다.

```bash
docker exec agent-leak pkill -TERM -x agent-leak-app
```

<details>
<summary>명령 설명</summary>

- `docker exec agent-leak ...`: Mac에서 컨테이너 안의 명령을 실행한다.
- `pkill -TERM -x agent-leak-app`: 이름이 정확히 같은(`-x`) 프로세스에 종료 요청(SIGTERM)을 보낸다. 그래서 종료 코드가 143(128 + 15)이다.

</details>

**⑤ [확인]** 세 도구의 기록을 비교한다.

```bash
grep "Current Load" $D/app.log | tail -n 3
awk -F'CPU:' '$2 + 0 >= 1' $D/burst.log | tail -n 4
awk '/^top/ { t = $3 } /agent-l/ && $9 > 0 { print t, $9 "%" }' $D/top.log | tail -n 4
sed -nE 's/^\[[^ ]+ ([^]]+)\] PROCESS.*(CPU_MAX.*)/\1 \2/p' $D/monitor.log | tail -n 4
```

<details>
<summary>명령 설명</summary>

- `grep "Current Load" $D/app.log | tail -n 3`: 앱이 약 3.1초마다 남긴 부하 중 마지막 3개를 본다.
- `awk -F'CPU:' '$2 + 0 >= 1' $D/burst.log | tail -n 4`: 줄을 `CPU:`에서 나눠 뒤쪽 값이 1 이상인 줄, 즉 0.1초 실측에서 CPU를 쓴 칸만 고른다.
- `awk '/^top/ { t = $3 } /agent-l/ && $9 > 0 { print t, $9 "%" }' $D/top.log | tail -n 4`: `top`으로 시작하는 줄에서 시각(셋째 칸)을 기억해 두고, 앱 줄의 `%CPU`(아홉째 칸)가 0보다 크면 시각과 함께 출력한다.
- `sed -nE 's/.../\1 \2/p' $D/monitor.log | tail -n 4`: 관제 기록에서 시각과 `CPU_MAX`부터 줄 끝까지만 뽑는다. `CPU_MAX`는 2초 동안의 0.1초 칸 중 가장 큰 값이다.

</details>

시각이 가까운 값끼리 비교한다. 작업이 0.1초 칸 두 개에 걸치면 값이 나뉘므로, 이웃한 두 값을 더하면 `Current Load`와 비슷해진다. `burst.log`는 앱이 끝난 뒤에 파일로 저장되므로 실행 중에는 비어 있을 수 있다. `Current Load`와 시각이 맞지 않는 값은 `MemoryWorker`가 메모리를 늘릴 때 쓴 CPU로 보인다(이 조건에서는 두 작업이 함께 돈다).

✅ **확인:** 부하가 50%에 닿으면 `Starting cooldown`과 함께 내려가고, Watchdog은 나오지 않으며 앱이 스스로 끝나지 않는다. 종료시키면 `exit_code=143`이 나온다.

</details>

<a id="try-5"></a>

<details>
<summary><b>5. Deadlock, 변경 전</b> (<code>deadlock_mem512_cpu50_multitrue_run1</code>)</summary>

<br>

조건: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=true`

**① [관제]**

```bash
D=/evidence/deadlock_mem512_cpu50_multitrue_run1
mkdir -p $D
./bin/monitor.sh /dev/stdout 2 $D | tee $D/monitor.log
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `./bin/monitor.sh /dev/stdout 2 $D`: 앱이 뜨기를 기다렸다가 상태를 기록한다. 인자는 차례로 **출력할 곳**(화면), **기록 간격**(2초), **경보 때 스냅샷을 저장할 폴더**다. 앱이 끝나면 스스로 끝난다.
- `| tee $D/monitor.log`: 화면에 보여 주면서 파일에도 저장한다.

</details>

**② [앱]**

```bash
D=/evidence/deadlock_mem512_cpu50_multitrue_run1
mkdir -p $D
rm -f $AGENT_LOG_DIR/agent_app.log
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=true
SECONDS=0; script -qefc ./agent-leak-app $D/app.log; echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `rm -f $AGENT_LOG_DIR/agent_app.log`: 이전 실행의 앱 로그를 지운다. 남아 있으면 관제가 `LOG_IDLE`을 잘못 계산한다.
- `export MEMORY_LIMIT=... `: 이번 테스트의 조건을 정한다. `export`는 앱에도 값이 전달되게 한다.
- `SECONDS=0`: 셸이 1초마다 올리는 시계를 0으로 되돌린다. 앱이 끝난 뒤 이 값이 생존 시간(초)이다.
- `script -qefc ./agent-leak-app $D/app.log`: 앱을 실행하고 화면에 나오는 내용을 `app.log`에도 저장한다. `-q`는 안내 문구 줄이기, `-e`는 앱의 종료 코드 전달, `-f`는 바로바로 저장, `-c`는 실행할 명령을 뜻한다. `script`를 쓰면 종료 직전의 문구까지 남는다.
- `echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt`: 종료 코드와 생존 시간을 화면과 `result.txt`에 남긴다. `$?`는 바로 앞 명령의 종료 코드다. 137은 SIGKILL, 143은 SIGTERM으로 끝났다는 뜻이다.

</details>

**③ [확인]** [앱]이 `Status: BLOCKED` 두 줄 뒤로 멈추고, [관제]에 `ALERT:HANG`과 `SNAPSHOT saved`가 나온 뒤(실행하고 약 20초) 스레드 상태를 저장한다. 약 10초 걸린다. 그보다 일찍 하면 관제가 스택을 읽느라 스레드를 잠깐 깨워, 멈춘 앱인데도 문맥 전환 수가 늘어 보일 수 있다.

```bash
D=/evidence/deadlock_mem512_cpu50_multitrue_run1
PID=$(pgrep -n -x agent-leak-app)
{
  date; ps -ef | grep "[a]gent-leak-app"
  ps -L -o pid,tid,stat,time,wchan:20,comm -p $PID
  grep ctxt /proc/$PID/task/*/status
  sleep 10; date
  grep ctxt /proc/$PID/task/*/status
  top -H -b -n 1 -p $PID
} | tee $D/snapshot.txt
```

<details>
<summary>명령 설명</summary>

- `D=...`, `PID=$(pgrep -n -x agent-leak-app)`: 저장할 폴더와, 실제로 일하는 앱 프로세스의 번호를 정한다.
- `{ ... } | tee $D/snapshot.txt`: 안의 명령들이 출력한 내용을 화면에 보여 주면서 한 파일에 저장한다.
- `date`: 확인한 시각을 남긴다.
- `ps -ef | grep "[a]gent-leak-app"`: 프로세스가 살아 있는지 본다. `[a]`로 쓰면 `grep` 명령 자신은 결과에서 빠진다.
- `ps -L -o ... -p $PID`: 스레드마다 한 줄씩 보여 준다. `STAT`은 상태, `WCHAN`은 커널에서 잠든 위치다. `futex_wait`이면 락 등을 기다리는 중이고, `do_select`면 정해진 시간 동안 쉬는 중이다.
- `grep ctxt /proc/$PID/task/*/status`: 스레드마다 문맥 전환 횟수(CPU를 받았다 놓은 횟수)를 본다.
- `sleep 10` 뒤 다시 `grep ctxt ...`: 10초 뒤의 횟수와 비교한다. **같으면 그동안 한 번도 실행되지 않은 것**이고, 늘었으면 일하고 있는 것이다.
- `top -H -b -n 1 -p $PID`: 스레드별(`-H`) CPU와 메모리를 한 번(`-n 1`) 출력한다.

</details>

**④ [Mac]** 저장이 끝나면 앱을 종료시킨다. 새 터미널 창을 열어 실행한다. 앱이 끝나면 [관제]도 함께 끝난다([확인]은 저장을 마치고 이미 끝나 있다).

```bash
docker exec agent-leak pkill -TERM -x agent-leak-app
```

<details>
<summary>명령 설명</summary>

- `docker exec agent-leak ...`: Mac에서 컨테이너 안의 명령을 실행한다.
- `pkill -TERM -x agent-leak-app`: 이름이 정확히 같은(`-x`) 프로세스에 종료 요청(SIGTERM)을 보낸다. 그래서 종료 코드가 143(128 + 15)이다.

</details>

✅ **확인:** [앱]은 `BLOCKED` 두 줄 뒤로 아무것도 나오지 않는다. [관제]에는 `LOG_IDLE`이 계속 커지다가 멈춘 지 약 11초 뒤 `ALERT:HANG`이 나오고 `hang_snapshot.txt`가 저장된다. `snapshot.txt`에서 스레드 3개가 모두 `futex_wait`(커널에 따라 `futex_wait_queue`)이고 문맥 전환 수 1차와 2차가 같다. 종료시키면 `exit_code=143`이 나온다.

</details>

<a id="try-6"></a>

<details>
<summary><b>6. Deadlock, 변경 후</b> (<code>deadlock_mem512_cpu50_multifalse_run1</code>)</summary>

<br>

조건: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`

**① [관제]**

```bash
D=/evidence/deadlock_mem512_cpu50_multifalse_run1
mkdir -p $D
./bin/monitor.sh /dev/stdout 2 $D | tee $D/monitor.log
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `./bin/monitor.sh /dev/stdout 2 $D`: 앱이 뜨기를 기다렸다가 상태를 기록한다. 인자는 차례로 **출력할 곳**(화면), **기록 간격**(2초), **경보 때 스냅샷을 저장할 폴더**다. 앱이 끝나면 스스로 끝난다.
- `| tee $D/monitor.log`: 화면에 보여 주면서 파일에도 저장한다.

</details>

**② [앱]**

```bash
D=/evidence/deadlock_mem512_cpu50_multifalse_run1
mkdir -p $D
rm -f $AGENT_LOG_DIR/agent_app.log
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
SECONDS=0; script -qefc ./agent-leak-app $D/app.log; echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt
```

<details>
<summary>명령 설명</summary>

- `D=/evidence/...`: 저장할 폴더의 경로를 `D`에 넣는다. 뒤에서는 `$D`로 쓴다. `D`는 이 창에서만 쓸 수 있어 창마다 다시 정한다.
- `mkdir -p $D`: 폴더를 만든다. `-p`는 이미 있어도 오류를 내지 않는 옵션이다. `/evidence`는 Mac의 `runs/clean`과 연결되어 있다.
- `rm -f $AGENT_LOG_DIR/agent_app.log`: 이전 실행의 앱 로그를 지운다. 남아 있으면 관제가 `LOG_IDLE`을 잘못 계산한다.
- `export MEMORY_LIMIT=... `: 이번 테스트의 조건을 정한다. `export`는 앱에도 값이 전달되게 한다.
- `SECONDS=0`: 셸이 1초마다 올리는 시계를 0으로 되돌린다. 앱이 끝난 뒤 이 값이 생존 시간(초)이다.
- `script -qefc ./agent-leak-app $D/app.log`: 앱을 실행하고 화면에 나오는 내용을 `app.log`에도 저장한다. `-q`는 안내 문구 줄이기, `-e`는 앱의 종료 코드 전달, `-f`는 바로바로 저장, `-c`는 실행할 명령을 뜻한다. `script`를 쓰면 종료 직전의 문구까지 남는다.
- `echo "exit_code=$? survived_sec=$SECONDS" | tee $D/result.txt`: 종료 코드와 생존 시간을 화면과 `result.txt`에 남긴다. `$?`는 바로 앞 명령의 종료 코드다. 137은 SIGKILL, 143은 SIGTERM으로 끝났다는 뜻이다.

</details>

**③ [확인]** 변경 전에 멈췄던 9초를 훨씬 넘긴 뒤(약 1분), 스레드 상태를 저장한다. 약 10초 걸린다.

```bash
D=/evidence/deadlock_mem512_cpu50_multifalse_run1
PID=$(pgrep -n -x agent-leak-app)
{
  date; ps -ef | grep "[a]gent-leak-app"
  ps -L -o pid,tid,stat,time,wchan:20,comm -p $PID
  grep ctxt /proc/$PID/task/*/status
  sleep 10; date
  grep ctxt /proc/$PID/task/*/status
  top -H -b -n 1 -p $PID
} | tee $D/snapshot.txt
```

<details>
<summary>명령 설명</summary>

- `D=...`, `PID=$(pgrep -n -x agent-leak-app)`: 저장할 폴더와, 실제로 일하는 앱 프로세스의 번호를 정한다.
- `{ ... } | tee $D/snapshot.txt`: 안의 명령들이 출력한 내용을 화면에 보여 주면서 한 파일에 저장한다.
- `date`: 확인한 시각을 남긴다.
- `ps -ef | grep "[a]gent-leak-app"`: 프로세스가 살아 있는지 본다. `[a]`로 쓰면 `grep` 명령 자신은 결과에서 빠진다.
- `ps -L -o ... -p $PID`: 스레드마다 한 줄씩 보여 준다. `STAT`은 상태, `WCHAN`은 커널에서 잠든 위치다. `futex_wait`이면 락 등을 기다리는 중이고, `do_select`면 정해진 시간 동안 쉬는 중이다.
- `grep ctxt /proc/$PID/task/*/status`: 스레드마다 문맥 전환 횟수(CPU를 받았다 놓은 횟수)를 본다.
- `sleep 10` 뒤 다시 `grep ctxt ...`: 10초 뒤의 횟수와 비교한다. **같으면 그동안 한 번도 실행되지 않은 것**이고, 늘었으면 일하고 있는 것이다.
- `top -H -b -n 1 -p $PID`: 스레드별(`-H`) CPU와 메모리를 한 번(`-n 1`) 출력한다.

</details>

**④ [Mac]** [앱]의 로그가 계속 나오는 것을 확인하고 앱을 종료시킨다. 새 터미널 창을 열어 실행한다. 앱이 끝나면 [관제]도 함께 끝난다([확인]은 저장을 마치고 이미 끝나 있다).

```bash
docker exec agent-leak pkill -TERM -x agent-leak-app
```

<details>
<summary>명령 설명</summary>

- `docker exec agent-leak ...`: Mac에서 컨테이너 안의 명령을 실행한다.
- `pkill -TERM -x agent-leak-app`: 이름이 정확히 같은(`-x`) 프로세스에 종료 요청(SIGTERM)을 보낸다. 그래서 종료 코드가 143(128 + 15)이다.

</details>

✅ **확인:** `BLOCKED` 없이 [앱]의 로그가 계속 나온다. `snapshot.txt`에서 워커 2개의 문맥 전환 수가 1차보다 2차에 늘어 있다. 종료시키면 `exit_code=143`이 나온다.

</details>

<details>
<summary><b>결과 비교와 정리</b></summary>

<br>

**[Mac]** 저장소 폴더에서 테스트 6개의 종료 코드와 생존 시간, 핵심 로그를 모아 본다.

```bash
grep -H . runs/clean/*/result.txt
grep -HE "SELF-TERMINATED|WATCHDOG|BLOCKED|Cache Flushed" runs/clean/*/app.log
```

<details>
<summary>명령 설명</summary>

- `grep -H . 파일들`: 모든 줄을 파일 이름과 함께(`-H`) 보여 준다. `.`은 아무 글자나 하나라는 뜻이라 빈 줄만 빠진다.
- `grep -HE "A|B" 파일들`: `A`나 `B`가 있는 줄을 찾는다.

</details>

✅ **확인:** `oom_mem256_cpu50_run1`만 137이고 나머지는 143이다. 143은 CPU 변경 전에서는 Watchdog이, 나머지에서는 `pkill`로 직접 종료시킨 것이므로 `app.log`의 `WATCHDOG` 줄로 구분한다. 직접 종료시킨 테스트의 생존 시간은 `pkill`을 실행한 때에 따라 달라진다.

끝나면 원래 폴더(`evidence/`)로 다시 연결한다. `runs/clean/`의 기록은 그대로 남는다.

```bash
docker compose down && docker compose up -d
```

<details>
<summary>명령 설명</summary>

- `docker compose down && docker compose up -d`: 컨테이너를 지우고, 성공하면(`&&`) 다시 켠다. `EVIDENCE_DIR`을 주지 않았으므로 기본 폴더 `evidence/`에 연결된다.

</details>

</details>

---

<a id="report-1"></a>

# 리포트 1. OutOfMemory

**[Bug] OutOfMemory - 메모리가 해제되지 않고 쌓여 약 33초 만에 MemoryGuard가 프로세스를 강제 종료**

## 1. Description (현상 설명)

**어떤 현상이 발생했는가?**
- 앱의 메모리(RSS)가 약 3초마다 25MB쯤 늘다가, 약 33초 뒤 `SELF-TERMINATED (Memory Limit Exceeded)`를 남기고 프로세스가 사라진다.
- 종료 코드는 137(128 + 9), 즉 SIGKILL로 강제 종료됐다.
- 사용자의 조작 없이 1회차, 2회차 모두 발생했고, 생존 시간은 32.7초와 32.8초였다.

**언제, 어떤 조건에서 발생했는가?**
- 조건: `MEMORY_LIMIT=256`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`
- 대표 실행: 2026-12-31 17:05:36에 시작, 17:06:09에 종료(PID 40, [oom_mem256_cpu50_run1](evidence/oom_mem256_cpu50_run1))
- 재현 경로: [실행해보기 1번](#try-1)(변경 전, 256). [관제]에서 `monitor.sh` 실행 → [확인]에서 `top` 기록 → [앱]에서 위 조건으로 앱 실행 → 약 33초 뒤 스스로 종료된다. 변경 후(512)는 [2번](#try-2)이다.

## 2. Evidence & Logs (증거 자료)

### 2-1. monitor.sh 관제 로그

([monitor.log](evidence/oom_mem256_cpu50_run1/monitor.log) 발췌, 일부 항목 생략) RSS만 18.1MB에서 267.9MB로 늘고, CPU는 0~2.0%에 머문다. 종료 전에 관제가 경보를 두 번 남겼다.

```text
[17:05:38] PID:40 CPU:1.0% MEM:0.11% RSS:18.1MB   STATE:R
[17:05:46] PID:40 CPU:2.0% MEM:0.58% RSS:92.9MB   STATE:S
[17:05:46] ALERT:MEM_GROWTH PID:40 RSS rising for 5 samples (18MB -> 92MB)
[17:05:54] PID:40 CPU:2.0% MEM:1.04% RSS:167.9MB  STATE:S
[17:06:00] PID:40 CPU:1.5% MEM:1.36% RSS:217.9MB  STATE:S
[17:06:00] ALERT:MEM_HIGH PID:40 RSS:217.9MB >= 80% of MEMORY_LIMIT 256MB
[17:06:08] PID:40 CPU:0.0% MEM:1.67% RSS:267.9MB  STATE:S
[17:06:09] PID:40 NOT RUNNING
```

`MEM`은 시스템 전체 메모리(약 16GB) 대비 비율이라 작게 나온다. 관제는 2초 간격이라 종료 직전의 마지막 25MB는 기록되지 않았다.

### 2-2. 프로그램 실행 로그 핵심 구간

([app.log](evidence/oom_mem256_cpu50_run1/app.log)) 종료 직전과 직후

```text
17:06:06,177 [INFO] [MemoryWorker] Current Heap: 250MB
17:06:09,227 [INFO] [MemoryWorker] Current Heap: 275MB
17:06:09,227 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
17:06:09,227 [CRITICAL] [MemoryGuard] Self-terminating process 40 to prevent system instability.
>>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<
Killed
```

종료 코드는 137이었다([result.txt](evidence/oom_mem256_cpu50_run1/result.txt)). 로그의 `Self-terminating process 40`과 관제의 `PID:40 NOT RUNNING`이 같은 프로세스를 가리킨다.

### 2-3. 시스템 도구(top) 출력

([top.log](evidence/oom_mem256_cpu50_run1/top.log)) 앱이 살아 있는 동안 약 5초마다 `top -b -d1 -n2 -p PID`를 실행해 두 번째 화면을 남겼다. 기록한 7번의 앱 줄 전체다.

```text
시각       PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
17:05:37    40 agent     30  10   23156  18272   9764 S   0.0   0.1   0:00.05 agent-l+
17:05:42    40 agent     30  10   74364  69480   9764 S   0.0   0.4   0:00.12 agent-l+
17:05:48    40 agent     30  10  125572 120688   9764 S   4.0   0.7   0:00.20 agent-l+
17:05:53    40 agent     30  10  151176 146292   9764 S   0.0   0.9   0:00.24 agent-l+
17:05:58    40 agent     30  10  202384 197500   9764 S   0.0   1.2   0:00.32 agent-l+
17:06:03    40 agent     30  10  253592 248708   9764 S   4.0   1.5   0:00.39 agent-l+
17:06:08    40 agent     30  10  279196 274312   9764 S   0.0   1.7   0:00.43 agent-l+
```

| 열 | 뜻 | 이 기록에서 보이는 것 |
|---|---|---|
| RES | 실제로 RAM에 올라와 있는 메모리(KiB). 관제의 RSS와 같은 값 | 18,272 → 274,312KiB(약 268MB)로 한 번도 줄지 않고 늘었다 |
| SHR | RES 중 파일(프로그램, 라이브러리)에서 읽어 와 다른 프로세스와 나눠 쓸 수 있는 부분 | 9,764KiB 그대로였다. 늘어난 것은 프로그램 파일이 아니라 실행 중에 만든 데이터다 |
| %CPU | 그 기록을 찍은 1초 동안의 CPU 사용률 | 0~4%. 메모리를 늘리는 데 CPU는 거의 쓰지 않는다 |
| TIME+ | 시작한 뒤 지금까지 쓴 CPU 시간의 누적값(분:초.100분의1초). 시각이 아니다 | 31초 동안 0.05초 → 0.43초, 즉 CPU를 0.38초(평균 약 1.2%) 썼다 |

### 2-4. 시각 순서

| 시각 | PID 40의 상태 | 출처 |
|---|---|---|
| 17:05:36.635 | 앱 시작(`Agent listening at port 15034`) | app.log |
| 17:05:38 | RSS 18.1MB, 관제의 첫 기록 | monitor.log |
| 17:05:46 | `ALERT:MEM_GROWTH`(5회 연속 줄지 않고 증가, 누수 의심) | monitor.log |
| 17:06:00 | `ALERT:MEM_HIGH`(RSS 217.9MB, 한도의 80% 이상) | monitor.log |
| 17:06:09.227 | Heap 275MB ≥ 256MB, MemoryGuard 종료 선언 | app.log |
| 17:06:09 | `NOT RUNNING`, 종료 코드 137 | monitor.log, result.txt |

## 3. Root Cause Analysis (원인 분석)

### 수집된 증거를 바탕으로 한 기술적 원인

**메모리 누수로 판단한 근거**
- 로그의 Heap이 25, 50, … 275MB로 한 번도 줄지 않고 일정하게 늘었다(약 8MB/초).
- 관제의 RSS와 `top`의 RES도 함께 늘었다. 숫자만 예약된 것이 아니라 물리 메모리를 실제로 차지했다.
- 따라서 할당한 데이터를 계속 참조해 해제하지 못하는 누수로 추론했다. 소스 코드로 확인한 것은 아니다.

**MemoryGuard의 보호 정책** (로그와 실험으로 추론했다)

| 항목 | 정책 | 근거 |
|---|---|---|
| 종료시키는 주체 | 커널이 아니라 앱 자신(`MemoryGuard`) | 종료 직전 시스템 메모리 대비 이 프로세스의 비율은 1.67%, 컨테이너 상한은 1GB로 여유가 있었다. 종료를 알린 로그의 주체가 `[MemoryGuard]`다 |
| 기준 | `MEMORY_LIMIT`(MB)을 한도로 삼는다 | `(275MB >= 256MB)`에서 종료했다 |
| 검사 시점 | 25MB를 **할당한 뒤에** 검사한다. 걸리는 순간에는 이미 한도를 넘어 있을 수 있다 | 한도 256에서 250MB는 통과하고 275MB에서 걸렸다(19MB 초과). 512는 525MB에서 걸렸다(13MB 초과) |
| 한도 256 | SIGKILL로 즉시 종료(종료 코드 137) | `Self-terminating process …`, 1회차와 2회차 모두 137 |
| 한도 512 | 종료하지 않고 캐시를 비운 뒤 계속 실행 | `Memory Usage Reached Limit (525MB). Starting cleanup...`(4절) |

앱은 부팅할 때도 256에는 `WARNING: Recommend Over 256MB`를, 512에는 `OK`를 표시한다. 권장값을 넘지 못한 한도에서는 종료를, 넘은 한도에서는 정리 후 계속 실행을 고르는 것으로 보인다. 정확한 경계값은 이번 테스트로 확인하지 않았다.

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

변경 전(256) → 변경 후(512)를 한 회차로 묶어 **2회차까지** 실행했다. 256과 512를 각각 2번씩, 모두 4번이다.

![메모리 추이](evidence/oom.svg)

| 회차 | 구분 | MEMORY_LIMIT | PID | 앱 시작 | 한도에 걸린 순간의 로그 | 생존 시간 | 최대 RSS | 종료 코드 | 원본 |
|---:|---|---:|---:|---|---|---:|---:|---:|---|
| 1 | Before | 256 | 40 | 17:05:36.635 | 17:06:09.227 `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED` | 32.7초 | 267.9MB | 137 | [폴더](evidence/oom_mem256_cpu50_run1) |
| 1 | **After** | **512** | 3621 | 17:06:14.395 | 17:07:18.464, 17:08:24.521 `Memory Usage Reached Limit (525MB). Starting cleanup...` | **140초 이상** | 513.1MB | 143(관찰 종료) | [폴더](evidence/oom_mem512_cpu50_run1) |
| 2 | Before | 256 | 18464 | 17:08:40.499 | 17:09:13.081 `Memory limit exceeded (275MB >= 256MB)` → `SELF-TERMINATED` | 32.8초 | 268.1MB | 137 | [폴더](evidence/oom_mem256_cpu50_run2) |
| 2 | **After** | **512** | 22049 | 17:09:18.226 | 17:10:22.323, 17:11:28.369 `Memory Usage Reached Limit (525MB). Starting cleanup...` | **140초 이상** | 514.5MB | 143(관찰 종료) | [폴더](evidence/oom_mem512_cpu50_run2) |

**변경 전 로그** ([app.log](evidence/oom_mem256_cpu50_run1/app.log)): 한도를 넘으면 종료한다.

```text
17:06:09,227 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
17:06:09,227 [CRITICAL] [MemoryGuard] Self-terminating process 40 to prevent system instability.
>>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<
```

**변경 후 로그** ([app.log](evidence/oom_mem512_cpu50_run1/app.log)): 한도를 넘으면 메모리를 비우고 계속 실행한다.

```text
17:07:18,464 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
17:07:18,474 [INFO] [System] Memory Cache Flushed. Process Stabilized.
```

같은 순간 관제에서도 RSS가 513.1MB에서 13.7MB로 떨어졌다([monitor.log](evidence/oom_mem512_cpu50_run1/monitor.log)).

```text
[17:07:18] PID:3621 RSS:513.1MB
[17:07:20] PID:3621 RSS:13.7MB
[17:07:20] RESOLVED:MEM_HIGH PID:3621
```

이 정리는 약 66초 간격으로 회차마다 2번 일어났다. 한도를 올려 시간만 번 것이 아니라, 한도를 넘었을 때의 동작이 "종료"에서 "정리 후 계속"으로 바뀌었다. 다만 140초까지만 관찰했으므로 그 뒤의 안정성은 확인하지 않았다.

### 근본적 해결을 위한 추가 제안

- 쌓인 데이터를 한도 도달 전에 주기적으로 해제한다.
- 할당하기 **전에** 한도를 검사한다. 지금은 할당한 뒤에 검사해 한도를 최대 25MB 가까이 넘는다.
- 권장값을 넘지 못하는 `MEMORY_LIMIT`(256 이하)은 경고에 그치지 말고 부팅 단계에서 막는다.
- 한도의 80% 같은 지점에서 미리 경고해 대응할 시간을 확보한다(`monitor.sh`의 `MEM_HIGH`, `MEM_GROWTH` 경보가 이 역할을 한다).

---

<a id="report-2"></a>

# 리포트 2. CPU 과점유

**[Bug] CPU 과점유 - CpuWorker 부하가 50%를 넘어 Watchdog이 프로세스를 SIGTERM으로 종료**

## 1. Description (현상 설명)

**어떤 현상이 발생했는가?**
- CpuWorker의 부하(`Current Load`)가 5%에서 약 3.1초마다 오르다가, 50%를 넘는 순간 `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`과 함께 프로세스가 종료된다.
- 종료 코드는 143(128 + 15), 즉 SIGTERM으로 종료됐다. 생존 시간은 30.3초였다.

**언제, 어떤 조건에서 발생했는가?**
- 조건: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=100`, `MULTI_THREAD_ENABLE=false`
- 실행: 2026-12-31 17:11:44에 시작, 17:12:14에 종료(PID 36865, [cpu_mem512_cpu100_run1](evidence/cpu_mem512_cpu100_run1))
- 재현 경로: [실행해보기 3번](#try-3)(변경 전, 100). [관제]에서 `monitor.sh` 실행 → [확인]에서 `top`과 `cpu_burst.sh` 기록 → [앱]에서 위 조건으로 앱 실행 → 20~40초 뒤 Watchdog이 종료시킨다. 변경 후(50)는 [4번](#try-4)이다. 부하가 오르는 폭이 매번 달라 생존 시간도 실행마다 다르다.

## 2. Evidence & Logs (증거 자료)

### 2-1. monitor.sh 관제 로그

([monitor.log](evidence/cpu_mem512_cpu100_run1/monitor.log) 발췌, 일부 항목 생략) 처음부터 끝까지 같은 PID 36865를 기록했다.

```text
[17:11:50] PID:36865 CPU:0.5% SYS_CPU:3.1% RSS:18.1MB THR:1 STATE:S CPU_MAX:9.2% LOAD:12.91%
[17:11:56] PID:36865 CPU:1.0% SYS_CPU:3.2% RSS:18.1MB THR:1 STATE:S CPU_MAX:18.8% LOAD:19.72%
[17:12:06] PID:36865 CPU:2.5% SYS_CPU:3.3% RSS:18.1MB THR:1 STATE:S CPU_MAX:42.0% LOAD:45.09%
[17:12:06] ALERT:CPU_HIGH PID:36865 CPU_MAX:42.0% LOAD:45.09% >= 45%
[17:12:12] PID:36865 CPU:2.5% SYS_CPU:3.1% RSS:18.1MB THR:1 STATE:S CPU_MAX:46.9% LOAD:49.78%
[17:12:14] PID:36865 NOT RUNNING
```

- `LOAD`는 앱 로그의 마지막 `Current Load`, `CPU`는 2초 평균, `CPU_MAX`는 그 2초를 0.1초 칸으로 나눠 잰 값 중 최댓값이다.
- 2초 평균 `CPU`는 최대 2.5%였지만, `CPU_MAX`는 9.2%에서 46.9%까지 올랐다. 앱이 약 3.1초마다 한 번, 0.1초 안에 CPU를 몰아 쓰기 때문이다(2-3).
- 시스템 전체(`SYS_CPU`)는 2.5~3.4%로 거의 그대로였다. 시스템 전체가 아니라 이 프로세스의 부하만 올랐다.

### 2-2. 프로그램 실행 로그 핵심 구간

([app.log](evidence/cpu_mem512_cpu100_run1/app.log)) 마지막 줄들

```text
17:12:08,117 [INFO] [CpuWorker] Current Load: 48.95%
17:12:11,235 [INFO] [CpuWorker] Current Load: 49.78%
17:12:14,352 [INFO] [CpuWorker] Current Load: 50.92%
17:12:14,453 [CRITICAL] [CpuWorker] CPU Threshold Violated! (50.919999999999995%).
>>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<
Terminated
```

종료 코드는 143이었다([result.txt](evidence/cpu_mem512_cpu100_run1/result.txt)).

### 2-3. 시스템 도구(top) 출력과 급상승 구간

① **급상승 순간** ([top.log](evidence/cpu_mem512_cpu100_run1/top.log)) 화면 간격을 0.1초로 줄여 기록했다.

```bash
# -b 글자로 출력  -d 0.1 화면 간격(초)  -n 최대 횟수  -p 대상 프로세스
top -b -d 0.1 -n 3000 -p 36865 | grep --line-buffered -E "^top|agent-l" > top.log
```

종료 직전의 연속된 화면 10개를 펼치면, 0%이던 CPU가 마지막 칸에서 갑자기 50%로 뛴다.

```text
0.1초 칸       1     2     3     4     5     6     7     8     9    10
%CPU         0.0   0.0   0.0   0.0   0.0   0.0   0.0   0.0   0.0  50.0   ← 급상승
TIME+(누적) 0.31  0.31  0.31  0.31  0.31  0.31  0.31  0.31  0.31  0.36   ← 이 칸에서만 0.05초 늘었다
```

그 마지막 줄의 원본이다. 같은 순간 앱 로그는 `Current Load: 50.92%`였다(값이 다른 이유는 ②).

```text
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
  36865 agent     30  10   24180  18556   9964 S  50.0   0.1   0:00.36 agent-l+
```

<details>
<summary><b>top.log 읽는 법</b></summary>

<br>

`top.log`는 0.1초마다 찍은 화면을 이어 붙인 파일이다. **두 줄이 화면 하나**다. 앞줄은 화면을 찍은 시각, 뒷줄은 그때의 앱 상태다. 아래는 [595~596줄](evidence/cpu_mem512_cpu100_run1/top.log#L595-L596)이다.

```text
top - 17:12:14 up  3:37,  0 users,  load average: 0.07, 0.05, 0.01
  36865 agent     30  10   24180  18556   9964 S  50.0   0.1   0:00.36 agent-l+
```

급상승을 볼 때는 **시각, `%CPU`, `TIME+`** 세 가지만 보면 된다.

| 칸 | 위의 값 | 뜻 |
|---|---|---|
| PID, USER | 36865, agent | 프로세스 번호와 실행한 계정 |
| PR, NI | 30, 10 | 실행 우선순위. NI가 클수록 다른 프로세스에 양보한다 |
| VIRT, RES, SHR | 24180, 18556, 9964 | 메모리(KiB). 예약한 주소 공간, 실제로 쓰는 물리 메모리, 그중 공유할 수 있는 부분 |
| S | S | 화면을 찍은 순간의 상태. S는 잠듦, R은 실행 중 |
| **%CPU** | **50.0** | 직전 화면 뒤 0.1초 동안 CPU를 쓴 비율. 코어 1개를 계속 쓰면 100이다 |
| %MEM | 0.1 | 전체 물리 메모리에서 RES가 차지하는 비율 |
| **TIME+** | **0:00.36** | 시작한 뒤 지금까지 쓴 CPU 시간의 합(분:초). 시각이 아니다 |
| COMMAND | agent-l+ | 프로그램 이름. 칸이 좁아 뒤가 잘렸다 |

`%CPU`는 `TIME+`가 늘어난 양으로 검산할 수 있다. 바로 앞 화면(594줄)의 `TIME+`는 0.31초였으므로 0.36 - 0.31 = 0.05초를 썼고, 0.05초 ÷ 0.1초 = **50%** 다. 대부분의 화면이 0.0인 것은 앱이 쉬는 중이라 정상이다. 시각 줄의 `load average`는 이 앱이 아니라 시스템 전체의 값이고, 앱 로그의 `Current Load`와도 다르다.

</details>

**1초 이상의 평균으로는 보이지 않는다.** 같은 0.05초를 0.1초로 나누면 50%지만, 1초로 나누면 5%다. 2-1에서 2초 평균 `CPU`가 최대 2.5%였던 이유다.

② **부하가 오르는 과정** 같은 실행의 앱 로그, `top`, 0.1초 실측을 나란히 놓았다. 실측은 [`bin/cpu_burst.sh`](bin/cpu_burst.sh)가 커널의 나노초 단위 CPU 시간(`/proc/PID/task/*/schedstat`)으로 잰 값이다([burst.log](evidence/cpu_mem512_cpu100_run1/burst.log)).

| 앱 로그 시각 | 앱이 기록한 Current Load | `top -d 0.1` %CPU | 0.1초 실측 CPU |
|---|---:|---:|---:|
| 17:11:46.300 | 5.00% | 10.0 | 5.3% |
| 17:11:49.417 | 12.91% | 10.0 | 13.1% |
| 17:11:52.536 | 17.49% | 20.0 | 17.6% |
| 17:11:55.655 | 19.72% | 20.0 | 19.8% |
| 17:11:58.774 | 28.39% | 30.0 | 27.8% |
| 17:12:01.882 | 38.16% | 30.0 (10.0 + 20.0) | 37.8% (36.5 + 1.3) |
| 17:12:04.999 | 45.09% | 50.0 (40.0 + 10.0) | 44.0% |
| 17:12:08.117 | 48.95% | 50.0 | 48.1% |
| 17:12:11.235 | 49.78% | 50.0 | 49.2% (13.5 + 35.7) |
| 17:12:14.352 | **50.92%** → Watchdog 종료 | 50.0 | **50.5%** |

- 작업이 0.1초 칸 두 개에 걸치면 값이 나뉘어 찍히므로, 괄호처럼 이웃한 두 값을 더했다.
- `top`이 10% 단위로만 나오는 것은 커널이 `/proc/PID/stat`에 CPU 시간을 0.01초(1틱) 단위로 적기 때문이다. 0.1초 칸에서 0.01초는 10%다. 눈금에 닿지 못한 시간은 다음 화면으로 넘어가므로 앱의 값보다 크거나 작게 나올 수 있다.
- 나노초 단위 실측은 10번 모두 앱이 기록한 부하와 1.1%p 안에서 일치했다. 앱의 `Current Load`가 실제 CPU 사용량이라는 뜻이다.

### 2-4. 시각 순서

| 시각 | PID 36865의 상태 | 출처 |
|---|---|---|
| 17:11:44.290 | 앱 시작(`Agent listening at port 15034`) | app.log |
| 17:11:46.300 | Current Load 5.00%, 상승 시작 | app.log |
| 17:12:04.999 | Current Load 45.09% | app.log, monitor.log |
| 17:12:06 | `ALERT:CPU_HIGH`(종료 약 8초 전) | monitor.log |
| 17:12:14.352 | Current Load 50.92%, 기준 50% 초과 | app.log |
| 17:12:14.453 | `CPU Threshold Violated` → `WATCHDOG … (SIGTERM)` | app.log |
| 17:12:14 | `PID:36865 NOT RUNNING`, 종료 코드 143 | monitor.log, result.txt |

## 3. Root Cause Analysis (원인 분석)

### 수집된 증거를 바탕으로 한 기술적 원인

`CPU_MAX_OCCUPY`는 CpuWorker가 부하를 어디까지 올릴지 정하는 값이고, Watchdog의 기준은 이와 별개로 **50%에 고정**되어 있는 것으로 보인다.

| CPU_MAX_OCCUPY | 관찰한 부하 | 해석 |
|---:|---|---|
| 100 | 50.92%에서 종료 | 설정값 100에 한참 못 미쳤는데 종료됐다 |
| 50 | 50.00%에서 스스로 낮춤 | 초과하지 않아 종료되지 않았다 |

상한을 50보다 크게 잡으면 부하가 스스로 멈추기 전에 Watchdog 기준을 먼저 넘는다. 앱도 부팅 때 `WARNING: Recommend Under 50%`로 알린다.

**오류가 아닌 보호 조치였다는 근거**
- 예외나 비정상 종료(segfault 등)의 흔적이 없고, `CPU Threshold Violated` 판정 → `WATCHDOG` 종료 안내 → SIGTERM 순서로 진행됐다.
- 종료 코드 143이 안내 문구의 SIGTERM과 일치한다.
- 50%를 넘긴 첫 측정에서만 발동했고, 그 전의 9번(최대 49.78%)에는 발동하지 않았다.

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
| 생존 시간 | 30.3초 | 140초 이상(관찰 종료) |
| 부하의 변화 | 50%를 넘을 때까지 상승 | 5~50% 사이를 반복 |
| `CPU Threshold Violated` | 1번 | 없음 |
| 종료 | Watchdog의 SIGTERM(143) | 관찰자의 SIGTERM(143) |
| 원본 | [cpu_mem512_cpu100_run1](evidence/cpu_mem512_cpu100_run1) | [cpu_mem512_cpu50_run1](evidence/cpu_mem512_cpu50_run1) |

**변경 전 로그** ([app.log](evidence/cpu_mem512_cpu100_run1/app.log)): 50%를 넘어 종료된다.

```text
17:12:14,352 [INFO] [CpuWorker] Current Load: 50.92%
17:12:14,453 [CRITICAL] [CpuWorker] CPU Threshold Violated! (50.919999999999995%).
>>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<
```

**변경 후 로그** ([app.log](evidence/cpu_mem512_cpu50_run1/app.log)): 50%에 닿으면 스스로 부하를 낮춘다. 140초 동안 2번 반복했다.

```text
17:12:56,033 [INFO] [CpuWorker] Peak reached (50.00%). Starting cooldown...
17:13:24,067 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
```

After에서는 MemoryWorker도 함께 돌아, 프로세스 전체의 `CPU_MAX`가 65.5%까지 오른 순간이 있었지만 종료되지 않았다([monitor.log](evidence/cpu_mem512_cpu50_run1/monitor.log)). Watchdog이 보는 값은 프로세스 전체가 아니라 CpuWorker의 부하로 추정된다.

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
- 실행: 2026-12-31 17:14:38에 시작, 17:14:47에 멈춤, 17:15:38에 관찰을 마치고 직접 종료(PID 58351, [deadlock_mem512_cpu50_multitrue_run1](evidence/deadlock_mem512_cpu50_multitrue_run1))
- 재현 경로: [실행해보기 5번](#try-5)(변경 전, true). [관제]에서 `monitor.sh` 실행 → [앱]에서 위 조건으로 앱 실행 → 약 9초 뒤 멈춤 → [확인]에서 스레드 상태 저장 → `pkill`로 직접 종료한다. 변경 후(false)는 [6번](#try-6)이다.

## 2. Evidence & Logs (증거 자료)

### 2-1. monitor.sh 관제 로그

([monitor.log](evidence/deadlock_mem512_cpu50_multitrue_run1/monitor.log) 발췌, 일부 항목 생략) 멈춘 뒤 `CPU`는 계속 0.0%이고, 앱 로그가 마지막으로 쓰인 뒤 지난 시간(`LOG_IDLE`)만 커진다. 멈추고 약 11초 뒤 `HANG` 경보가 울렸다.

```text
[17:14:48] PID:58351 CPU:0.0% RSS:18.2MB THR:3 STATE:S LOG_IDLE:1s
[17:14:56] PID:58351 CPU:0.0% RSS:18.2MB THR:3 STATE:S LOG_IDLE:9s
[17:14:58] ALERT:HANG PID:58351 LOG_IDLE:11s, no context switch for 10s
[17:15:08] PID:58351 CPU:0.0% RSS:18.5MB THR:3 STATE:S LOG_IDLE:21s
[17:15:36] PID:58351 CPU:0.0% RSS:16.0MB THR:3 STATE:S LOG_IDLE:49s
[17:15:38] PID:58351 NOT RUNNING
```

17:15:20에 RSS가 18.5MB에서 16.0MB로 한 번 줄고 그 뒤로는 그대로다. 앱이 움직인 것이 아니라 커널이 프로그램 파일의 캐시를 회수한 것으로 보인다. `top -H`의 RES는 18,608 → 16,408KiB로 줄었지만, 파일에서 온 부분(SHR 9,992 → 7,792KiB)을 빼면 앱이 만든 데이터는 두 번 모두 **8,616KiB로 같다**.

### 2-2. 프로그램 실행 로그 핵심 구간

([app.log](evidence/deadlock_mem512_cpu50_multitrue_run1/app.log) 발췌) 마지막 로그 지점. 이후 앱은 아무것도 기록하지 않았다.

```text
17:14:45,432 [INFO] [AgentWorker][Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
17:14:45,433 [INFO] [AgentWorker][Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
17:14:47,444 [INFO] [AgentWorker][Worker-Thread-1] Need resource [Socket_Pool_B] to finish job.
17:14:47,445 [INFO] [AgentWorker][Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
17:14:47,445 [INFO] [AgentWorker][Worker-Thread-2] Need resource [Shared_Memory_A] to write logs.
17:14:47,445 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
```

### 2-3. 시스템 도구(ps, top) 출력

①~③은 멈추고 39초 뒤(17:15:26)부터 받은 [snapshot.txt](evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt)다.

**① 프로세스는 살아 있다** (`ps -ef | grep agent-leak-app`)

```text
agent      58342   58340  0 17:14 pts/0    00:00:00 ./agent-leak-app
agent      58351   58342  0 17:14 pts/0    00:00:00 ./agent-leak-app
```

58342는 압축을 푸는 부모, 58351은 실제로 일하는 자식 프로세스다. 자식 하나 안에 스레드 3개(메인 1개, 워커 2개)가 있다.

**② CPU를 쓰지 않는다** (`top -H -p 58351`, 스레드별)

```text
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
  58351 agent     30  10  170620  16408   7792 S   0.0   0.1   0:00.05 agent-l+
  59131 agent     30  10  170620  16408   7792 S   0.0   0.1   0:00.00 agent-l+
  59132 agent     30  10  170620  16408   7792 S   0.0   0.1   0:00.00 agent-l+
```

**③ 10초 동안 어떤 스레드도 실행되지 않았다** (`ps -L`과 `/proc/PID/task/*/status`의 문맥 전환 횟수)

| 스레드(TID) | 잠든 위치(WCHAN) | 자발적 전환 17:15:26 → 17:15:36 | 비자발적 전환 |
|---|---|---|---|
| 58351 (메인) | `futex_wait` | 16 → 16 | 0 → 0 |
| 59131 (워커) | `futex_wait` | 9 → 9 | 0 → 0 |
| 59132 (워커) | `futex_wait` | 14 → 14 | 0 → 0 |

- `futex_wait`는 락이 풀리기를 기다리며 커널 안에서 잠든 상태다.
- 문맥 전환 수는 스레드가 CPU를 받았다가 내려올 때마다 늘어나는 누적값이다. 그대로라는 것은 10초 동안 아무도 깨어나지 않았다는 뜻이다.
- 같은 10초 동안 `VmRSS`도 16,408kB로 같았다.

**④ 보조 증거: 스레드 스택** ([hang_snapshot.txt](evidence/deadlock_mem512_cpu50_multitrue_run1/hang_snapshot.txt), `HANG` 경보가 17:14:58에 자동 저장. 일부 줄 생략)

```text
Thread 58351 (idle): "MainThread"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
    join (threading.py:1096)
Thread 59131 (idle): "Worker-Thread-1"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
Thread 59132 (idle): "Worker-Thread-2"
    PyThread_acquire_lock_timed (libpython3.10.so.1.0)
```

- 두 워커가 모두 **락을 얻는 함수 안에서** 멈춰 있고, 메인은 `join`으로 워커가 끝나기를 기다린다. ③의 `futex_wait`가 락 대기라는 것과 일치한다.
- 스택은 리눅스 표준 명령이 아닌 `py-spy`로 받았다. ①~③의 표준 명령과 앱 로그만으로도 결론은 같다. 실행 중인 프로세스의 상태를 읽었을 뿐, 바이너리를 수정하거나 디컴파일하지 않았다.

### 2-4. 시각 순서

| 시각 | PID 58351의 상태 | 출처 |
|---|---|---|
| 17:14:38.404 | 앱 시작(`Agent listening at port 15034`) | app.log |
| 17:14:45.432 | Thread-1이 `Shared_Memory_A`를 잡음 | app.log |
| 17:14:45.433 | Thread-2가 `Socket_Pool_B`를 잡음 | app.log |
| 17:14:47.445 | 두 스레드가 서로의 락을 기다림(`Status: BLOCKED`). 이후 로그 없음 | app.log |
| 17:14:58 | `ALERT:HANG`(`LOG_IDLE:11s`, 10초간 문맥 전환 없음) | monitor.log |
| 17:15:26 → 17:15:36 | 스레드 3개 모두 `futex_wait`, 문맥 전환 수 변화 없음 | snapshot.txt |
| 17:15:38 | 관찰을 마치고 `kill -TERM`, 종료 코드 143 | monitor.log, result.txt |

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
| 10초간 워커의 자발적 문맥 전환 | 9 → 9, 14 → 14 | 47 → 50, 133 → 143 |
| `HANG` 경보 | 울림 | 없음 |
| 원본 | [deadlock_mem512_cpu50_multitrue_run1](evidence/deadlock_mem512_cpu50_multitrue_run1) | [deadlock_mem512_cpu50_multifalse_run1](evidence/deadlock_mem512_cpu50_multifalse_run1) |

**변경 전 로그** ([app.log](evidence/deadlock_mem512_cpu50_multitrue_run1/app.log)): 이 줄을 끝으로 멈춘다.

```text
17:14:47,445 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
```

**변경 후 로그** ([app.log](evidence/deadlock_mem512_cpu50_multifalse_run1/app.log)): `BLOCKED` 없이 작업이 이어진다.

```text
17:15:43,929 [INFO] >>> Scenario Selected: [Healthy System Monitoring]
17:16:46,105 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
17:16:46,114 [INFO] [System] Memory Cache Flushed. Process Stabilized.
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
| 직접 재현하는 절차 | [실행해보기](#try-it) |
| 스케줄링 알고리즘 추론(보너스) | [아래](#bonus) |
| 평가 항목별 충족 위치와 확인 명령 | [docs/requirements.md](docs/requirements.md) |
| 핵심 질문과 답변 | [docs/qna.md](docs/qna.md) |
| 관제 개선, 심각도, 동시 장애, 회고 | [docs/operations.md](docs/operations.md) |
| 환경, 기록 파일, 명령어 | [docs/appendix.md](docs/appendix.md) |
| 분석의 한계 | [docs/limitations.md](docs/limitations.md) |

---

<a id="bonus"></a>

# 보너스. 스케줄링 알고리즘 추론

**[Analysis] 로그 패턴 분석을 통한 스케줄링 알고리즘 추론: Round-Robin**

## 1. 관찰 개요

정상 조건(`512 / 50 / false`)으로 실행하면 시작 직후 앱의 `Scheduler`가 Thread-A, B, C를 번갈아 실행한다. 로그의 시각과 진행률로 실행 순서와 교체 주기를 분석했다. 근거는 Deadlock 변경 후 기록의 [app.log 34~58줄](evidence/deadlock_mem512_cpu50_multifalse_run1/app.log#L34-L58)이다.

<details>
<summary><b>직접 확인해 보기</b></summary>

<br>

[실행해보기 6번](#try-6)을 실행한 뒤 **[Mac]** 저장소 폴더에서 스케줄러 로그만 골라 본다. 이 로그는 앱을 시작하고 약 3초 안에 모두 나온다.

```bash
grep -E "Scheduler|Thread-[ABC]" runs/clean/deadlock_mem512_cpu50_multifalse_run1/app.log
```

<details>
<summary>명령 설명</summary>

- `grep -E "Scheduler|Thread-[ABC]"`: `Scheduler`가 있거나 `Thread-A`, `Thread-B`, `Thread-C` 중 하나가 있는 줄만 보여 준다. `[ABC]`는 A, B, C 중 한 글자라는 뜻이다.
- 저장해 둔 리포트의 기록으로 보려면 `runs/clean`을 `evidence`로 바꾼다.

</details>

✅ **확인:** A → B → C 순서가 세 바퀴 반복되고 `All tasks completed.`로 끝난다.

</details>

## 2. 증거 자료

```text
17:15:43,930 [INFO] [Thread-A] Task Started. Calculating... (20%)
17:15:43,982 [INFO] [Thread-A] Calculating... (40%)
17:15:44,032 [INFO] [Thread-A] Preempted. Progress saved at (40%)
17:15:44,084 [INFO] [Thread-B] Task Started. Calculating... (20%)
17:15:44,135 [INFO] [Thread-B] Calculating... (40%)
17:15:44,186 [INFO] [Thread-B] Preempted. Progress saved at (40%)
17:15:44,238 [INFO] [Thread-C] Task Started. Calculating... (20%)
  ...
17:15:44,391 [INFO] [Thread-A] Resumed. Calculating... (60%)
```

- `17:15:44,084`: A가 40%에서 멈춰 아직 끝나지 않았는데 B가 시작한다.
- `17:15:44,391`: 한 바퀴를 돌아 A가 40% 다음부터 이어서 실행한다.

| 바퀴 | A | B | C | 다음 작업이 시작되기까지 |
|---|---|---|---|---|
| 1 | 0 → 40% | 0 → 40% | 0 → 40% | 153~154ms |
| 2 | 40 → 80% | 40 → 80% | 40 → 80% | 154ms |
| 3 | 80 → 100% | 80 → 100% | 80 → 100% | 51~52ms(남은 작업이 한 단계뿐) |

정상 조건으로 실행한 네 기록([OutOfMemory 1회차](evidence/oom_mem512_cpu50_run1/app.log)와 [2회차](evidence/oom_mem512_cpu50_run2/app.log), [CPU](evidence/cpu_mem512_cpu50_run1/app.log), [Deadlock](evidence/deadlock_mem512_cpu50_multifalse_run1/app.log)의 변경 후) 모두 순서와 진행률이 똑같다.

## 3. 패턴 분석 및 결론

- **FCFS(먼저 온 순서대로 끝까지 실행)가 아니다.** FCFS라면 A가 100%가 된 뒤 B가 시작해야 하는데, A는 40%에서 중단됐다.
- **Priority(우선순위가 높은 것부터 실행)로 볼 근거가 없다.** 특정 작업이 먼저 끝나거나 자주 실행되지 않고, 항상 A → B → C 순서로 같은 양을 받았다.
- **Round-Robin(정해진 시간만큼 돌아가며 실행)과 일치한다.** 작업마다 같은 할당량(2단계, 로그 간격으로 약 100ms)을 쓰면 중단(`Preempted`)되고, 진행률을 저장한 뒤 대기열 뒤로 간다. 할당량보다 일찍 끝나면 바로 다음 작업으로 넘어간다.

로그만 보고 추론한 결과이며 소스 코드로 확인하지 않았다. 또한 이는 앱 내부 `Scheduler`의 방식이다. 리눅스 커널의 스케줄러가 Round-Robin이라는 뜻은 아니다.

## 4. 장단점과 적합한 서비스

| | Round-Robin | FCFS | Priority |
|---|---|---|---|
| 장점 | 공평하고 첫 응답이 빠르다. 굶는 작업이 없다 | 단순하고 교체 비용이 거의 없다 | 급한 작업을 먼저 처리한다 |
| 단점 | 교체 비용이 든다. 긴 작업의 완료가 늦어진다 | 긴 작업 하나가 뒤를 모두 막는다 | 낮은 순위가 계속 밀릴 수 있다(기아) |
| 적합한 곳 | 웹 서버, 대화형 시스템 | 배치 처리, 순서가 중요한 작업 | 실시간 제어, 긴급 알림 |

- 할당량이 너무 짧으면 교체 비용이 커지고, 너무 길면 FCFS와 같아진다.
- 이 로그에서 A는 혼자였다면 4단계 간격(약 0.2초)이면 끝날 일을 0.9초에 끝냈다. 대신 C도 0.3초 만에 첫 작업을 시작했다. 전체 처리량보다 **응답성**을 택하는 방식이므로, 짧은 요청이 동시에 많이 들어오는 웹 서버에 맞고 처리량이 중요한 배치 서버에는 덜 맞는다.
