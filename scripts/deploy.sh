#!/bin/bash
set -e

# Clapshot 프로덕션 배포 스크립트
# 서버에서 실행하여 Docker Compose로 Clapshot을 배포합니다.

echo "======================================"
echo "Clapshot 프로덕션 배포 시작"
echo "======================================"

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# 현재 디렉터리 확인
if [ ! -f "docker-compose.yml" ]; then
    echo -e "${RED}오류: docker-compose.yml 파일을 찾을 수 없습니다.${NC}"
    echo "프로젝트 루트 디렉터리에서 실행해주세요."
    exit 1
fi

# dist_deb 디렉터리 확인
if [ ! -d "dist_deb" ] || [ -z "$(ls -A dist_deb 2>/dev/null)" ]; then
    echo -e "${YELLOW}경고: dist_deb 디렉터리가 비어있거나 존재하지 않습니다.${NC}"
    echo "Debian 패키지를 먼저 빌드해야 합니다."
    echo ""
    read -p "지금 빌드하시겠습니까? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        echo -e "${GREEN}Debian 패키지 빌드 시작...${NC}"
        make clean
        TARGET_ARCH=$(uname -m) make debian-docker-single-arch
        if [ $? -ne 0 ]; then
            echo -e "${RED}빌드 실패!${NC}"
            exit 1
        fi
    else
        echo -e "${RED}배포를 중단합니다.${NC}"
        exit 1
    fi
fi

echo ""
echo -e "${GREEN}1. 빌드된 패키지 확인${NC}"
ls -lh dist_deb/

echo ""
echo -e "${GREEN}2. 기존 컨테이너 중지 및 제거${NC}"
docker-compose down 2>/dev/null || true

echo ""
echo -e "${GREEN}3. Docker 이미지 빌드${NC}"
docker-compose build --no-cache

if [ $? -ne 0 ]; then
    echo -e "${RED}Docker 이미지 빌드 실패!${NC}"
    exit 1
fi

echo ""
echo -e "${GREEN}4. 컨테이너 시작${NC}"
docker-compose up -d

if [ $? -ne 0 ]; then
    echo -e "${RED}컨테이너 시작 실패!${NC}"
    exit 1
fi

echo ""
echo -e "${GREEN}5. 컨테이너 상태 확인${NC}"
sleep 5
docker-compose ps

echo ""
echo -e "${GREEN}6. 헬스체크 대기 중...${NC}"
for i in {1..30}; do
    if curl -f -s http://127.0.0.1:8080/api/health > /dev/null 2>&1; then
        echo -e "${GREEN}✓ 헬스체크 성공!${NC}"
        break
    fi
    if [ $i -eq 30 ]; then
        echo -e "${RED}✗ 헬스체크 실패 (타임아웃)${NC}"
        echo "로그를 확인하세요: docker-compose logs -f"
        exit 1
    fi
    echo -n "."
    sleep 2
done

echo ""
echo ""
echo "======================================"
echo -e "${GREEN}✓ 배포 완료!${NC}"
echo "======================================"
echo ""
echo "컨테이너 로그 확인: docker-compose logs -f"
echo "컨테이너 중지: docker-compose down"
echo "컨테이너 재시작: docker-compose restart"
echo ""
echo "헬스체크: curl http://127.0.0.1:8080/api/health"
if [ -f "/etc/nginx/sites-enabled/clapshot" ]; then
    echo "외부 접속: https://your-domain.com"
else
    echo -e "${YELLOW}참고: Nginx 설정이 필요합니다. scripts/setup-host.sh를 실행하세요.${NC}"
fi
echo ""
