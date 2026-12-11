# AOC Q24G2 on an M3 Max (macOS 27.2), measured 2026-11-01

Connection: MacBook Pro (M3 Max) in clamshell mode, AOC Q24G2 as the only display, through a dock over DisplayPort
(`Transport` = DP -> DP). BetterDisplay 5.2.1 was running and controls the same monitor over DDC.

## Identity and pairing

| Field | Value |
| --- | --- |
| CGDirectDisplayID | 5 (main) |
| CG vendor / model / serial | 0x05E3 / 0xB205 / 30 |
| EDID | AOC, product 0xB205, serial 30, serial string SAMPLE0000030, name Q24G2, week 18 / 2023 |
| Identity key | `AOC-B205-SAMPLE0000030` |
| Display pipe | `dispext0` |
| Framebuffer | `IOService:/AppleARMPE/arm-io@10F00000/AppleH15IO/dispext0@4000000/IOMobileFramebufferShim` |
| DCPAVServiceProxy parent | `dispext0:dcpav-service-epic:0`, Location `External` |
| Pairing score | 16 of 16 (framebuffer path 10, vendor+product 3, serial 2, name 1) |
| Registry scan time | 84 ms |

The framebuffer node is named `IOMobileFramebufferShim` on this machine (older systems use `AppleCLCD2`).
CoreDisplay's `IODisplayLocation` for display 5 equals the framebuffer path exactly.

## DDC/CI behaviour

| Observation | Evidence |
| --- | --- |
| Brightness range 0 to 100, value 25 at test time | Get VCP reply `6E 88 02 00 10 00 00 64 00 19 D9` |
| The DDC engine dozes: after about a second idle, a single request gets a null message `6E 80 BE` | single request after 1 s idle -> null; two requests 10 ms apart -> full reply, every time |
| Each completed reply puts it back to sleep: a request sent right after a read is dropped | write, read, write, read sequences all returned null |
| Both request checksum styles are accepted once the engine is awake | double `legacy` (0x6E seed) and double `standard` (0x6E ^ 0x51) both answered |
| The null message carries only 3 fresh bytes; the rest of the 11-byte buffer is stale data from an earlier reply | `6E 80 BE` + tail of the previous reply |

Consequence for DDCKit: every message (Set VCP and Get VCP request) is sent `writeCycles` (default 2) times,
10 ms apart. MonitorControl and m1ddc repeat their requests too.

## Timings with the default pacing profile

| Operation | Time |
| --- | --- |
| Get VCP 0x10 (2 requests, 50 ms reply delay, read) | 71 to 80 ms |
| Set VCP 0x10 with read-back verification | 243 to 340 ms |

## Write test

25 -> 24 -> 25 with read-back, both verified; the monitor was left at its original 25.
