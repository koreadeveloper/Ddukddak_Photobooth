#!/bin/bash
# Prepare the CP1500 driver and register a queue on USB connection.
set -euo pipefail
export LC_ALL=C
sbin=/usr/sbin

cp1500_driver() {
    "$@" "$sbin/lpinfo" -m | awk 'tolower($0) ~ /canon selphy cp1500/ && !found {print $1; found=1}'
}

register_cp1500() {
    local uri="" driver="" attempt
    for attempt in {1..6}; do
        # The backend identifies the device by USB vendor/product IDs.
        # Force its canonical model/serial URI even if the printer reports only "Canon".
        uri=$(OLD_URI_SCHEME=0 /usr/lib/cups/backend/gutenprint53+usb | awk '
            $1 == "direct" && tolower($2) ~ /^gutenprint53\+usb:\/\/canon-cp1500\// &&
            !found {print $2; found=1}
        ') || uri=""
        [ -z "$uri" ] || break
        sleep 2
    done
    if [ -z "$uri" ]; then
        echo "CP1500 Gutenprint USB 장치를 찾지 못했습니다. 전원과 데이터 케이블을 확인하세요."
        return 1
    fi
    driver=$(cp1500_driver)
    if [ -z "$driver" ]; then
        echo "CUPS에서 CP1500 전용 드라이버를 찾지 못했습니다."
        return 1
    fi
    "$sbin/lpadmin" -p CP1500 -E -v "$uri" -m "$driver"
    lpstat -v CP1500
    echo "CP1500 USB 대기열 등록 완료"
}

if [ "${1:-}" = "--register" ]; then
    register_cp1500
    exit
fi

sudo apt-get install -y cups-filters usbutils
sudo systemctl enable --now cups.service
if [ -z "$(cp1500_driver sudo)" ] ||
   ! sudo test -x /usr/lib/cups/backend/gutenprint53+usb; then
    sudo apt-get install -y build-essential pkg-config libcups2-dev libusb-1.0-0-dev curl xz-utils
    (
        set -e
        work_dir=$(mktemp -d)
        trap 'rm -rf "$work_dir"' EXIT
        cd "$work_dir"
        archive=gutenprint_5.3.6-2026-02-01T02-18-9b0bdf87.orig.tar.xz
        curl --fail --silent --show-error --location --retry 3 \
            "https://deb.debian.org/debian/pool/main/g/gutenprint/$archive" -o "$archive"
        printf '%s  %s\n' fb462bffd3f90b44a409e3bf57c3faa5c8428b7676ee7b8420b6b56a89f91bf6 "$archive" |
            sha256sum --check
        tar -xf "$archive"
        cd gutenprint-5.3.6-2026-02-01T02-18-9b0bdf87
        ./configure --prefix=/usr/local --with-cups --without-gimp2 --disable-nls \
            --disable-test --disable-testpattern
        make -j2
        sudo make install
        sudo ldconfig
    )
    sudo systemctl restart cups.service
fi
if [ -z "$(cp1500_driver sudo)" ] ||
   ! sudo test -x /usr/lib/cups/backend/gutenprint53+usb; then
    echo "CP1500 전용 드라이버 또는 USB 백엔드를 준비하지 못했습니다."
    exit 1
fi

sudo install -D -m 0755 "$(dirname "$0")/setup-cp1500.sh" /usr/local/libexec/photobooth-cp1500
sudo tee /etc/systemd/system/photobooth-cp1500.service >/dev/null <<'UNIT'
[Unit]
Description=Register the photo booth Canon SELPHY CP1500 USB printer
Requires=cups.service
After=cups.service

[Service]
Type=oneshot
ExecStart=/usr/local/libexec/photobooth-cp1500 --register
UNIT
sudo tee /etc/udev/rules.d/90-photobooth-cp1500.rules >/dev/null <<'RULE'
ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="04a9", ATTR{idProduct}=="3302", TAG+="systemd", ENV{SYSTEMD_WANTS}+="photobooth-cp1500.service"
RULE
sudo systemctl daemon-reload
sudo udevadm control --reload-rules

if lsusb -d 04a9:3302 >/dev/null; then
    sudo systemctl start photobooth-cp1500.service
    lpstat -v CP1500
else
    echo "CP1500 드라이버 준비 완료. USB로 연결하면 자동으로 등록됩니다."
fi
