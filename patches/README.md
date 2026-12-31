# DTS patch

`mpv-dts.patch` is applied directly to the official `mpv-player/mpv` source tree by the Windows build workflow.

The workflow requires a full 40-character upstream mpv commit SHA. It does not poll upstream or maintain a separate mpv fork. If the DTS patch no longer applies cleanly to the selected commit, the build fails.

The patch was prepared against mpv commit `58b912f0c0eeb94e29d81883a1859aa8f42feeaf` and adds the `lavcdtsenc` audio filter, its filter registry entries, Meson source registration, and documentation. It uses FFmpeg's DCA encoder, outputs DTS Core in IEC 61937 type-I bursts, defaults to the 1536 DTS rate index with a 1509000 bit/s frame budget, and exposes PCMR source-resolution metadata as 16/20/24-bit (default 24-bit).
