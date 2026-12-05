MMDVM_HS_Dual_Hat firmware with self-recovery, v4
=================================================

v3's exact delays did not stop the "radio can't decode the hotspot" failure
(it came back after 3h20m), so v4 is about finding out what the bad state
actually is. The fixes from v2/v3 are all still there.

Built from upstream MMDVM_HS master (183a03f) plus patches 0001-0004.
Version string ends in "GitID #b2e8181".


Files
-----
  mmdvm_hs_dual_hat_fw-SR4-diag-14.7456MHz.bin   for your test unit now
  mmdvm_hs_dual_hat_fw-SR4-14.7456MHz.bin        production (same fixes as v3, plus snapshots)
  mmdvm_hs_dual_hat_fw-SR4-12.288MHz.bin         production, 12.288 MHz TCXO
  mmdvm_hs_dual_hat_fw-SR3-14.7456MHz.bin        previous version
  mmdvm_hs_dual_hat_fw-stock-14.7456MHz.bin      rollback

Flash:   sudo ./flash_dual_hat.sh mmdvm_hs_dual_hat_fw-SR4-diag-14.7456MHz.bin


What's new
----------
All v4 builds:
  - Every fix logs a snapshot of the transmit path first:
      SR: fault R0=5C2A3B10 f=438800 m=2 p=2 c=2 k=14 tx=1 on=3 d=1,0 n=57 pg=0 cw=0 up=200
  - When the radio's voice arrives after a fix:
      SR: confirmed, the radio is hearing us again after step N

Diagnostic build only:
  - The fix goes in three steps, smallest first, so the log shows which part
    of the transmit path was bad:
      step 1  TX restart only (new bit stream and burst framing)
      step 2  every ADF7021 register rewritten, no chip reset
      step 3  chip reset and full reprogram (what v2/v3 did straight away)
    Each step needs fresh evidence (the radio's wake-ups), so you may need to
    key up two or three times before it connects. A full modem restart still
    follows if step 3 doesn't work.
  - A status snapshot every 15 minutes.
  - Tripwires, logged the moment they happen:
      SR: R0 changed ...                 TX frequency word in RAM changed
      SR: set up for CW ID ...           chips reconfigured for CW ID
      SR: set up for POCSAG ...          chips reconfigured for a page
      SR: DMR TX ON CW/POCSAG SETUP ...  DMR going out while they still are


Reading a snapshot
------------------
  R0     TX frequency word the firmware loads into the TX chip (hex)
  f      TX frequency, kHz
  m      modem state       0 idle, 1 D-Star, 2 DMR, 3 YSF, 4 P25, 5 NXDN,
  p      last DV mode        6 POCSAG, 7 M17, 97 CW ID
  c      mode the chips were last set up for (same numbers)
  k      chip set-ups since power on
  tx/on  transmitting, and for how many seconds
  d      DMR TX state, bytes pending
  n      transmissions since power on
  pg/cw  POCSAG page / CW ID in progress
  up     minutes since MMDVMHost configured the modem


After a failure, send me
------------------------
  grep -h "SR:" /var/log/pi-star/MMDVM-*.log | tail -40


Rebuild
-------
  git clone https://github.com/juribeparada/MMDVM_HS && cd MMDVM_HS
  git checkout 183a03f && git am /path/to/000*.patch
  git submodule update --init
  cp configs/MMDVM_HS_Dual_Hat-SR-diag.h Config.h && make
