# 부록

[← README로 돌아가기](../README.md)

## 폴더 구조

```text
.
├── README.md             최종 결과물(리포트 3건, 템플릿, 케이스별 최소 요건 대응표)과 이슈 리포트 3건
├── docs/                 요구사항, 핵심 질문, 운영 개선과 회고, 부록(이 문서), 한계
│   └── walkthrough.md    따라 하기(재현 절차 0~7단계)와 보너스(스케줄링 추론)
├── Dockerfile            이미지를 만드는 방법
├── docker-compose.yml    컨테이너를 실행하는 설정
├── app/                  과제 제공 앱 agent-leak-app-x86
├── bin/monitor.sh        프로세스의 CPU, 메모리, 스레드, 로그 정체를 2초마다 기록하고, 이상 시 경보(ALERT)와 스냅샷 저장
├── bin/cpu_burst.sh      프로세스의 CPU 사용률을 0.1초마다 기록(평균에 묻히는 짧은 급상승 확인용, burst.log)
├── evidence/             실험별 기록과 그래프(리포트 증거)
└── runs/                 EVIDENCE_DIR 로 빈 폴더에서 시작할 때의 기록(git 제외, 직접 만든 경우만 있음)
```

`monitor.sh`와 설정 파일에는 줄 단위 설명을 주석으로 달았다.

<a id="app-conditions"></a>

## 앱 실행 조건 충족

| 요구 조건 | 구성 | 직접 확인(컨테이너 안) | 기대 결과 | 부트 로그 |
|---|---|---|---|---|
| root가 아닌 계정 | `agent`(uid 1000) | `id` | `uid=1000(agent)` | `[1/6] Checking User Account [OK]` |
| 환경변수 | `Dockerfile`의 `ENV`, 나머지 3개는 실행할 때 `export` | `env \| grep ^AGENT_` | `AGENT_HOME`, `AGENT_KEY_PATH`, `AGENT_LOG_DIR`, `AGENT_PORT=15034`, `AGENT_UPLOAD_DIR` 5개 | `[2/6] Verifying Environment Variables [OK]` |
| `secret.key` | `$AGENT_HOME/api_keys/secret.key` | `ls -l $AGENT_KEY_PATH/secret.key` | `-rw------- 1 agent agent` | `[3/6] Checking Required Files [OK]` |
| 15034 포트 | 컨테이너 안에서만 사용 | `ss -ltn \| grep 15034` | 앱 실행 전에는 출력 없음, 실행 중에는 `LISTEN … 0.0.0.0:15034` | `[4/6] Checking Port Availability [OK]` |
| 로그 폴더 쓰기 권한 | `/var/log/agent-app`(소유자 `agent`) | `test -w $AGENT_LOG_DIR && echo writable` | `writable` | `[5/6] Verifying Log Permission [OK]` |
| 3개 제한값의 범위 | 실험별로 지정 | `grep "MEMORY_LIMIT=" /evidence/my_oom/app.log` | 부트 로그의 `MEMORY_LIMIT=256MB, CPU_MAX_OCCUPY=50%, MULTI_THREAD_ENABLE=False` | `[6/6] Verifying Mission Environment [OK]` |

장애를 일부러 일으키는 앱이므로 컨테이너에 메모리 1GB, CPU 사용 시간 코어 2개 분량의 상한을 두고 포트는 호스트에 공개하지 않았다. CPU 상한은 특정 코어 2개를 배정하는 것이 아니라 0.1초마다 컨테이너 전체의 CPU 사용 시간을 0.2초로 제한하는 것이므로, 앱은 호스트의 어느 코어에서나 실행될 수 있다.
바이너리는 실행만 했으며 디컴파일이나 리버스 엔지니어링은 하지 않았다.

<a id="monitor-log"></a>

## 관제 기록 읽는 법

```text
[2026-12-23 19:05:20] PROCESS:agent-leak-app PID:129945 CPU:1.0% SYS_CPU:0.7% MEM:0.33% RSS:213.9MB THR:1 STATE:S LOG_IDLE:1s DISK:1% CPU_MAX:20.4% LOAD:-%
[2026-12-23 19:05:20] ALERT:MEM_HIGH PID:129945 RSS:213.9MB >= 80% of MEMORY_LIMIT 256MB
```

- `CPU`는 이 프로세스(코어 1개 = 100%), `SYS_CPU`는 시스템 전체(모든 코어 = 100%)의 사용률이다.
- `RSS`는 실제 RAM에 올라와 있는 양이고, `MEM`은 이를 시스템 전체 메모리(`/proc/meminfo`의 `MemTotal`, 2026-12-23 기록은 약 64GB, 2026-12-31 기록은 약 16GB)로 나눈 비율이다.
- `LOG_IDLE`은 앱이 마지막으로 로그를 남긴 뒤 지난 시간이다.
- `CPU_MAX`는 간격 안을 0.1초씩 나눠 잰 CPU 중 최댓값이고, `LOAD`는 앱 로그의 마지막 `Current Load`다(없으면 `-`).
- `ALERT:이름`은 경보가 켜진 순간, `RESOLVED:이름`은 풀린 순간에 한 번씩 나온다. 종류는 [4.1](operations.md#ops-4-1)에 있다.
- `evidence/`의 기록은 2026-12-23(보조)과 2026-12-31(본문)에 지금과 같은 동작의 `monitor.sh`로 남긴 것이라, 모든 `monitor.log`에 `CPU_MAX`, `LOAD`, `ALERT` 줄이 있다. 줄 사이 간격은 정확히 2초다.

## evidence/의 기록

| 폴더 | 내용 |
|---|---|
| `manual_*` | [walkthrough.md](walkthrough.md) 1부의 순서대로 실행한 기록. 따라 할 때 만들어지는 `my_*`와 비교해 볼 수 있다. `exit_code.txt`에 생존 시간(`real`)과 종료 코드 |
| `oom_mem*`, `cpu_mem*`, `deadlock_mem*` | **리포트 본문의 기록 8회**(2026-12-31). 폴더 이름의 뜻과 파일 목록은 [README](../README.md#test-runs)에 있다 |
| `oom_100`, `oom_256_*`, `oom_257`, `cpu_100_*`, `cpu_51`, `cpu_burst_*`, `deadlock_run*` | 2026-12-23의 보조 기록. 경계값(256과 257, 50과 51)과 경보 분석에 쓴다 |
| `deadlock_stack` | Deadlock 재현 후 root로 `py-spy dump --locals`와 8초 뒤 `--native`로 받은 스레드 스택(`stack.txt`) |
| `combined`, `combined_cpu_dl` | 나쁜 조건을 둘 이상 함께 준 실험([동시 장애](operations.md#ops-4-3)) |
| `alert_*` | 경보를 확인하려고 네 조건을 [walkthrough.md](walkthrough.md) 1부의 순서대로 실행한 기록 |
| `alert_deadlock_stack` | Deadlock 조건에서 `HANG` 경보가 울린 직후 종료한 짧은 기록 |

Deadlock 조건의 모든 폴더에는 `HANG` 경보가 자동으로 저장한 `hang_snapshot.txt`(스레드 상태와 `py-spy` 스택)가 있다.

본문의 기록 8회는 2026-12-31에 새로 실행했다. 같은 장애는 한 컨테이너에서 차례로, 서로 다른 장애는 컨테이너를 나눠 동시에 실행했다. 수집에 쓴 스크립트는 저장소에 넣지 않았다.

보조 기록은 2026-12-23에 한 컨테이너에서 차례로 실행해 수집했다. 수집에는 [이전 커밋](https://github.com/aha645/B4-2/tree/dd2312b/bin)의 스크립트(`run_all.sh`, `run_case.sh`)를 지금의 `monitor.sh`에 맞게 고쳐 썼다. 관제를 앱보다 먼저 켜고, 경보 스냅샷을 실험 폴더에 저장하게 한 것이 바뀐 점이다. 고친 두 스크립트는 저장소에 넣지 않았다. `burst.log`를 만든 [`cpu_burst.sh`](../bin/cpu_burst.sh)는 고치지 않고 그대로 썼고 `bin/`에 있다.
반복 실험의 기록에만 있는 파일은 `result.txt`(조건, 생존 시간, 종료 코드)와 `burst.log`(커널의 나노초 단위 CPU 시간으로 잰 0.1초 간격 사용률)이다. 그래프(SVG)는 본문의 기록 8회로 그렸다.

`manual_*`의 결과는 다음과 같다.

| 테스트 | 결과 | 기록 |
|---|---|---|
| OutOfMemory | 32.7초, 종료 코드 137 | [manual_oom](../evidence/manual_oom) |
| CPU 과점유 | 27.3초, 36.7초(2회), 종료 코드 143 | [manual_cpu_run1](../evidence/manual_cpu_run1), [manual_cpu](../evidence/manual_cpu) |
| Deadlock | 스레드 3개 모두 `futex_wait`, 10초간 전환 0회 | [manual_deadlock](../evidence/manual_deadlock) |
| 정상(After) | 149.6초 동안 생존, 메모리 정리 2회. 관찰 후 직접 종료 | [manual_healthy](../evidence/manual_healthy) |

<a id="commands"></a>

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
