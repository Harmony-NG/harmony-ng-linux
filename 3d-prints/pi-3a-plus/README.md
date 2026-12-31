# Pi Harmony Box: a 3D-printed enclosure for the Raspberry Pi 3A+

A case for a Raspberry Pi 3 Model A+ running harmony-ng-linux. V1 to V4 have brackets in the lid for
an IR LED and a 38 kHz IR receiver, wired to the GPIO pins as in
[Raspberry Pi wiring](../../docs/raspberry-pi.md#ir-wiring). V5 is a low, plain case with no IR
brackets, for a [USB IR device](../../docs/other-boards.md#ir-without-gpio-usb-and-built-in-receivers) or a build
without IR.

Each part is here as `.3mf` and `.stl`, laid flat on the face it prints on, with no supports needed.

## Versions

| Version | Size (L × W × H) | IR | Openings | Base | Lid |
|---|---|---|---|---|---|
| V1: roomy, closed | 89 × 67 × 64.5 mm | IR LED and receiver in the lid | Micro-USB power, 3.5 mm audio | [3MF](v1-roomy-closed-base.3mf) · [STL](v1-roomy-closed-base.stl) | standard ([3MF](lid-standard-v1-v2-v3.3mf) · [STL](lid-standard-v1-v2-v3.stl)) |
| V2: compact, closed | 89 × 67 × 40.5 mm | IR LED and receiver in the lid | Micro-USB power, 3.5 mm audio | [3MF](v2-compact-closed-base.3mf) · [STL](v2-compact-closed-base.stl) | standard ([3MF](lid-standard-v1-v2-v3.3mf) · [STL](lid-standard-v1-v2-v3.stl)) |
| V3: roomy, all ports | 89 × 67 × 64.5 mm | IR LED and receiver in the lid | Micro-USB, audio, HDMI, USB-A, micro-SD | [3MF](v3-roomy-full-ports-base.3mf) · [STL](v3-roomy-full-ports-base.stl) | standard ([3MF](lid-standard-v1-v2-v3.3mf) · [STL](lid-standard-v1-v2-v3.stl)) |
| V4: compact, all ports | 89 × 67 × 40.5 mm | IR LED and receiver in the lid | Micro-USB, audio, HDMI, USB-A, micro-SD | [3MF](v4-compact-full-ports-base.3mf) · [STL](v4-compact-full-ports-base.stl) | V4's own ([3MF](lid-compact-full-ports-v4.3mf) · [STL](lid-compact-full-ports-v4.stl)) |
| V5: plain | 89 × 67 × 28.5 mm | none (USB IR device, or no IR) | Micro-USB, audio, HDMI, USB-A, micro-SD | [3MF](v5-plain-pi3a-no-ir-base.3mf) · [STL](v5-plain-pi3a-no-ir-base.stl) | plain ([3MF](lid-plain-no-ir-v5.3mf) · [STL](lid-plain-no-ir-v5.stl)) |

## Choosing one

- Roomy (V1, V3: 64.5 mm) leaves room above the Pi for wiring and Dupont jumpers.
- Compact (V2, V4: 40.5 mm) is 24 mm shorter. It keeps the Pi's 5 mm standoffs and about 12.4 mm for
  wires to bend above standard 14 mm female Dupont housings. In V2 the audio jack is tight next to
  the Dupont pins.
- Closed (V1, V2) has openings only for power and the 3.5 mm audio jack.
- All ports (V3, V4) also opens the Pi 3A+'s HDMI, USB-A and micro-SD slot. V4's lid has both IR
  brackets on the -X side, so they stay clear of the USB-A port on +X; V1, V2 and V3 share the
  standard lid.
- Plain (V5: 28.5 mm) has a flat lid with no IR openings or brackets, and every port open. Use it
  with a USB IR transceiver (the USB-A port is free for it), or with no IR at all.

## Printing

- Every part is laid flat on the face it prints on; the lids are upside down, their top on the
  build plate.
- 0.2 mm layers, 2 or 3 perimeters, 15–20% infill, no supports.
- Screws: M2.5 (or M2) for the Pi on its standoffs (1.75 mm pilot holes); M3 for the lid corners and
  the IR brackets (2.6 mm pilot holes, 3.4 mm clearance holes).

## Source

All five versions are configurations of one parametric SolidCraft design (`Pi Harmony Box - v01.sc`,
its Config Table). The design file is not in this repository; the `.3mf` and `.stl` files are
exported from it.
