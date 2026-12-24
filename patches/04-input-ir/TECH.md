# MStar M7642 IR input technical notes

## 1. Hardware

- IR receiver: MStar TV IR block at `0x1f007b00` (PWM/IR base window).
- Register window used by the driver: `0x1f007b00..0x1f007bff`.
- Stock Android input device:
  - name: `Tcl Smart TV IR Receiver`
  - bus 0018, vendor `0x3697`, product `0x0001`
  - GIC IRQ 130 (`FIQ34` in vendor numbering)
- The remote is **RCA**, not NEC/RC5/RC6. Android dmesg shows:
  ```text
  [RCA] u8Addr = 0 u8AddrInv = f u8Cmd = f7 u8CmdInv = 8
  ```
- RCA frame:
  - header pulse 4 ms, header space 4 ms
  - bit pulse 500 us
  - bit 0 space ~1 ms, bit 1 space ~2 ms
  - 24 bits: address(4), command(8), address inverse(4), command inverse(8)
  - in the on-wire bit order captured on this board, the 24-bit value is:
    address-inverse, command-inverse, address, command
    (command = low byte; inverse checked against `~command`).

## 2. Driver flow

The driver is `drivers/input/misc/mstar-ir.c`, DT compatible
`mstar,m7642-ir`, address `0x1f007b00`.

1. In probe it configures the block for raw software decode, not hardware NEC:
   - `IR_CTRL = 0x1bf`
   - `IR_CKDIV_NUM_KEY_DATA = 12`, then `0x00cf`
   - `IR_GLHRM_NUM = 0x1804`
   - `IR_SEPR_BIT_FIFO_CTRL` bits for 16-entry FIFO and SW FIFO enable
   - drain any residual FIFO entries.
2. The receiver IRQ drains `SHOT_CNT_H_FIFO_STATUS`.
   - IRQ path: FIQ expansion `mst_intc_fiq` at `0x1f203298`, range
     `<96 159>`, child 2 maps to GIC SPI 98 (hardware IRQ 130).
   - Empty = bit 9.
   - duration = `((status & 0xf) << 16) | SHOT_CNT_L`
   - space/pulse from bit 4.
   - every read advances the FIFO with `FIFO_RD_PULSE |= 1`.
   - a 200 ms timer reports key-up after the last repeated frame.
3. State machine:
   - detect header pulse 2.5–5.5 ms;
   - detect header space 2.5–5.5 ms;
   - collect 24 bit spaces: 0.7–1.4 ms = 0, 1.5–2.4 ms = 1;
   - validate address inverse and command inverse;
   - map command to Linux keycode.
4. Key down is reported once; repeated RCA frames only extend the release
   deadline. The hrtimer reports key up 200 ms after the last frame.

## 3. Known remote commands

Captured from the Mi Home virtual remote on this TV:

| command | key |
|---|---|
| `0xf7` | HOME |
| `0xc0` | MUTE |
| `0xf9` | BACK |
| `0x62` | MENU |
| `0xa6` / `0xa7` | UP / DOWN |
| `0xa9` / `0xa8` | LEFT / RIGHT |
| `0x0b` | OK |
| `0xd0` / `0xd1` | VOL+ / VOL- |
| `0xd2` / `0xd3` | CH+ / CH- |

The driver also contains the RC199 RCA table (power, numbers, DPAD, OK,
volume/channel, etc.) as a fallback for the physical TCL remote family.

## 4. Pitfalls

- **Do not configure NEC full decode.** The TCL remote is RCA; hardware full
  decode only supports NEC and will never see its frames.
- **Do not expect hardware RC5/RC6.** RCA needs the raw FIFO and software
  state machine.
- **Drain the whole FIFO each poll.** Reading only one entry per timer loses
  the bit stream; FIFO depth is 16 entries and one frame has ~51 transitions.
- **Do not wire the IR line directly to GIC.** The receiver comes from the FIQ
  expansion block; add an `mstar,mst-intc` node at `0x1f203298` with
  `mstar,irqs-map-range = <96 159>` and child 2. Without this controller the
  direct GIC line is masked and no IRQ arrives.
- **Do not read the FIQ expansion mask at `0x1f203290`.** That is the
  FIQ0..31 window; the IR line uses the expansion window at `0x1f203298`.
- **The IR block is not enabled at mainline boot.** The bootloader leaves it
  with `IR_EN=0`; the driver must program the raw decode path explicitly.
- **Address/inverse validation:** reject malformed frames; accept the actual
  address (0 on this TV) with inverse check rather than hardcoding a vendor
  constant.
- **Remote variants differ:** RC199 command values and the Mi Home remote
  values are not identical; keep both tables or extend from captured data.
- **Input line is separate from display.** The base display image does not
  include this driver; use the input image/patch when testing remote input.

## 5. Verification

Built with:

```text
CONFIG_INPUT_EVDEV=y
CONFIG_INPUT_MISC=y
CONFIG_INPUT_MSTAR_IR=y
```

On the mainline test image:

```text
/proc/bus/input/devices:
N: Name="MStar M7642 IR Receiver"
H: Handlers=kbd event0
```

Raw capture followed by decoded input events:

```text
type=1 code=102 value=1   # HOME
type=1 code=113 value=1   # MUTE
type=1 code=158 value=1   # BACK
type=1 code=106 value=1   # RIGHT
type=1 code=28  value=1   # OK/ENTER
type=1 code=139 value=1   # MENU
```

The current image is `out/m7642-disp-gop0win.img` after building the
`input-ir` branch; `CONFIG_INPUT_MSTAR_IR` and the DT node are part of the
input patch, not the base display patch.

## 6. Wayland (Weston + Flex Launcher) integration

The input device was also tested through the full Debian/Wayland path on the
mainline input image:

- Weston 14.0.2 DRM backend with the Debian chroot;
- `libinput` log:
  ```text
  libinput: configuring device "MStar M7642 IR Receiver"
  associating input device event0 with output Unknown-1
  ```
- Flex Launcher 2.2 was running on Weston; sending the RCA RIGHT key moved
  the selection highlight from Kodi to Plex:
  - before: `logs/camera/wayland-input-before4-20261224-1458.jpg`
  - after:  `logs/camera/wayland-input-after4-20261224-1458.jpg`

### udev note

The very small Debian test rootfs lacks a normal systemd/udev startup; its
`systemd-udevd` did not populate the udev database. `libinput` therefore did
not see the device at first. The test workaround was to create the normal
udev database entry for the input node in the chroot:

```text
/run/udev/data/c13:64
I:1
E:ID_INPUT=1
E:ID_INPUT_KEY=1
E:ID_INPUT_KEYBOARD=1
E:ID_SEAT=seat0
```

(`c13:64` is `/dev/input/event0`.) On a normal Debian system udev should
populate these properties itself; this is not a kernel driver limitation.
