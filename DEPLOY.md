# Clapshot 프로덕션 배포 가이드

이 문서는 Clapshot을 프로덕션 환경(우분투 서버)에 배포하는 전체 프로세스를 안내합니다.

## 목차

- [개요](#개요)
- [사전 준비](#사전-준비)
- [빠른 시작](#빠른-시작)
- [로컬 테스트](#로컬-테스트)
- [프로덕션 배포](#프로덕션-배포)
- [업데이트 및 유지보수](#업데이트-및-유지보수)
- [트러블슈팅](#트러블슈팅)

## 개요

### 배포 아키텍처

```
인터넷 → Nginx (HTTPS, 리버스 프록시) → Docker Compose → Clapshot 컨테이너
                                                              ↓
                                                         Data Volume
```

### 주요 구성 요소

- **호스트 OS**: Ubuntu 20.04+ / Debian 11+
- **웹 서버**: Nginx (HTTPS, 리버스 프록시)
- **컨테이너**: Docker Compose
- **SSL**: Let's Encrypt (Certbot)
- **인증**: 없음 (단일 사용자)

## 사전 준비

### 1. 개발 머신 요구사항

- Docker 및 Docker Compose 설치
- Make 설치
- 충분한 디스크 공간 (빌드용 ~5GB)

### 2. 프로덕션 서버 요구사항

- Ubuntu 20.04+ 또는 Debian 11+
- 최소 2GB RAM, 4GB 권장
- 최소 20GB 디스크 공간 (미디어 저장 용량 별도)
- 공인 IP 주소
- 도메인 (Let's Encrypt SSL 인증서용)

### 3. 네트워크 요구사항

- 80 포트: HTTP (Let's Encrypt 인증)
- 443 포트: HTTPS (실제 서비스)
- 22 포트: SSH (서버 관리)

## 빠른 시작

### 1. Makefile 수정

프로젝트 루트의 `Makefile`에 단일 아키텍처 빌드 타겟을 추가합니다:

```makefile
# 단일 아키텍처, 단일 배포판 빌드 (빠른 빌드용)
# 사용법: TARGET_ARCH=amd64 make debian-docker-single-arch
# TARGET_ARCH를 지정하지 않으면 현재 시스템 아키텍처 사용

debian-docker-single-arch:
	@echo "Building Debian packages for single architecture..."
	rm -rf dist_deb && mkdir -p dist_deb
	debver=bookworm; \
	plat=$${TARGET_ARCH:-$$(uname -m)}; \
	echo "=== Building for Debian $$debver / $$plat ==="; \
	rm -rf server/dist_deb client/dist_deb organizer/basic_folders/dist_deb; \
	echo "--- Building server for $$debver/$$plat ---"; \
	(cd server && DEBIAN_VER=$$debver TARGET_ARCH=$$plat make debian-docker); \
	echo "--- Building organizer for $$debver/$$plat ---"; \
	(cd organizer && DEBIAN_VER=$$debver TARGET_ARCH=$$plat make debian-docker); \
	echo "--- Building client for $$debver ---"; \
	(cd client && DEBIAN_VER=$$debver make debian-docker); \
	echo "--- Collecting $$debver packages ---"; \
	cp client/dist_deb/*.deb dist_deb/ 2>/dev/null || true; \
	cp server/dist_deb/*.deb dist_deb/ 2>/dev/null || true; \
	cp organizer/basic_folders/dist_deb/*.deb dist_deb/ 2>/dev/null || true; \
	rm dist_deb/*dbgsym* 2>/dev/null || true
	@echo ""
	@echo "=== Built packages ==="
	ls -l dist_deb/
```

### 2. Debian 패키지 빌드

```bash
# 프로젝트 클린
make clean

# 단일 아키텍처로 빌드 (amd64 예시)
TARGET_ARCH=amd64 make debian-docker-single-arch

# 빌드 결과 확인
ls -lh dist_deb/
```

**예상 결과:**
```
clapshot-client_0.9.2-1_bookworm_all.deb
clapshot-organizer-basic-folders_0.9.2-1_bookworm_amd64.deb
clapshot-server_0.9.2-1_bookworm_amd64.deb
```

## 로컬 테스트

프로덕션 배포 전에 로컬에서 테스트하는 것을 강력히 권장합니다.

### 1. 테스트 환경 준비

```bash
# 테스트 디렉터리 생성
mkdir -p test/VOLUME/data/incoming

# 샘플 비디오 복사 (선택사항)
cp server/src/tests/assets/60fps-example.mp4 test/VOLUME/data/incoming/ 2>/dev/null || true
```

### 2. 로컬 실행

```bash
# Docker Compose로 실행
docker-compose -f docker-compose.local.yml up --build

# 다른 터미널에서 로그 확인
docker-compose -f docker-compose.local.yml logs -f
```

### 3. 테스트

브라우저에서 http://localhost:8080 접속

- ✅ 페이지 로딩 확인
- ✅ 파일 업로드 테스트
- ✅ 비디오 재생 테스트
- ✅ 댓글 작성 테스트

### 4. 정리

```bash
# 컨테이너 중지
docker-compose -f docker-compose.local.yml down

# 데이터 삭제 (선택)
rm -rf test/VOLUME/data/*
```

## 프로덕션 배포

### 단계 1: 서버 준비

#### 1.1 프로젝트 전송

```bash
# 개발 머신에서
rsync -avz --exclude 'node_modules' --exclude 'target' \
  /path/to/clapshot/ user@your-server:/opt/clapshot/
```

#### 1.2 서버 접속

```bash
ssh user@your-server
cd /opt/clapshot
```

#### 1.3 호스트 설정 스크립트 실행

```bash
sudo ./scripts/setup-host.sh
```

이 스크립트는 다음을 수행합니다:
- Docker 및 Docker Compose 설치
- Nginx 설치 및 설정
- Certbot (Let's Encrypt) 설치
- 방화벽 설정
- 필수 유틸리티 설치

### 단계 2: DNS 설정

도메인의 A 레코드를 서버의 공인 IP로 설정합니다.

예시:
```
Type: A
Name: clapshot.example.com
Value: 203.0.113.10
TTL: 3600
```

DNS 전파 확인:
```bash
dig clapshot.example.com +short
# 또는
nslookup clapshot.example.com
```

### 단계 3: docker-compose.yml 수정

`docker-compose.yml` 파일의 환경변수를 수정합니다:

```yaml
environment:
  - CLAPSHOT_SERVER__URL_BASE=https://clapshot.example.com/  # 실제 도메인으로 변경
  - CLAPSHOT_SERVER__DEBUG=false
  - CLAPSHOT_SERVER__BITRATE=3.0
  - CLAPSHOT_APP_TITLE=Clapshot  # 원하는 제목으로 변경
```

### 단계 4: SSL 인증서 발급

```bash
sudo certbot --nginx -d clapshot.example.com

# 이메일 입력
# 약관 동의
# 자동 HTTPS 리디렉션 선택
```

Certbot이 자동으로:
- SSL 인증서 발급
- Nginx 설정 수정
- 자동 갱신 설정

### 단계 5: 배포 실행

```bash
./scripts/deploy.sh
```

이 스크립트는:
1. Debian 패키지 확인 (없으면 빌드 제안)
2. 기존 컨테이너 중지
3. Docker 이미지 빌드
4. 컨테이너 시작
5. 헬스체크 수행

### 단계 6: 배포 확인

```bash
# 컨테이너 상태 확인
docker-compose ps

# 로그 확인
docker-compose logs -f

# 헬스체크
curl http://127.0.0.1:8080/api/health
curl https://clapshot.example.com/api/health

# Nginx 상태
sudo systemctl status nginx
```

웹 브라우저에서 `https://clapspot.example.com` 접속하여 정상 작동 확인

## 업데이트 및 유지보수

### 코드 업데이트 배포

```bash
# 1. 개발 머신에서 빌드
make clean
TARGET_ARCH=amd64 make debian-docker-single-arch

# 2. 로컬 테스트
docker-compose -f docker-compose.local.yml up --build
# 테스트 후 Ctrl+C
docker-compose -f docker-compose.local.yml down

# 3. 서버에 패키지 전송
rsync -avz dist_deb/ user@your-server:/opt/clapshot/dist_deb/

# 4. 서버에서 재배포
ssh user@your-server
cd /opt/clapshot
docker-compose down
docker-compose up -d --build

# 5. 확인
docker-compose ps
docker-compose logs -f
```

### 컨테이너 관리

```bash
# 시작
docker-compose up -d

# 중지
docker-compose down

# 재시작
docker-compose restart

# 로그 보기
docker-compose logs -f

# 리소스 사용량
docker stats clapshot-production
```

### 백업

#### 데이터 백업

```bash
# 볼륨 백업
docker run --rm \
  -v clapshot-data:/data \
  -v $(pwd):/backup \
  ubuntu tar czf /backup/clapshot-backup-$(date +%Y%m%d).tar.gz /data

# 백업 확인
ls -lh clapshot-backup-*.tar.gz
```

#### 데이터 복원

```bash
# 볼륨 복원
docker run --rm \
  -v clapshot-data:/data \
  -v $(pwd):/backup \
  ubuntu tar xzf /backup/clapshot-backup-20240101.tar.gz -C /
```

### SSL 인증서 갱신

Certbot은 자동으로 인증서를 갱신합니다. 수동 갱신:

```bash
sudo certbot renew

# 테스트 (실제 갱신 안 함)
sudo certbot renew --dry-run
```

### 로그 관리

```bash
# Docker 로그
docker-compose logs -f --tail=100

# Nginx 로그
sudo tail -f /var/log/nginx/clapshot_access.log
sudo tail -f /var/log/nginx/clapshot_error.log

# 로그 로테이션 (자동 설정됨)
sudo logrotate -f /etc/logrotate.d/nginx
```

## 트러블슈팅

### 컨테이너가 시작되지 않음

```bash
# 로그 확인
docker-compose logs

# 이미지 재빌드
docker-compose down
docker-compose build --no-cache
docker-compose up -d

# Debian 패키지 확인
ls -lh dist_deb/
```

### 웹페이지 접속 불가

```bash
# 1. 컨테이너 상태 확인
docker-compose ps

# 2. 헬스체크
curl http://127.0.0.1:8080/api/health

# 3. Nginx 상태
sudo systemctl status nginx
sudo nginx -t

# 4. 방화벽 확인
sudo ufw status

# 5. 포트 확인
sudo netstat -tlnp | grep -E ':(80|443|8080)'
```

### SSL 인증서 오류

```bash
# Certbot 로그 확인
sudo tail -f /var/log/letsencrypt/letsencrypt.log

# 인증서 상태 확인
sudo certbot certificates

# 인증서 재발급
sudo certbot --nginx -d clapshot.example.com --force-renewal
```

### 파일 업로드 실패

```bash
# 1. 디스크 공간 확인
df -h

# 2. 볼륨 확인
docker volume inspect clapshot-data

# 3. Nginx 업로드 크기 제한 확인
grep client_max_body_size /etc/nginx/sites-enabled/clapshot

# 4. 권한 확인
docker-compose exec clapshot ls -la /mnt/clapshot-data/data
```

### 비디오 재생 불가

```bash
# 1. ffmpeg 확인
docker-compose exec clapshot ffmpeg -version

# 2. 로그 확인
docker-compose logs | grep -i "transcode\|ffmpeg"

# 3. 트랜스코딩 설정 확인
docker-compose exec clapshot cat /etc/clapshot-server.conf
```

### 성능 문제

```bash
# 1. 리소스 사용량 확인
docker stats

# 2. 워커 수 조정
# docker-compose.yml 수정
environment:
  - CLAPSHOT_SERVER__WORKERS=4  # CPU 코어 수에 맞게 조정

# 3. 비트레이트 조정
environment:
  - CLAPSHOT_SERVER__BITRATE=2.0  # 낮은 비트레이트

# 4. 재시작
docker-compose down
docker-compose up -d
```

## 환경 변수 레퍼런스

### 서버 환경변수

| 변수 | 설명 | 기본값 |
|------|------|--------|
| `CLAPSHOT_SERVER__URL_BASE` | 사용자 접속 URL | `https://your-domain.com/` |
| `CLAPSHOT_SERVER__DEBUG` | 디버그 로깅 | `false` |
| `CLAPSHOT_SERVER__BITRATE` | 트랜스코딩 비트레이트 (Mbps) | `3.0` |
| `CLAPSHOT_SERVER__WORKERS` | 트랜스코딩 워커 수 | `0` (자동) |
| `CLAPSHOT_SERVER__POLL` | 폴링 간격 (초) | `3` |
| `CLAPSHOT_SERVER__INGEST_USERNAME_FROM` | 사용자명 결정 방식 | `file-owner` |

### 클라이언트 환경변수

| 변수 | 설명 | 기본값 |
|------|------|--------|
| `CLAPSHOT_APP_TITLE` | 애플리케이션 제목 | `Clapshot` |
| `CLAPSHOT_LOGO_URL` | 로고 이미지 URL | `clapshot-logo.svg` |

## 보안 권장사항

1. **정기 업데이트**: 시스템 및 Docker 정기 업데이트
2. **방화벽**: 필요한 포트만 오픈
3. **SSL**: HTTPS 필수 사용
4. **백업**: 정기적인 데이터 백업
5. **모니터링**: 로그 및 리소스 모니터링
6. **인증**: 향후 OAuth/LDAP 연동 권장

## 추가 리소스

- [Clapshot 공식 문서](https://github.com/elonen/clapshot)
- [Docker 문서](https://docs.docker.com/)
- [Nginx 문서](https://nginx.org/en/docs/)
- [Let's Encrypt 문서](https://letsencrypt.org/docs/)

## 지원

문제가 발생하면:
1. 이 문서의 트러블슈팅 섹션 확인
2. GitHub Issues 확인
3. 로그 파일 확인

---

**작성일**: 2024
**버전**: Clapshot 0.9.2+
