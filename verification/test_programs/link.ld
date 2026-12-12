OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY {
  IMEM (rx) : ORIGIN = 0x80000000, LENGTH = 16K
  DMEM (rw) : ORIGIN = 0x80010000, LENGTH = 16K
}
SECTIONS {
  .text : { KEEP(*(.text.init)) *(.text*) } > IMEM
  .data : { *(.data*) *(.rodata*) *(.sdata*) *(.tohost*) *(.bss*) *(.sbss*) } > DMEM
}
