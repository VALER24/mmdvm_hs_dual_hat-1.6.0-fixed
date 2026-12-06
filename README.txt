MMDVM_HS_Dual_Hat firmware with self-recovery, v5
=================================================

What v4's snapshots showed
--------------------------
Two failures on the test unit (Dec 5, 4:55 pm and 8:26 pm):
  - The firmware's own state was correct both times: same TX frequency word,
    DMR mode, no CW ID, no POCSAG, no bit slips, MMDVMHost polling normally.
  - Restarting the transmission (step 1) never helped.
  - 4:55 pm: rewriting the TX chip's registers (step 2) fixed it.
  - 8:26 pm: the rewrite didn't help, only a chip reset (step 3) did. ifConf
    writes the same registers either way, so something it never rewrites
    was wrong.
Conclusion: the ADF7021 TX chip's register contents get corrupted while the
hotspot runs, sometimes in a register the firmware only sets at power-up.

New in v5
---------
  SR_SAFE_SPI        Register writes to the ADF7021s use ~1 us per half bit
                     instead of ~40 ns (three NOPs), so data and clock settle
                     long before every edge. The chip doesn't mind slow writes.
                     The bit interrupt's latch pulses are untouched.
  SR_TX_END_REFRESH  Duplex: reset and reprogram both chips at the end of
                     every transmission (~11 ms, while nothing is on the air),
                     like the multi-mode scanner already does constantly. A
                     corrupted chip can't carry over into the next transmission.
  Long-TX refresh    every 2 minutes instead of 10 (production builds).

Everything from v2-v4 is still in.

Files
-----
  mmdvm_hs_dual_hat_fw-SR5-diag-14.7456MHz.bin   test unit: v4 diagnostics + SR_SAFE_SPI only.
                                                 A clean test of whether the write timing is the
                                                 cause. Compare with v4: 2 failures in ~3.75 h.
  mmdvm_hs_dual_hat_fw-SR5-14.7456MHz.bin        production: SR_SAFE_SPI + SR_TX_END_REFRESH
  mmdvm_hs_dual_hat_fw-SR5-12.288MHz.bin         production, 12.288 MHz TCXO
  mmdvm_hs_dual_hat_fw-SR4-diag-14.7456MHz.bin   previous diagnostic build
  mmdvm_hs_dual_hat_fw-stock-14.7456MHz.bin      rollback

Flash:   sudo ./flash_dual_hat.sh mmdvm_hs_dual_hat_fw-SR5-diag-14.7456MHz.bin

After a day, send:
  grep -h "SR:" /var/log/pi-star/MMDVM-*.log | tail -60

Reading the result (diagnostic build)
-------------------------------------
  No "SR: fault" lines over a full day of normal use: the write timing was
  the cause, and the production build adds the TX-end refresh on top.
  Faults still appearing: the corruption comes from somewhere else (RF from
  the TX getting into the control lines, supply noise, the board itself).
  Production's TX-end refresh still limits each one to a single transmission,
  and the next things to try are slower pin edges or a scope on SLE/SCLK.

Snapshot fields, tunables and rebuild steps: see the v4 README; nothing
changed there. Rebuild with patches 0001-0005 on upstream 183a03f.
