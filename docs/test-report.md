# Test report: ELAN 04f3:0c4b, firmware 0x2701, with elanpress

Measured on 2026-12-22 with the driver from [libfprint merge request 654](https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/654).

*AI disclosure: I did this test with an AI assistant. It built the branch, wrote the scripts, analysed the data and drafted this report. The touches and the decision to publish are mine.*

**Setup.** Lenovo IdeaPad 3 14ITL6 (82H7), Manjaro, kernel 6.18.68, fprintd 1.94.5. Branch at 94881904, built as a package; all 139 tests pass. Reports 80x80. Accepted backgrounds: median mean 3022, median sd 111 (n=474); calibration mean 2987.

**Before.** With the `elan` driver in 1.94.100, about ten enrolment attempts all ended in "protocol error".

**The recalibration path fired here.** The first open with `elanpress`, after those `elan` runs, found the pad uncalibrated and repaired it:

```
sensor not calibrated: background mean 0 sd 0, calibration mean 2976
calibration status: 0x01
calibration status: 0x03
calibration done
background mean 3023 sd 101, calibration mean 2987, delta 36
```

**Scores.** Full search (`FP_ELANPRESS_THRESHOLD=1.5`), 40 touches per enrolment, same finger both times. Wrong fingers are my own other fingers plus 40 touches by two other people.

| Enrolment | Enrolled finger | accepted at 0.85 | Wrong fingers | accepted at 0.85 | best wrong score |
|---|---|---|---|---|---|
| 1: free placement, 68 images | 60 touches | 32 | 120 | 0 | **0.832** (another person) |
| 2: guided placement, 67 images, straight touches | 30 | 30 (0.907 to 0.972) | 130 | 0 | 0.779 (own finger) |
| 2: same template, finger turned | 10 | 6 | | | |

- Seventeen of the rejects in round 1 are consecutive. For ten of them the pad was already covered when the touch began (background mean 5100 to 8700, contrast mostly about 140 instead of 700). I think it was water from a wet finger. Those ten scored 0.23 to 0.78.
- In ten later touches of round 1 the finger was turned: eight matched at 20 to 28° rotation. Five of the ten were accepted.
- For round 2 I asked for small shifts around one spot, with 10 of the 40 touches turned slightly left and 10 slightly right. Straight touches then had no rejects. This is one change among several (dry pad, more care), so I can't say which one helped.
- The 0.832 is close to 0.85, so I run 0.87 here. At 0.87 round 2 gives the same counts and round 1 drops from 32 to 30 of 60.

It is one enrolled finger on one pad, so this is not a FAR estimate.

**Lifting matters.** In a first enrolment where I did not lift properly, 30 of 59 touches began with the finger still down ("reusing the last one"), and stages passed anyway. A client can't tell the user to lift, so it is easy to end up with a repetitive template.

**One bug, found by reading the code.** `clean_background` outlives close, but its size is not stored. If the same device object is opened again and reports a larger frame, the `memcpy` in the "reusing the last one" branch reads past the old buffer. It needs a faulty or malicious device. Freeing `clean_background` in `elanpress_dim_cb` when the dimensions change would fix it. I have not reproduced it.

Set up the same day through fprintd and PAM, and confirmed with a finger for the KDE lock screen (also after suspend/resume), SDDM login, sudo and polkit. In that first hour of normal use, one sudo prompt missed the finger twice in a row and fell back to the password.
