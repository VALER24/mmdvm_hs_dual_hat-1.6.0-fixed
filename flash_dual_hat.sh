#!/bin/bash
#
# Flash an MMDVM_HS_Dual_Hat on the Raspberry Pi GPIO UART.
# Works on Pi-Star, WPSD or a plain MMDVMHost install, Pi Zero to Pi 5.
#
#   sudo ./flash_dual_hat.sh <firmware.bin>              GPIO reset into the bootloader (normal)
#   sudo ./flash_dual_hat.sh --no-reset <firmware.bin>   the board is already in its bootloader
#                                                        (BOOT0 jumpered high and power cycled)
#
# The script drives BOOT0 (GPIO20) and RESET (GPIO21) itself, waits for the
# bootloader to come up, then flashes. Clone MCUs often need more time after
# reset than stm32flash's own GPIO sequence gives them ("Failed to init
# device"), so each retry waits longer and tries a slower baud rate too.
# A failed flash can't brick the hat: the bootloader is in ROM, just run the
# script again.

set -u

NO_RESET=0
if [ "${1:-}" = "--no-reset" ]; then
  NO_RESET=1
  shift
fi
FW="${1:-}"

if [ "$(id -u)" != "0" ]; then
  echo "Run this with sudo."
  exit 1
fi

if [ -z "$FW" ] || [ ! -f "$FW" ]; then
  echo "Usage: sudo $0 [--no-reset] <firmware.bin>"
  exit 1
fi

# Prefer the stm32flash that WPSD / Pi-Star ship for their own modem updater
STM32FLASH=""
for p in /usr/local/bin/firmware/utils/stm32flash /usr/local/bin/stm32flash /usr/local/sbin/stm32flash "$(command -v stm32flash 2>/dev/null)" /usr/bin/stm32flash; do
  if [ -n "$p" ] && [ -x "$p" ]; then
    STM32FLASH="$p"
    break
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

# ---------------------------------------------------------------------------
# GPIO helpers: pinctrl (Raspberry Pi OS Bookworm, any Pi) or sysfs
# ---------------------------------------------------------------------------
BASE=0
for chip in /sys/class/gpio/gpiochip*; do
  case "$(cat "$chip/label" 2>/dev/null)" in
    pinctrl-bcm2835|pinctrl-bcm2711|pinctrl-rp1)
      BASE="$(cat "$chip/base")"
      break
      ;;
  esac
done

USE_PINCTRL=0
if command -v pinctrl >/dev/null 2>&1; then
  USE_PINCTRL=1
fi

gpio_set() {   # gpio_set <header GPIO number> <0|1>
  if [ "$USE_PINCTRL" = "1" ]; then
    if [ "$2" = "1" ]; then pinctrl set "$1" op dh; else pinctrl set "$1" op dl; fi
  else
    local n=$((BASE + $1))
    [ -d "/sys/class/gpio/gpio$n" ] || echo "$n" > /sys/class/gpio/export 2>/dev/null
    sleep 0.05
    echo out > "/sys/class/gpio/gpio$n/direction" 2>/dev/null
    echo "$2" > "/sys/class/gpio/gpio$n/value"
  fi
}

enter_bootloader() {   # enter_bootloader <seconds to wait after reset>
  gpio_set 20 1        # BOOT0 high
  sleep 0.1
  gpio_set 21 0        # hold in reset
  sleep 0.2
  gpio_set 21 1        # release: boots the ROM bootloader
  sleep "$1"
}

run_firmware() {
  gpio_set 20 0        # BOOT0 low
  sleep 0.1
  gpio_set 21 0
  sleep 0.2
  gpio_set 21 1        # reset into the new firmware
}

# ---------------------------------------------------------------------------

echo "stm32flash: $STM32FLASH ($("$STM32FLASH" -h 2>&1 | head -n 1))"
echo "Port:       $PORT"
if [ "$USE_PINCTRL" = "1" ]; then
  echo "GPIO:       pinctrl (BOOT0=GPIO20, RESET=GPIO21)"
else
  echo "GPIO:       sysfs base $BASE (BOOT0=GPIO$((BASE + 20)), RESET=GPIO$((BASE + 21)))"
fi

echo "Stopping MMDVMHost..."
# Keep watchdog jobs from restarting MMDVMHost onto the port mid-flash
CRON_WAS_ACTIVE=0
TIMER_WAS_ACTIVE=0
if systemctl is-active --quiet cron 2>/dev/null; then
  CRON_WAS_ACTIVE=1
  systemctl stop cron
fi
if systemctl is-active --quiet mmdvmhost.timer 2>/dev/null; then
  TIMER_WAS_ACTIVE=1
  systemctl stop mmdvmhost.timer
fi
restore_services() {
  if [ "$TIMER_WAS_ACTIVE" = "1" ]; then systemctl start mmdvmhost.timer; fi
  if [ "$CRON_WAS_ACTIVE" = "1" ]; then systemctl start cron; fi
}
trap restore_services EXIT

systemctl stop mmdvmhost 2>/dev/null || true
killall MMDVMHost >/dev/null 2>&1 || true
sleep 1

# Anything else talking on the modem port will break the bootloader handshake
if command -v fuser >/dev/null 2>&1; then
  USERS="$(fuser "$PORT" 2>/dev/null | tr -s ' ')"
  if [ -n "$USERS" ]; then
    echo "These processes still have $PORT open:"
    for pid in $USERS; do ps -o pid=,comm= -p "$pid"; done
    echo "Stop them (or the service that restarts them) and run this again."
    exit 1
  fi
fi

OK=0
ATTEMPT=0
for settings in "0.5 57600" "1.5 57600" "1.5 19200"; do
  ATTEMPT=$((ATTEMPT + 1))
  WAIT="${settings% *}"
  BAUD="${settings#* }"

  if [ "$NO_RESET" = "1" ]; then
    echo "Attempt $ATTEMPT: board should already be in its bootloader, $BAUD baud..."
  else
    echo "Attempt $ATTEMPT: resetting into the bootloader, waiting ${WAIT}s, $BAUD baud..."
    enter_bootloader "$WAIT"
  fi

  if "$STM32FLASH" -b "$BAUD" -w "$FW" -v "$PORT"; then
    OK=1
    break
  fi
  echo
done

if [ "$NO_RESET" = "0" ]; then
  run_firmware
fi

if [ "$OK" != "1" ]; then
  echo
  echo "FLASH FAILED: the board never answered its bootloader."
  echo "Your modem still has its old firmware unless a write had started; run the script again either way."
  echo "If your board has a jumper that forces the bootloader: power off, set it, power on, then run"
  echo "  sudo $0 --no-reset $FW"
  exit 1
fi

if [ "$NO_RESET" = "1" ]; then
  echo
  echo "Flashed. Now power off, take the board out of boot mode (remove the jumper), power on."
  exit 0
fi

echo "Starting MMDVMHost..."
if ! systemctl start mmdvmhost 2>/dev/null; then
  echo "Could not start the mmdvmhost service; start MMDVMHost the way you normally do."
fi

echo "Done. Within a few seconds the MMDVMHost log should show:"
echo "  Debug: SR: self-recovery v4 active, last reset: reset pin"
echo "  Debug: SR: delay_us(1000) on this MCU takes us <about 1000>"
echo "  Debug: SR: exact delays on; the original busy loop for 1000 us takes us <number>"
