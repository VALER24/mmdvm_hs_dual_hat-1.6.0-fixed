MMDVM_HS_Dual_Hat firmware with self-recovery, v3
=================================================

The failure it targets (duplex DMR, many units, same as MMDVM_HS GitHub
issue #170): after a while the hotspot still transmits, but radios can't
decode it. Keying up gives "Repeater Not Found", network traffic shows on the
dashboard but the radio stays silent. Restarting MMDVMHost fixes it. That
restart stops the transmitter, reprograms both ADF7021 radio chips and starts
a fresh TX bit stream. This firmware does the same thing on-board as soon as
there is evidence the transmitter has gone bad.

Built from upstream MMDVM_HS master (183a03f, Nov 2026) plus three patches
(0001-0003). The version string ends in "GitID #46aacd5".

New in v3: exact delays. On the Hamspot's clone MCU the firmware's
busy-wait delays run a third short (delay_us(1000) measured 666 us), and
that includes the 26 us timing that switches the TX chip back to receive
at the end of every transmission. v3 times every delay on the CPU's own
clock counter, so it is exact on clones and unchanged on genuine STM32s.
If this is the root cause, the "transmitter restarted" lines should stop
appearing. Everything from v2 is still there as a safety net.


Files
-----
Pick the TCXO your modem reports ("14.7456MHz" or "12.2880MHz"):

  mmdvm_hs_dual_hat_fw-SR3-14.7456MHz.bin        recommended
  mmdvm_hs_dual_hat_fw-SR3-12.288MHz.bin
  mmdvm_hs_dual_hat_fw-SR2-14.7456MHz.bin        v2 (loop delays), for A/B comparison
  mmdvm_hs_dual_hat_fw-SR3-noWDT-*.bin           same, without the hardware
                                                 watchdog (for clone MCUs whose
                                                 watchdog misbehaves, see below)
  mmdvm_hs_dual_hat_fw-stock-*.bin               same source, no patches (rollback)

Flash:   sudo ./flash_dual_hat.sh mmdvm_hs_dual_hat_fw-SR3-14.7456MHz.bin
Undo:    sudo ./flash_dual_hat.sh mmdvm_hs_dual_hat_fw-stock-14.7456MHz.bin

WPSD's modem firmware updater would replace this with its own build, so don't
run it on units that have this firmware.


What it does
------------
Duplex DMR transmit path (new in v2):
 1. Wake-up watchdog. A radio that can't hear its repeater keeps sending
    Downlink Activate (BS_Dwn_Act). If two arrive within 5 s while the
    hotspot has already been transmitting for 0.7 s, the radio can't decode
    it: the TX path is restarted (TX bits dropped, burst framing restarted,
    both chips reprogrammed). Takes ~15 ms; the radio usually catches the
    hotspot on its next wake-up attempt. Each wake-up's CRC is checked, so
    noise and other CSBK types (SMS/GPS preambles) can't trigger it.
 2. Bit slip. If the transmitter ever runs out of bits mid-transmission and
    is refilled without stopping, every 4FSK symbol after that is wrong. The
    TX path is restarted right away.
 3. Long-TX refresh. A transmission that has been on for 10 minutes (busy
    talkgroups) is restarted at a moment when only idle bursts are going out.

Radio chips:
 4. Clock-stall watchdog: a chip whose clock stops for 1 s is reprogrammed.
 5. Idle refresh: single-mode setups get the chips reprogrammed after 5
    minutes of complete idle (multi-mode setups already get this constantly
    from the mode scanner).

Last resorts:
 6. More than 3 fixes from 1, 2 or 4 in 60 s: RF off, the modem goes silent
    for 3 s, then the MCU resets. MMDVMHost logs "No reply from the modem",
    reconnects and resends the full configuration by itself (~8-10 s).
 7. Hardware watchdog: the MCU resets if its main loop stops for ~4 s.

MMDVMCal / calibration modes are left completely alone.


Log lines (MMDVMHost log, shown even with Debug=0)
---------------------------------------------------
Once per modem boot:
  Debug: SR: self-recovery v3 active, last reset: power on | reset pin |
             WATCHDOG (modem had hung) | SELF-RECOVERY restart
  Debug: SR: delay_us(1000) on this MCU takes us N
       Should be ~1000 with v3 (exact delays working).
  Debug: SR: exact delays on; the original busy loop for 1000 us takes us M
       How fast this MCU runs the stock firmware's delay loop. ~1000 on a
       genuine STM32; 666 on the Hamspot's clone MCU.

When something is fixed:
  Debug: SR: radio keeps sending wake-ups while we transmit (it can't decode us), transmitter restarted, fixes N
  Debug: SR: TX ran out of bits mid-transmission (bit slip), transmitter restarted, fixes N
  Debug: SR: ADF7021 #1 clock stopped, reprogrammed, fixes N
  Debug: SR: ADF7021 #2 clock stopped, reprogrammed, fixes N
  Debug: SR: fixes are not sticking, restarting modem, fixes N

Diagnostic only:
  Debug: SR: MMDVMHost stopped polling for >1 s, modem dropped to idle, count N
       The modem drops to idle (and stops transmitting) if MMDVMHost doesn't
       poll it for about a second. If these show up around failures, the
       trigger is on the Pi side, not in the modem.

The routine refreshes (3 and 5) are silent.


Clone MCU note
--------------
If a unit's log shows "last reset: WATCHDOG" over and over without any other
SR lines, its watchdog doesn't behave like an STM32's: use the noWDT file.


Tuning (Config.h / configs/MMDVM_HS_Dual_Hat-SR.h)
-------------------------------------------------
  ENABLE_SELF_RECOVERY          everything above except 7
  SR_IDLE_REFRESH_MINUTES 5     0 turns 5 off
  SR_TX_REFRESH_MINUTES 10      0 turns 3 off
  SR_EXACT_DELAYS               v3 exact delays
  ENABLE_HW_WATCHDOG            7
  More in SelfRecovery.cpp (SR_TX_SETTLE_MS, SR_WAKEUP_COUNT, SR_STALL_MS, ...)

With ENABLE_SELF_RECOVERY, SR_EXACT_DELAYS and ENABLE_HW_WATCHDOG off, the
build is identical to stock.


Rebuild
-------
  git clone https://github.com/juribeparada/MMDVM_HS && cd MMDVM_HS
  git checkout 183a03f && git am /path/to/000*.patch
  git submodule update --init
  cp configs/MMDVM_HS_Dual_Hat-SR.h Config.h && make
  -> bin/mmdvm_f1.bin
