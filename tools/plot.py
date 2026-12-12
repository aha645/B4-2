#!/usr/bin/env python3
"""plot.py - evidence/ 의 기록을 읽어 Before & After 그래프(SVG) 3개를 그린다.

사용법: python3 tools/plot.py        (호스트에서 실행. 표준 라이브러리만 써서 설치할 것이 없다)
결과:   evidence/oom.svg, evidence/cpu.svg, evidence/deadlock.svg
"""
import re
from datetime import datetime
from pathlib import Path

# 이 파일의 상위 폴더(프로젝트) 아래 evidence/
EV = Path(__file__).resolve().parent.parent / "evidence"
# 색: 앞의 둘은 Before/After 선, 나머지는 글자와 격자
BLUE, ORANGE = "#257de0", "#f47230"
INK, MUTED, GRID = "#191919", "#666666", "#e6e6e6"
# 그림의 너비, 높이와 왼쪽/오른쪽/위/아래 여백(픽셀)
W, H, L, R, T, B = 760, 340, 56, 24, 84, 44


def load(case, field, until):
    """기록 파일에서 (시작 후 초, 값) 목록을 만든다.
    case: 실험 이름, field: 항목 이름, until: 몇 초까지 읽을지
    field 가 Load 면 앱 로그의 Current Load 를, 아니면 monitor.log 의 항목을 읽는다."""
    if field == "Load":
        path, pattern = EV / case / "app.log", r"Current Load: ([\d.]+)"
    else:
        # 항목 앞에 공백이 있어야 한다. 그래야 CPU 를 찾을 때 SYS_CPU 가 걸리지 않는다.
        path, pattern = EV / case / "monitor.log", rf" {field}:([\d.]+)"
    pts, t0 = [], None
    for line in path.read_text().splitlines():
        m = re.search(pattern, line)
        if not m:
            continue                       # 찾는 값이 없는 줄은 건너뛴다
        t = datetime.fromisoformat(re.search(r"\d{4}-\d\d-\d\d [\d:]+", line)[0])
        t0 = t0 or t                       # 첫 기록의 시각이 0초
        s = (t - t0).total_seconds()
        if s <= until:
            pts.append((s, float(m[1])))
    return pts


def chart(out, title, unit, field, series, xmax, ymax, ystep, ref=None):
    """그래프 하나를 그려 out 에 저장한다.
    series: (범례 이름, 실험 이름, 색, 선 끝에 붙일 글자) 목록
    xmax/ymax: 축의 최댓값, ystep: 세로 눈금 간격, ref: (값, 이름) 기준선"""
    # 값을 그림 위의 좌표로 바꾼다. SVG 는 위쪽이 0 이므로 세로는 뒤집는다.
    x = lambda v: L + v / xmax * (W - L - R)
    y = lambda v: H - B - v / ymax * (H - T - B)
    s = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" '
         f'font-family="-apple-system, Apple SD Gothic Neo, Malgun Gothic, sans-serif" font-size="12">',
         f'<rect width="{W}" height="{H}" fill="#ffffff"/>',
         f'<text x="{L}" y="26" font-size="15" font-weight="600" fill="{INK}">{title}</text>']
    # 범례
    lx = L
    for name, _, color, _ in series:
        s.append(f'<rect x="{lx}" y="45" width="16" height="3" rx="1.5" fill="{color}"/>'
                 f'<text x="{lx + 22}" y="51" fill="{MUTED}">{name}</text>')
        lx += 345
    s.append(f'<text x="{L}" y="{T - 10}" fill="{MUTED}" font-size="11">{unit}</text>')
    # 가로 격자선과 세로축 눈금
    for v in range(0, ymax + 1, ystep):
        s.append(f'<line x1="{L}" x2="{W - R}" y1="{y(v):.1f}" y2="{y(v):.1f}" stroke="{GRID}"/>'
                 f'<text x="{L - 8}" y="{y(v) + 4:.1f}" text-anchor="end" fill="{MUTED}">{v}</text>')
    # 가로축 눈금(30초마다)
    for v in range(0, xmax + 1, 30):
        s.append(f'<text x="{x(v):.1f}" y="{H - B + 18}" text-anchor="middle" fill="{MUTED}">{v}</text>')
    s.append(f'<text x="{W - R}" y="{H - 8}" text-anchor="end" fill="{MUTED}" font-size="11">첫 기록 후 경과(초)</text>')
    # 기준선(점선)
    if ref:
        s.append(f'<line x1="{L}" x2="{W - R}" y1="{y(ref[0]):.1f}" y2="{y(ref[0]):.1f}" stroke="{MUTED}" '
                 f'stroke-width="1.5" stroke-dasharray="6 4"/>'
                 f'<text x="{W - R}" y="{y(ref[0]) - 6:.1f}" text-anchor="end" fill="{MUTED}">{ref[1]}</text>')
    # 데이터 선. 끝에 붙일 글자가 있으면 마지막 점에 표시한다
    for _, case, color, end in series:
        pts = load(case, field, xmax)
        s.append(f'<polyline fill="none" stroke="{color}" stroke-width="2" stroke-linejoin="round" '
                 f'stroke-linecap="round" points="{" ".join(f"{x(a):.1f},{y(b):.1f}" for a, b in pts)}"/>')
        if end:
            a, b = pts[-1]
            s.append(f'<circle cx="{x(a):.1f}" cy="{y(b):.1f}" r="5" fill="{color}" stroke="#ffffff" stroke-width="2"/>'
                     f'<text x="{x(a) + 10:.1f}" y="{y(b) + 4:.1f}" fill="{INK}" font-weight="600">{end}</text>')
    s.append("</svg>")
    (EV / out).write_text("\n".join(s))


chart("oom.svg", "물리 메모리(RSS) 추이", "MB", "RSS",
      [("Before: MEMORY_LIMIT=256", "oom_256_run1", BLUE, "강제 종료"),
       ("After: MEMORY_LIMIT=512", "healthy", ORANGE, None)], 180, 600, 100)
chart("cpu.svg", "CpuWorker 부하(앱 로그의 Current Load) 추이", "%", "Load",
      [("Before: CPU_MAX_OCCUPY=100", "cpu_100_run1", BLUE, "Watchdog 종료"),
       ("After: CPU_MAX_OCCUPY=50", "healthy", ORANGE, None)], 180, 60, 10, (50, "한도 50%"))
chart("deadlock.svg", "마지막 로그 이후 경과 시간(LOG_IDLE)", "초", "LOG_IDLE",
      [("Before: MULTI_THREAD_ENABLE=true", "deadlock_run1", BLUE, None),
       ("After: MULTI_THREAD_ENABLE=false", "healthy", ORANGE, None)], 180, 180, 30)
