ENTRY(_start)
MEMORY { ROM (rx) : ORIGIN = 0x08000000, LENGTH = 32M  IWRAM (rwx) : ORIGIN = 0x03000000, LENGTH = 32K }
SECTIONS {
  .text : { KEEP(*(.header)) *(.text*) *(.rodata*) } > ROM
  .data : { *(.data*) *(.bss*) } > IWRAM AT > ROM
}
