# Kindles with Linux before 3.2

For the Kindle Paperwhite 3 (firmware 5.16.2.1.1, Linux 3.0.35, i.MX6 SoloLite,
512 MB). The unchanged 0.1.0 bundle stops there with `FATAL: kernel too old`.
`run.sh` switches this mode on by itself when `uname -r` is older than 3.2;
other devices run as before.

| Problem | Solution |
| --- | --- |
| Debian's glibc 2.31 refuses kernels before 3.2 | `patch_ld.py` changes three instructions in a copy of the bundled loader (minimum 3.0, no per-library ABI note check). It only accepts the exact loader of 0.1.0, checked by SHA-256. |
| Touchscreen `cyttsp4_mt` isn't recognised: no `INPUT_PROP_DIRECT`, no `EVIOCGMTSLOTS`, no `EVIOCSCLOCKID` | `touchfix.c`, a small preloaded library, answers these ioctls and stamps the events. |
| 512 MB without swap: a full memory freezes the Kindle | One process instead of three, the Kindle UI is stopped during `launch`, and `old-kernel.sh` ends the browser below 45 MB available. |
| Slow pages look like a hang | Small seconds counter in the bottom right corner while the browser is busy. |

A short press on the power button also ends the browser. The log is copied to
`kobrowser/last.log`, readable over USB.

A glibc built with `--enable-kernel=3.0.0` isn't possible with 2.31 as is (its
minimum is 3.2), hence the binary patch. glibc is LGPL-2.1-or-later; the patched
file is generated at build time and not stored here.

## Status

* On a real Paperwhite 3: an earlier build of these changes starts, takes touch
  input and opens the Onleihe (German library lending) start page.
* Under qemu-arm (`-r 3.0.35`) only: the loading indicator, fast JavaScript and
  this repository layout.
* Not tested: the complete `package/build.sh` run, and other Kindle models.
