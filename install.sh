#!/bin/bash
# 뚝딱 포토부스 - 라즈베리파이 초기 설치 스크립트
set -e

echo "================================================"
echo "  뚝딱 포토부스 설치 시작"
echo "  Raspberry Pi 5 / Logitech C920e / SELPHY CP1500"
echo "================================================"
echo ""

# ── 시스템 패키지 설치 ────────────────────────────
echo "[1/5] 시스템 패키지 설치 중..."
IS_RPI=0
if [ -r /proc/device-tree/model ] && tr -d '\0' < /proc/device-tree/model | grep -qi "Raspberry Pi"; then
    IS_RPI=1
fi

sudo apt-get update -q
sudo apt-get install -y \
    git \
    python3-pip \
    python3-venv \
    python3-dev \
    python3-opencv \
    python3-pygame \
    python3-numpy \
    python3-pil \
    python3-qrcode \
    libopencv-dev \
    libsdl2-dev \
    libsdl2-image-dev \
    libsdl2-mixer-dev \
    fonts-nanum \
    cups \
    v4l-utils \
    libjpeg-dev \
    libpng-dev

echo "  ✓ 시스템 패키지 설치 완료"

# ── 가상환경 생성 ────────────────────────────────
echo "[2/5] Python 가상환경 생성 중..."
if [ "$IS_RPI" = "1" ]; then
    python3 -m venv --system-site-packages venv
else
    python3 -m venv venv
fi
source venv/bin/activate
pip install --upgrade pip --quiet

echo "  ✓ 가상환경 생성 완료"

# ── Python 패키지 설치 ───────────────────────────
echo "[3/5] Python 패키지 설치 중..."
if [ "$IS_RPI" = "1" ]; then
    # Pi에서는 apt의 OpenCV/Pygame 빌드를 우선 사용합니다.
    pip install "qrcode[pil]>=7.4.2" "requests>=2.28.0" --quiet
else
    pip install -r requirements.txt --quiet
fi
echo "  ✓ Python 패키지 설치 완료"

# ── 디렉터리 생성 ────────────────────────────────
echo "[4/5] 폴더 생성 중..."
mkdir -p photos assets
echo "  ✓ photos/ assets/ 생성 완료"

# ── CUPS 프린터 설정 안내 ────────────────────────
echo "[5/5] CUPS 프린터 설정..."
if ! sudo apt-get install -y printer-driver-gutenprint; then
    echo "  ! Gutenprint를 설치하지 못했습니다. 포토부스 설치는 계속합니다."
    echo "  ! USB 인쇄 전에 CP1500용 드라이버와 대기열을 설정하세요."
fi
sudo systemctl enable --now cups 2>/dev/null || true
sudo usermod -aG video,lpadmin "$USER" 2>/dev/null || true
echo ""
echo "  SELPHY CP1500을 USB로 연결한 뒤 아래 명령으로 프린터 추가:"
echo ""
echo "    sudo systemctl enable --now cups"
echo "    lpinfo -v                  # USB URI 확인"
echo "    lpstat -p                  # 프린터 목록 확인"
echo "    # 또는 브라우저에서 http://localhost:631 접속"
echo ""
echo "  프린터 이름이 CP1500이 아니면 .env의 PHOTOBOOTH_PRINTER_NAME을 수정하세요."
echo ""

ENV_TEMPLATE=".env.example"
if [ ! -f "$ENV_TEMPLATE" ]; then
    echo "  ! $ENV_TEMPLATE 파일이 없어 .env 설정 생성을 건너뜁니다"
elif [ ! -f .env ]; then
    cp "$ENV_TEMPLATE" .env
    echo "  ✓ .env 기본 설정 파일 생성"
else
    backup=".env.backup.$(date +%Y%m%d%H%M%S)"
    cp .env "$backup"
    added=0
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in
            PHOTOBOOTH_*=*)
                key="${line%%=*}"
                if ! grep -qE "^[[:space:]]*(export[[:space:]]+)?${key}=" .env; then
                    if [ "$added" -eq 0 ]; then
                        {
                            echo ""
                            echo "# install.sh가 추가한 새 기본 설정"
                        } >> .env
                    fi
                    echo "$line" >> .env
                    added=$((added + 1))
                fi
                ;;
        esac
    done < "$ENV_TEMPLATE"
    if [ "$added" -gt 0 ]; then
        echo "  ✓ 기존 .env 유지, 누락 설정 ${added}개 추가 (백업: $backup)"
    else
        rm -f "$backup"
        echo "  ✓ 기존 .env 설정 최신 상태"
    fi
fi

if [ -f .env ] && grep -qE "^[[:space:]]*(export[[:space:]]+)?PHOTOBOOTH_DEFAULT_FRAME_THEME=soft_pink[[:space:]]*$" .env; then
    backup=".env.frame-theme-backup.$(date +%Y%m%d%H%M%S)"
    cp .env "$backup"
    sed -i -E 's/^([[:space:]]*(export[[:space:]]+)?PHOTOBOOTH_DEFAULT_FRAME_THEME=)soft_pink[[:space:]]*$/\1studio_black/' .env
    echo "  ✓ 기본 프레임을 블랙으로 업데이트했습니다 (백업: $backup)"
fi

if [ -f .env ] && grep -qE "^[[:space:]]*(export[[:space:]]+)?PHOTOBOOTH_MAX_PRINT_COPIES=3[[:space:]]*$" .env; then
    backup=".env.print-copies-backup.$(date +%Y%m%d%H%M%S)"
    cp .env "$backup"
    sed -i -E 's/^([[:space:]]*(export[[:space:]]+)?PHOTOBOOTH_MAX_PRINT_COPIES)=3[[:space:]]*$/\1=10/' .env
    echo "  ✓ 최대 인쇄 매수를 10장으로 업데이트했습니다 (백업: $backup)"
fi

# ── 실행 권한 ────────────────────────────────────
if [ "${1:-}" = "--sejong" ]; then
    python3 - <<'PYTHON'
import getpass
import re
import shutil
from datetime import datetime
from pathlib import Path

path = Path(".env")
settings = {
    "PHOTOBOOTH_BRAND_LOGO": "assets/branding/sejong.png",
    "PHOTOBOOTH_AI_ENABLED": "1",
    "PHOTOBOOTH_AI_PROVIDER": "monorouter",
    "PHOTOBOOTH_AI_MODEL": "gpt-image-2.6",
    "PHOTOBOOTH_PRINTER_NAME": "CP1500",
    "PHOTOBOOTH_BRAND_NAME": '"세종대학교 포토부스"',
    "PHOTOBOOTH_EVENT_TITLE": '"세종대학교 포토부스"',
    "PHOTOBOOTH_BOOTH_SUBTITLE": '"세종대학교 포토부스"',
    "PHOTOBOOTH_FOOTER_TEXT": '"세종대학교"',
    "PHOTOBOOTH_PRINT_BRAND_TEXT": '"세종대학교"',
}
original = path.read_text(encoding="utf-8")
lines = original.splitlines()
key_name = "PHOTOBOOTH_AI_MONOROUTER_API_KEY"
key_pattern = re.compile(rf"^\s*(?:export\s+)?{key_name}\s*=(.*)$")
existing_key = next(
    (match[1].split(" #", 1)[0].strip().strip("'\"")
     for line in lines if (match := key_pattern.match(line))),
    "",
)
if not existing_key or existing_key == "발급받은_키":
    api_key = getpass.getpass("MonoRouter Universal API 키: ").strip()
    if not api_key or any(char.isspace() or char in "\"'#" for char in api_key):
        raise SystemExit("유효한 MonoRouter 키를 입력한 뒤 설치 명령을 다시 실행하세요.")
    settings[key_name] = api_key
for key, value in settings.items():
    pattern = re.compile(rf"^\s*(?:export\s+)?{key}\s*=")
    replacement = f"{key}={value}"
    if any(pattern.match(line) for line in lines):
        lines = [replacement if pattern.match(line) else line for line in lines]
    else:
        lines.append(replacement)
updated = "\n".join(lines) + "\n"
if updated != original:
    backup = path.with_name(f".env.sejong-backup.{datetime.now():%Y%m%d%H%M%S%f}")
    shutil.copy2(path, backup)
    temporary = backup.with_name(backup.name + ".tmp")
    shutil.copy2(path, temporary)
    temporary.chmod(0o600)
    temporary.write_text(updated, encoding="utf-8")
    temporary.replace(path)
print("  ✓ 세종대학교 로고 및 행사명 설정 완료")
PYTHON

    cp1500_uri=$(sudo /usr/sbin/lpinfo -v |
        awk 'tolower($2) ~ /^usb:\/\/canon\/selphy.*cp1500/ {print $2; exit}')
    cups_drivers=$(sudo /usr/sbin/lpinfo -m) || cups_drivers=""
    cp1500_driver=$(awk 'tolower($0) ~ /canon selphy cp1500/ {print $1; exit}' <<< "$cups_drivers")
    if [ -z "$cp1500_driver" ]; then
        cp1500_driver=$(awk 'tolower($0) ~ /canon selphy cp1300/ {print $1; exit}' <<< "$cups_drivers")
    fi
    if [ -z "$cp1500_uri" ]; then
        echo "  ! CP1500이 감지되지 않았습니다. 전원과 USB 데이터 케이블을 확인한 뒤 같은 명령을 다시 실행하세요."
    elif [ -z "$cp1500_driver" ]; then
        echo "  ! 이 OS 저장소에서 CP1500용 Gutenprint 드라이버를 찾지 못했습니다. USB 인쇄를 설정하려면 호환 드라이버가 필요합니다."
        echo "    Pi 설치 가이드의 검증 환경은 Raspberry Pi OS 64-bit Desktop (Bookworm)입니다."
    elif sudo /usr/sbin/lpadmin -p CP1500 -E -v "$cp1500_uri" -m "$cp1500_driver"; then
        lpstat -v CP1500
        echo "  ✓ CP1500 USB 대기열 등록 완료"
    else
        echo "  ! CUPS가 CP1500 대기열을 등록하지 못했습니다."
    fi
fi

chmod +x run.sh

echo "================================================"
echo "  ✅ 설치 완료!"
echo ""
echo "  실행 방법:"
echo "    ./run.sh              # 일반 실행"
echo "    ./run.sh --test       # 카메라 없이 테스트"
echo "    ./run.sh --window     # 창 모드 (디버그)"
echo ""
echo "  참고:"
echo "    그룹 권한(video/lpadmin)을 적용하려면 로그아웃 후 재로그인하거나 재부팅하세요."
echo "================================================"
