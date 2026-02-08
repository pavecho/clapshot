#!/bin/bash
set -e

# Clapshot 호스트 서버 초기 설정 스크립트
# 우분투 서버에서 실행하여 필요한 패키지 설치 및 Nginx 설정

echo "======================================"
echo "Clapshot 호스트 서버 초기 설정"
echo "======================================"

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# root 권한 확인
if [ "$EUID" -ne 0 ]; then 
    echo -e "${RED}이 스크립트는 root 권한이 필요합니다.${NC}"
    echo "sudo ./scripts/setup-host.sh 로 실행해주세요."
    exit 1
fi

# 운영체제 확인
if [ ! -f /etc/os-release ]; then
    echo -e "${RED}지원하지 않는 운영체제입니다.${NC}"
    exit 1
fi

. /etc/os-release
if [[ "$ID" != "ubuntu" && "$ID" != "debian" ]]; then
    echo -e "${YELLOW}경고: 우분투 또는 데비안이 아닙니다. 일부 기능이 작동하지 않을 수 있습니다.${NC}"
fi

echo ""
echo -e "${GREEN}1. 시스템 업데이트${NC}"
apt-get update
apt-get upgrade -y

echo ""
echo -e "${GREEN}2. Docker 설치 확인${NC}"
if ! command -v docker &> /dev/null; then
    echo "Docker를 설치합니다..."
    
    # Docker 공식 GPG 키 추가
    apt-get install -y ca-certificates curl gnupg lsb-release
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg
    
    # Docker 저장소 추가
    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
      $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null
    
    # Docker 설치
    apt-get update
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    
    # Docker 서비스 시작
    systemctl start docker
    systemctl enable docker
    
    echo -e "${GREEN}✓ Docker 설치 완료${NC}"
else
    echo -e "${GREEN}✓ Docker가 이미 설치되어 있습니다.${NC}"
    docker --version
fi

echo ""
echo -e "${GREEN}3. Docker Compose 설치 확인${NC}"
if ! command -v docker-compose &> /dev/null; then
    echo "Docker Compose를 설치합니다..."
    
    # Docker Compose 다운로드
    DOCKER_COMPOSE_VERSION=$(curl -s https://api.github.com/repos/docker/compose/releases/latest | grep 'tag_name' | cut -d'"' -f4)
    curl -L "https://github.com/docker/compose/releases/download/${DOCKER_COMPOSE_VERSION}/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
    
    # 실행 권한 부여
    chmod +x /usr/local/bin/docker-compose
    
    echo -e "${GREEN}✓ Docker Compose 설치 완료${NC}"
else
    echo -e "${GREEN}✓ Docker Compose가 이미 설치되어 있습니다.${NC}"
    docker-compose --version
fi

echo ""
echo -e "${GREEN}4. Nginx 설치${NC}"
if ! command -v nginx &> /dev/null; then
    apt-get install -y nginx
    systemctl start nginx
    systemctl enable nginx
    echo -e "${GREEN}✓ Nginx 설치 완료${NC}"
else
    echo -e "${GREEN}✓ Nginx가 이미 설치되어 있습니다.${NC}"
    nginx -v
fi

echo ""
echo -e "${GREEN}5. Certbot (Let's Encrypt) 설치${NC}"
if ! command -v certbot &> /dev/null; then
    apt-get install -y certbot python3-certbot-nginx
    echo -e "${GREEN}✓ Certbot 설치 완료${NC}"
else
    echo -e "${GREEN}✓ Certbot이 이미 설치되어 있습니다.${NC}"
    certbot --version
fi

echo ""
echo -e "${GREEN}6. Nginx 설정 파일 복사${NC}"
if [ -f "nginx/clapshot.conf" ]; then
    # 도메인 입력 받기
    echo ""
    read -p "도메인 이름을 입력하세요 (예: clapshot.example.com): " DOMAIN
    
    if [ -z "$DOMAIN" ]; then
        echo -e "${YELLOW}도메인을 입력하지 않았습니다. 기본값 'your-domain.com'을 사용합니다.${NC}"
        DOMAIN="your-domain.com"
    fi
    
    # Nginx 설정 파일 복사 및 도메인 변경
    cp nginx/clapshot.conf /etc/nginx/sites-available/clapshot
    sed -i "s/your-domain.com/$DOMAIN/g" /etc/nginx/sites-available/clapshot
    
    # 심볼릭 링크 생성
    ln -sf /etc/nginx/sites-available/clapshot /etc/nginx/sites-enabled/clapshot
    
    # 기본 설정 제거
    rm -f /etc/nginx/sites-enabled/default
    
    # Nginx 설정 테스트
    nginx -t
    
    if [ $? -eq 0 ]; then
        systemctl reload nginx
        echo -e "${GREEN}✓ Nginx 설정 완료${NC}"
    else
        echo -e "${RED}✗ Nginx 설정 오류${NC}"
        exit 1
    fi
else
    echo -e "${YELLOW}경고: nginx/clapshot.conf 파일을 찾을 수 없습니다.${NC}"
    echo "수동으로 Nginx를 설정해야 합니다."
fi

echo ""
echo -e "${GREEN}7. 방화벽 설정 (UFW)${NC}"
if command -v ufw &> /dev/null; then
    ufw allow 22/tcp    # SSH
    ufw allow 80/tcp    # HTTP
    ufw allow 443/tcp   # HTTPS
    
    # UFW가 비활성화되어 있으면 활성화 여부 확인
    if ! ufw status | grep -q "Status: active"; then
        read -p "방화벽(UFW)을 활성화하시겠습니까? (y/N): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            ufw --force enable
            echo -e "${GREEN}✓ 방화벽 활성화${NC}"
        fi
    else
        echo -e "${GREEN}✓ 방화벽 규칙 추가 완료${NC}"
    fi
else
    echo -e "${YELLOW}UFW가 설치되어 있지 않습니다. 수동으로 방화벽을 설정하세요.${NC}"
fi

echo ""
echo -e "${GREEN}8. 필수 유틸리티 설치${NC}"
apt-get install -y curl wget htop git jq

echo ""
echo ""
echo "======================================"
echo -e "${GREEN}✓ 호스트 서버 설정 완료!${NC}"
echo "======================================"
echo ""
echo -e "${BLUE}다음 단계:${NC}"
echo ""
echo "1. DNS 설정:"
echo "   - 도메인의 A 레코드를 이 서버의 IP로 설정하세요."
if [ -n "$DOMAIN" ] && [ "$DOMAIN" != "your-domain.com" ]; then
    echo "   - 도메인: $DOMAIN"
fi
echo ""
echo "2. SSL 인증서 발급 (Let's Encrypt):"
if [ -n "$DOMAIN" ] && [ "$DOMAIN" != "your-domain.com" ]; then
    echo "   sudo certbot --nginx -d $DOMAIN"
else
    echo "   sudo certbot --nginx -d your-domain.com"
fi
echo ""
echo "3. docker-compose.yml 설정 수정:"
echo "   - CLAPSHOT_SERVER__URL_BASE를 실제 도메인으로 변경하세요."
echo ""
echo "4. 프로젝트 배포:"
echo "   ./scripts/deploy.sh"
echo ""
echo -e "${YELLOW}참고: Certbot은 자동으로 Nginx 설정을 수정하고 SSL 인증서를 갱신합니다.${NC}"
echo ""
