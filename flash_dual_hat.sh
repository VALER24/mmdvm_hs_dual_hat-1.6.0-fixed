#!/bin/bash
#
# Flash an MMDVM_HS_Dual_Hat on the Raspberry Pi GPIO UART.
# Works on Pi-Star, WPSD or a plain MMDVMHost install.
#
#   sudo ./flash_dual_hat.sh mmdvm_hs_dual_hat_fw-SR-14.7456MHz.bin
#
# Same stm32flash command as upstream's install_fw_hsdualhat.sh, but it uses a
# local file and works out the GPIO numbering on newer kernels (base 512+).
# A failed flash can't brick the hat: the STM32 bootloader is in ROM, so just
# run the script again.

set -e

FW="$1"

if [ "$(id -u)" != "0" ]; then
  echo "Run this with sudo."
  exit 1
fi

if [ -z "$FW" ] || [ ! -f "$FW" ]; then
  echo "Usage: sudo $0 <firmware.bin>"
  exit 1
fi

STM32FLASH="$(command -v stm32flash || true)"
for p in /usr/local/bin/stm32flash /usr/local/sbin/stm32flash /usr/bin/stm32flash; do
  if [ -z "$STM32FLASH" ] && [ -x "$p" ]; then
    STM32FLASH="$p"
  fi
done
if [ -z "$STM32FLASH" ]; then
  echo "stm32flash not found. Install it with: sudo apt install stm32flash"
  exit 1
fi

# Modem port from MMDVMHost's config, default to the Pi UART
PORT="/dev/ttyAMA0"
if [ -f /etc/mmdvmhost ]; then
  CFG_PORT="$(sed -n '/^\[Modem\]/,/^\[/p' /etc/mmdvmhost | grep -E '^(UARTPort|Port)=' | head -n 1 | cut -d= -f2 | tr -d '[:space:]')"
  if [ -n "$CFG_PORT" ]; then
    PORT="$CFG_PORT"
  fi
fi
case "$PORT" in
  /dev/ttyAMA*|/dev/serial0|/dev/ttyS0) ;;
  *)
    echo "MMDVMHost uses $PORT. This script is only for the GPIO hat on the Pi UART."
    exit 1
    ;;
esac

# BOOT0 is GPIO 20 and RESET is GPIO 21. Kernels 6.6+ number the header GPIOs
# from a base (512 on a Pi 4, 571 on a Pi 5), so find it.
BASE=0
for chip in /sys/class/gpio/gpiochip*; do
  case "$(cat "$chip/label" 2>/dev/null)" in
    pinctrl-bcm2835|pinctrl-bcm2711|pinctrl-rp1)
      BASE="$(cat "$chip/base")"
      break
      ;;
  esac
done
P20=$((BASE + 20))
P21=$((BASE + 21))

echo "Stopping MMDVMHost..."
systemctl stop mmdvmhost 2>/dev/null || true
killall MMDVMHost >/dev/null 2>&1 || true
sleep 1

echo "Flashing $FW to $PORT (BOOT0=GPIO$P20, RESET=GPIO$P21)..."
"$STM32FLASH" -v -w "$FW" -g 0x0 -R -i "${P20},-${P21},${P21}:-${P20},${P21}" "$PORT"

echo "Starting MMDVMHost..."
if ! systemctl start mmdvmhost 2>/dev/null; then
  echo "Could not start the mmdvmhost service; start MMDVMHost the way you normally do."
fi

echo "Done. Within a few seconds the MMDVMHost log should show:"
echo "  Debug: SR: self-recovery v2 active, last reset: reset pin"
echo "  Debug: SR: delay_us(1000) on this MCU takes us <number>"
