#!/usr/bin/env bash
# run_all.sh - 리포트에 쓴 15개 실험을 차례로 실행한다(약 25분).
#   사용법: run_all.sh
# 앱이 쓰는 포트가 하나라 동시에 실행할 수 없다. 같은 이름의 이전 결과는 덮어쓴다.
# 한 번에 변수 하나만 바꿔, 결과가 달라졌을 때 원인이 그 변수임을 알 수 있게 했다.
# run1~3 은 같은 조건의 반복으로, 우연이 아님을 확인하기 위한 것이다.

# r: 같은 폴더의 run_case.sh 를 부르는 짧은 이름. "$@" 는 받은 인자를 그대로 넘긴다.
r() { "$(dirname "$0")/run_case.sh" "$@"; }

#            이름              MEM CPU  THREAD 최대시간
# 기준(After): 아래 Before 들은 여기서 변수 하나만 바꾼 것이다.
r healthy           512 50  false 600
# OOM: MEMORY_LIMIT 만 변경
r oom_100           100 50  false 120
r oom_256_run1      256 50  false 120
r oom_256_run2      256 50  false 120
r oom_256_run3      256 50  false 120
# 257: MemoryGuard 권장 기준(256 초과) 바로 위의 값
r oom_257           257 50  false 120
# CPU: CPU_MAX_OCCUPY 만 변경
r cpu_100_run1      512 100 false 120
r cpu_100_run2      512 100 false 120
r cpu_100_run3      512 100 false 120
# 51: CPU 권장 기준(50 이하) 바로 위의 값
r cpu_51            512 51  false 120
# cpu_burst: 짧은 급상승을 잡기 위해 0.1초 간격으로 정밀 측정
r cpu_burst_100     512 100 false 120
r cpu_burst_50      512 50  false 120
# Deadlock: MULTI_THREAD_ENABLE 만 변경
r deadlock_run1     512 50  true  180
r deadlock_run2     512 50  true  30
r deadlock_run3     512 50  true  30
