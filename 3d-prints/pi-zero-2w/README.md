# A 3D-printed case for the Raspberry Pi Zero 2 W

A small case for a Raspberry Pi Zero 2 W running harmony-ng-linux. The lid snaps onto the base, with no
screws, and the base is open for the mini-HDMI port, both micro-USB ports and the microSD slot. There
are two lids:

- **Closed**, for a Zero 2 W without IR wiring: with a
  [USB IR device](../../docs/other-boards.md#ir-without-gpio-usb-and-built-in-receivers) on the
  micro-USB data port, or with no IR.
- **GPIO**, with a slot over the pin header. Dupont wires come out through it to IR LED and receiver
  modules outside the case, wired as in [Raspberry Pi wiring](../../docs/raspberry-pi.md#ir-wiring).
  The Zero 2 W needs a header for that: solder one on, or use a Zero 2 WH.

What else differs on a Zero 2 W: [Pi Zero 2 W](../../docs/raspberry-pi.md#pi-zero-2-w).

## Parts

| Part | Size (L × W × H) | File |
|---|---|---|
| Base | 70.6 × 35.6 × 12.5 mm | [STL](pi_zero_2w_case_base.stl) |
| Closed lid | 70.6 × 35.6 × 4.3 mm | [STL](pi_zero_2w_case_lid_closed.stl) |
| GPIO lid | 70.6 × 35.6 × 4.3 mm | [STL](pi_zero_2w_case_lid_gpio.stl) |
| All three | | [3MF](pi_zero_2w_case_all.3mf) |

Print the base and one lid. The `.3mf` has all three parts on one plate (Base, Lid_Closed,
Lid_GPIO): remove the lid you don't need before slicing.

## Source

Made in SolidCraft. The design file is not in this repository; the `.3mf` and `.stl` files are
exported from it.
