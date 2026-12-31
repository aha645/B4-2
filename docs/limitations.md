# 한계

[← README로 돌아가기](../README.md)

- 원인 분석은 로그와 시스템 도구의 관찰에 근거한 추론이다. 소스 코드로 확인하지 않았다.
- 140초와 60초는 과제가 정한 시간이 아니라 직접 정한 관찰 시간이다. After는 140초까지만 관찰했으므로 그 이후의 안정성은 확인하지 않았다. 메모리 정리와 부하 낮춤은 그 안에 두 번씩 반복되는 것을 확인했다.
- 본문의 CPU와 Deadlock은 전후 각 1회, OutOfMemory는 전후 각 2회다.
- 앱 출력을 파이프로 바로 받으면 `SELF-TERMINATED`, `WATCHDOG` 문구가 남지 않았다. 가상 터미널을 붙여 주는 `script` 명령으로 실행해 해결했다.
- `monitor.sh`는 2초마다 한 줄을 남기므로 종료 직전 최대 2초의 변화는 기록에 없을 수 있다. CPU 급상승은 0.1초 단위의 `CPU_MAX`로 보완했다([4.1](operations.md#ops-4-1)).
- 관찰을 140초까지 한 After 4회의 `monitor.log`에서 **마지막 약 30초(15~17줄)의 `CPU_MAX`는 측정값이 아니다.** 앱의 누적 CPU 시간이 약 2.147초를 넘으면 `monitor.sh`가 `CPU_MAX`를 계산하지 못하고 0.0%로 남기는 오류가 있었다([oom_mem512_cpu50_run2](../evidence/oom_mem512_cpu50_run2/monitor.log)의 `CPU_MAX:0.0% LOAD:46.15%`가 그 예다). 기록한 뒤에 찾아 고쳤고, 기록은 고치지 않고 그대로 두었다. `CPU`, `RSS`, `LOG_IDLE`, `LOAD`는 다른 방법으로 재므로 영향이 없고, Before 4회는 누적 CPU 시간이 짧아 해당하지 않는다.
- 2026-12-23의 경보 검증용 실행(`alert_*`)은 조건마다 1회다. 다만 같은 `monitor.sh`로 남긴 다른 기록까지 보면 `HANG`은 Deadlock 7회 모두 울렸고, `CPU_HIGH`는 CPU 종료 9회 중 5회만 먼저 울렸다([4.1](operations.md#ops-4-1)).
- 동시 장애 실험은 조건마다 1회만 했다.
- 본문의 기록(2026-12-31)은 Mac의 OrbStack에서, [4부](operations.md)의 경보 검증과 동시 장애 실험(2026-12-23, [이전 커밋](https://github.com/aha645/B4-2/tree/b58abfa/evidence/))은 메모리 약 64GB인 Linux 호스트의 Docker에서 실행했다. 두 기록의 `MEM`(시스템 메모리 대비 비율)과 `SYS_CPU`는 서로 비교할 수 없다.
- `top -d 0.1`의 CPU 값은 측정 구간에 따라 나뉘어 찍히므로 실행할 때마다 최댓값이 다를 수 있다.
