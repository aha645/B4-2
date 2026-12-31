# 요구사항과 확인 방법

[← README로 돌아가기](../README.md)

평가 20개 항목마다 충족한 위치와 확인 방법을 정리했다. 항목 이름은 평가 결과의 근거와 피드백에서 정리한 것이다.

- **확인 명령**은 Mac 터미널의 `B4-2` 폴더에서 실행한다. 저장된 원본 기록(`evidence/`)에서 근거를 바로 꺼내 보여 준다.
- 직접 재현해 보려면 **충족 위치**에 적힌 README [실행해보기](../README.md#try-it)의 테스트를 따라 한다.
- 명령이 "읽기"인 항목은 문서로 답하는 항목이다. 해당 섹션을 읽어 확인한다.

## 장애 재현과 Before & After (1~6)

| # | 평가 항목 | 충족 위치 | 확인 명령 | 기대 결과 |
|---|---|---|---|---|
| 1 | OutOfMemory 재현 증거(메모리 증가, 종료 로그, 시각) | [리포트 1](../README.md#report-1) 2절, [실행해보기 1번](../README.md#try-1) | `grep -E "Heap: (250\|275)MB\|MemoryGuard" evidence/oom_mem256_cpu50_run1/app.log` | Heap 250 → 275MB 뒤 17:06:09에 `Memory limit exceeded (275MB >= 256MB)`, `Self-terminating process 40` |
| 2 | OutOfMemory Before & After(변수 변경, 생존 시간) | [README 세 장애 요약](../README.md#deliverables), 리포트 1 4절, [실행해보기 1번](../README.md#try-1), [2번](../README.md#try-2) | `grep -E "survived\|exit_code" evidence/oom_mem*/result.txt` | Before(256) 1회차 `32.7`초, 2회차 `32.8`초와 `exit_code=137` / After(512) 1회차, 2회차 모두 `140.0`초(관찰 종료) |
| 3 | CPU 재현 증거(PID, 종료 패턴, 임계치 로그) | [리포트 2](../README.md#report-2) 2절, [실행해보기 3번](../README.md#try-3) | `grep "PID:36865 NOT" evidence/cpu_mem512_cpu100_run1/monitor.log; grep -E "Violated\|WATCHDOG" evidence/cpu_mem512_cpu100_run1/app.log` | `PID:36865 NOT RUNNING`(17:12:14), `CPU Threshold Violated! (50.919999999999995%)`, `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)` |
| 4 | CPU Before & After | README 세 장애 요약, 리포트 2 4절 | `grep -E "survived\|ended_by" evidence/cpu_mem*/result.txt` | Before(100) `30.3`초에 `ended_by=app` / After(50) `140.0`초에 `ended_by=observer`(관찰 종료) |
| 5 | Deadlock 재현 증거(PID, 멈춤 로그, 전환 횟수 고정) | [리포트 3](../README.md#report-3) 2절(2-1~2-3 ③), [실행해보기 5번](../README.md#try-5) | `grep ctxt evidence/deadlock_mem512_cpu50_multitrue_run1/snapshot.txt` | 17:15:26과 17:15:36의 두 번 모두 TID 58351 / 59131 / 59132의 자발적 전환이 `16 / 9 / 14`로 같다 |
| 6 | Deadlock Before & After | README 세 장애 요약, 리포트 3 4절 | `for f in evidence/deadlock_mem*/monitor.log; do awk -F'LOG_IDLE:' '/PROCESS/ && NF>1{v=$2+0; if(v>m)m=v} END{print FILENAME, m "s"}' $f; done` | 최대 `LOG_IDLE`이 After(`multifalse`) `3s`, Before(`multitrue`) `49s` |

## 보고서와 관제 (7~11)

| # | 평가 항목 | 충족 위치 | 확인 명령 | 기대 결과 |
|---|---|---|---|---|
| 7 | Issue 형식 보고서 3건 | [README 리포트 1~3](../README.md#deliverables) | `sed -n '/^# 리포트 1/,/^# 보너스/p' README.md \| grep -E '^\*\*\[Bug\]\|^## [1-4]\. '` | 15줄: `[Bug]` 제목 3개와, 리포트마다 Description, Evidence & Logs, Root Cause Analysis, Workaround & Verification의 4절 |
| 8 | 증거 명시(시각, 핵심 로그, PID) | 리포트 1~3 2-4의 "시각 / PID의 상태 / 출처" 표 | `grep -h "Self-terminating process" evidence/oom_mem256*/app.log` | 1회차와 2회차의 시각과 PID(`40`, `18464`)가 한 줄에 나온다 |
| 9 | `monitor.sh` 사용법과 주기 | [`bin/monitor.sh`](../bin/monitor.sh) 주석, [관제 기록 읽는 법](appendix.md#monitor-log) | `sed -n '4,6p' bin/monitor.sh` | `사용법: monitor.sh [로그파일] [간격(초)] [스냅샷폴더]`와 예시. 실행하면 2초마다 `[시각] PROCESS:… PID:… CPU:… RSS:… LOG_IDLE:… CPU_MAX:… LOAD:…` 한 줄, 위험 신호가 보이면 `ALERT:` 줄 |
| 10 | 도구 선택과 옵션 의미 | [확인용 명령어 모음](appendix.md#commands), README [실행해보기](../README.md#try-it)의 "명령 설명" | 읽기 | 명령마다 옵션의 뜻과 "볼 것" |
| 11 | 진단 흐름(도구 순서, 판단 근거) | [핵심 질문](qna.md) Q14, Q22, [실행해보기 5번](../README.md#try-5) ①~④ | 5번을 따라 한다 | ✅ 확인에 적힌 화면이 나온다 |

## 원인 분석 (12~15)

| # | 평가 항목 | 충족 위치 | 확인 명령 | 기대 결과 |
|---|---|---|---|---|
| 12 | 메모리 보호 정책과 강제 종료 이유 | 리포트 1 3절 "MemoryGuard의 보호 정책", "강제 종료하는 이유", [핵심 질문](qna.md) Q5 | `grep -h MemoryGuard evidence/oom_mem256*/app.log` | 1회차, 2회차 모두 `(275MB >= 256MB)`에서 `[MemoryGuard]`가 종료를 알린다. 커널이 아니라 설정값을 따르는 앱의 장치다 |
| 13 | CPU 보호 정책과 과점유 근거 | 리포트 2 3절 "오류가 아닌 보호 조치였다는 근거", [핵심 질문](qna.md) Q9 | `grep -hE "Current Load\|Violated" evidence/cpu_mem512_cpu100_run1/app.log` | 49.78%까지는 계속 실행되고, 50%를 넘은 첫 값(`50.92%`)에서 발동한다 |
| 14 | 교착상태 조건 | 리포트 3 3절 "4대 조건" 표, [핵심 질문](qna.md) Q13 | `grep -E "ACQUIRED\|WAITING" evidence/deadlock_mem512_cpu50_multitrue_run1/app.log` | 두 스레드가 락을 하나씩 잡은 채(`ACQUIRED … Holding`) 상대의 락을 기다린다(`WAITING … BLOCKED`) |
| 15 | 순환 대기와 스택 추적 | 리포트 3 2-3 ④, 3절 그림, [4.1 스택 자동 저장](operations.md#ops-4-1) | `grep -A4 '"Worker-Thread' evidence/deadlock_mem512_cpu50_multitrue_run1/hang_snapshot.txt` | 두 워커가 `os_pbl.py:693`, `:712`의 `PyThread_acquire_lock_timed`(락 획득 대기)에서 멈춰 있다 |

## 개선과 회고 (16~20)

| # | 평가 항목 | 충족 위치 | 확인 명령 | 기대 결과 |
|---|---|---|---|---|
| 16 | 관제 개선(탐지 향상, 알림 조건, 샘플링) | [4.1](operations.md#ops-4-1), [`bin/monitor.sh`](../bin/monitor.sh) | `grep -h -E "ALERT\|SNAPSHOT" evidence/*_mem*/monitor.log` | OutOfMemory는 `MEM_GROWTH`·`MEM_HIGH`, CPU는 `CPU_HIGH`, Deadlock은 `HANG`과 `SNAPSHOT saved`, 세 장애 모두 끝에 `EXIT`. 정상 조건에는 `HANG`이 없다 |
| 17 | 심각도 선정과 예방 기준 | [4.2](operations.md#ops-4-2) | 읽기 | 심각도 기준, 세 장애의 등급(Deadlock S1, OutOfMemory S1, CPU S2), 예방책이 각각 다른 표 |
| 18 | 동시 장애의 우선순위와 절차 | [4.3](operations.md#ops-4-3) | 읽기 | 나쁜 조건을 함께 줘도 장애가 하나만 드러난다. 4.3에 5단계 대응 순서 표 |
| 19 | 스레드 안전과 자원 해제 | 리포트 3 4절 "근본적 해결을 위한 추가 제안"(파이썬 코드 예시), [핵심 질문](qna.md) Q17 | 읽기 | 락 획득 순서 고정(A → B), 제한 시간을 넘기면 가진 락을 놓고 재시도. `with`로 예외가 나도 락을 놓는 코드와 실행 확인 |
| 20 | 회고와 자동화·문서화 개선 | [4.4](operations.md#ops-4-4) | 읽기 | 겪은 문제, 결과, 다음에는 할 일 표. 자동화 보완안과 문서화 개선은 따로 정리 |

앱 자체의 실행 조건 6가지와 그 확인 명령은 [부록](appendix.md#app-conditions)에 있다.
