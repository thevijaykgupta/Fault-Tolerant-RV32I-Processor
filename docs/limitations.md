# Known limitations

**Not done or not measured**
* No physical FPGA run and no bitstream (no board, no pin assignments).
* No power figures. No hold analysis (nextpnr 0.6 does not report it).
* Gate-level simulation is zero-delay and uses an iCE40 netlist, not the ECP5
  netlist that area and timing come from.
* No Vivado, Quartus or Questa runs. No formal verification.

**Fault-coverage holes**
* Operand registers, forwarding muxes, store data, PC, decode/control, pipeline
  registers, addresses, the link adder, the comparator, the recovery controller
  and MMIO registers are unprotected.
* Three or more flips in a SECDED word can be silently mis-corrected.
* An even number of flips in an instruction word passes parity.
* ECC protects data, not addresses.
* No scrubbing, so a latent single-bit error can later become a double.

**Architecture**
* No CSRs or privileged mode; trap state is exposed through MMIO. A handler can
  report and stop, but there is no `mret` or register shadow for transparent resume.
* A reset does not clear registers or RAM.
* Injection support pauses the pipeline for three cycles per storage fault.
* The keep attributes that preserve redundancy also block some optimisation in
  both builds.

**Next steps, in order of value**
1. Parity or duplication on operands, forwarding selects and store data (the
   largest remaining silent-corruption source).
2. Write-back of corrected values (scrubbing).
3. Pipeline the compare-to-flush path to recover clock frequency.
4. Interleaved parity for instruction memory.
5. Zicsr and `mret` for a standard fault handler.
6. Run on hardware and add timing-annotated simulation.
