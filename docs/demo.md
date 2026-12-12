# Demonstration

## In simulation (verified)
    make demo          # drives rtl/fpga/fpga_top.sv like a user would; reports/demo.txt

## On a board (NOT performed: no board available)
The wrapper is board-independent and written for Lattice ECP5.

1. Fill in the `LOCATE` lines in `constraints/fpga_top.lpf` from your schematic.
   If your clock is faster than the reported Fmax, add a PLL or divider.
2. `make synth` builds demo-program images (`build/prog/synthdemo.*`) and the
   netlist `build/synth/protected_demo.json`.
3. `nextpnr-ecp5 --<device> --package <pkg> --json build/synth/protected_demo.json --lpf constraints/fpga_top.lpf --textcfg demo.config`
4. `ecppack demo.config demo.bit`, then load with your board's programmer.

Press `btn_reset`, set `sw_scenario`, press `btn_inject`.
`led_status` = {recovery, mismatch, iparity, ded, sec, machine_check, halted, done}.

| `sw_scenario` | Fault | `sw_handler` | Expected `led_status` |
|---|---|---|---|
| 0 | none | 0 | 00000000 |
| 1 | register single bit | 0 | 00001000 |
| 2 | memory single bit | 0 | 00001000 |
| 3 | memory double bit | 0 / 1 | 00010110 / 10010100 |
| 4 | instruction parity | 0 / 1 | 00100110 / 10100000 |
| 5 | ALU transient | 0 | 11000000 |
| 6 | ALU permanent | 0 | 01000110 |
| 7 | register double bit | 0 | 00010110 |

`sw_sel`/`sw_byte` page the counters (0..15), MCAUSE (16), MEPC (17), TOHOST (18)
and GPIO (19) onto `led_debug`. Storage faults persist until the word is
rewritten; reload the bitstream to restore RAM and register contents, because
reset does not reinitialise them.
