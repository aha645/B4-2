# Dockerfile - 실험용 서버 이미지를 만드는 설명서
#
# docker-compose up --build 를 실행하면 아래 명령이 위에서부터 차례로 실행되어 이미지가 만들어진다.
# 자주 나오는 문법
#   A && B     A 가 성공해야 B 를 실행한다. 중간에 실패하면 빌드가 멈춘다.
#   줄 끝의 \  명령이 다음 줄로 이어진다.

# FROM: 바탕이 되는 이미지.
# --platform: 제공 앱(agent-leak-app-x86)이 x86-64 용이므로 CPU 종류를 고정한다.
FROM --platform=linux/amd64 ubuntu:22.04

# ENV: 환경 변수. 패키지 설치 중 질문 화면이 떠서 빌드가 멈추는 것을 막는다.
ENV DEBIAN_FRONTEND=noninteractive
# 한글을 쓸 수 있는 문자 설정(UTF-8). 없으면 터미널에 붙여 넣은 한글이 \354\235 처럼 깨져 보인다.
ENV LANG=C.UTF-8

# RUN: 빌드 중에 실행할 명령.
#   apt-get update               설치할 수 있는 패키지 목록을 받는다
#   apt-get install              패키지를 설치한다
#     -y                         설치 확인 질문에 자동으로 yes
#     --no-install-recommends    꼭 필요하지 않은 추천 패키지는 제외
#     procps                     ps, top, pgrep (프로세스 확인)
#     psmisc                     pstree (프로세스 관계를 나무 모양으로 표시)
#     iproute2                   ss (포트 상태 확인)
#     tzdata                     시간대 정보
#     python3-pip                py-spy 설치용(아래)
#     sudo                       agent 가 스택 추적 명령(app-stack) 하나만 root 로 실행하게 한다(아래)
#   pip3 install py-spy         멈춘 파이썬 프로세스의 스레드별 스택을 읽는 도구(Deadlock 진단)
#   rm -rf /var/lib/apt/lists/*  설치 후 필요 없는 목록을 지워 이미지 용량을 줄인다
#   ln -sf ... /etc/localtime    시간대를 한국으로 맞춘다(로그 시각의 기준)
#   echo ... > /etc/timezone     시간대 이름을 기록한다
RUN apt-get update \
 && apt-get install -y --no-install-recommends procps psmisc iproute2 tzdata python3-pip sudo \
 && pip3 install --no-cache-dir py-spy==0.4.4 \
 && rm -rf /var/lib/apt/lists/* \
 && ln -sf /usr/share/zoneinfo/Asia/Seoul /etc/localtime \
 && echo Asia/Seoul > /etc/timezone

# 앱은 root 로 실행하면 부팅에 실패하므로 일반 계정 agent 를 만든다.
#   -m  홈 디렉터리(/home/agent)도 만든다
#   -s  로그인할 때 쓸 셸
RUN useradd -m -s /bin/bash agent

# 앱이 요구하는 환경 변수 중 값이 변하지 않는 것들.
# AGENT_HOME 을 먼저 선언해야 다음 ENV 에서 $AGENT_HOME 으로 쓸 수 있다.
# 실험마다 바뀌는 MEMORY_LIMIT, CPU_MAX_OCCUPY, MULTI_THREAD_ENABLE 은 앱을 실행할 때 export 로 정한다.
#   AGENT_PORT        앱이 여는 포트(15034 고정)
#   AGENT_UPLOAD_DIR  업로드 폴더(있어야 부팅됨)
#   AGENT_KEY_PATH    키 폴더(있어야 부팅됨)
#   AGENT_LOG_DIR     로그 폴더(쓸 수 있어야 부팅됨)
ENV AGENT_HOME=/home/agent/agent-app
ENV AGENT_PORT=15034 \
    AGENT_UPLOAD_DIR=$AGENT_HOME/upload_files \
    AGENT_KEY_PATH=$AGENT_HOME/api_keys \
    AGENT_LOG_DIR=/var/log/agent-app

# COPY: 프로젝트 폴더의 파일(왼쪽)을 이미지 안(오른쪽)으로 복사한다.
# 파일을 고치면 이미지를 다시 빌드해야 컨테이너에 반영된다.
COPY app/agent-leak-app-x86 $AGENT_HOME/agent-leak-app
COPY bin/ $AGENT_HOME/bin/

# 부트 시퀀스가 검사하는 폴더와 키 파일을 준비한다.
#   mkdir -p     중간 폴더까지 만들고, 이미 있어도 오류를 내지 않는다
#   printf '..'  줄바꿈 없이 키 문자열만 기록한다(echo 는 끝에 줄바꿈이 붙는다)
#   chmod 600    소유자만 읽고 쓸 수 있다(키 파일)
#   chmod 755    소유자는 모두, 나머지는 읽기와 실행만 가능(실행 파일)
#   chown -R     폴더 안까지 모두 소유자를 agent 로 바꾼다
#   install      app-stack 을 root 소유(755)로 /usr/local/bin 에 둔다. agent 소유인 bin/ 에 두면
#                agent 가 내용을 고쳐 root 로 아무 명령이나 실행할 수 있으므로 복사본은 지운다
#   sudoers.d    agent 가 비밀번호 없이 app-stack 만 root 로 실행하도록 허용한다.
#                440(읽기 전용)이어야 sudo 가 읽고, visudo -c 로 문법을 검사해 틀리면 빌드를 멈춘다
RUN mkdir -p "$AGENT_UPLOAD_DIR" "$AGENT_KEY_PATH" "$AGENT_LOG_DIR" /evidence \
 && printf 'agent_api_key_test' > "$AGENT_KEY_PATH/secret.key" \
 && chmod 600 "$AGENT_KEY_PATH/secret.key" \
 && chmod 755 "$AGENT_HOME/agent-leak-app" "$AGENT_HOME"/bin/*.sh \
 && install -o root -g root -m 755 "$AGENT_HOME/bin/app-stack" /usr/local/bin/app-stack \
 && rm "$AGENT_HOME/bin/app-stack" \
 && echo 'agent ALL=(root) NOPASSWD: /usr/local/bin/app-stack' > /etc/sudoers.d/agent-stack \
 && chmod 440 /etc/sudoers.d/agent-stack \
 && visudo -cf /etc/sudoers.d/agent-stack \
 && chown -R agent:agent "$AGENT_HOME" "$AGENT_LOG_DIR" /evidence

# USER: 여기부터, 그리고 컨테이너 안에서 실행할 명령의 기본 계정.
USER agent
# WORKDIR: 명령을 실행할 기본 폴더.
WORKDIR $AGENT_HOME

# CMD: 컨테이너가 시작될 때 실행할 명령. 컨테이너는 이 명령이 끝나면 꺼지므로
# 끝나지 않는 sleep 으로 켜 두고, 앱은 docker exec 로 들어가 손으로 실행한다.
# 앱을 CMD 로 두면 앱이 죽을 때 컨테이너도 꺼져 종료 직후의 상태를 볼 수 없다.
CMD ["sleep", "infinity"]
