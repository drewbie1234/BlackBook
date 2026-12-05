    .section .header, "ax"
    .arm
    .global _start
_start:
    b reset
    .fill 156, 1, 0          @ logo area left blank (homebrew; not checked by mGBA's HLE BIOS)
    .ascii "BBTESTROM\0\0\0" @ title (12)
    .ascii "BBT0"            @ game code
    .ascii "00"              @ maker
    .byte 0x96, 0, 0
    .fill 7, 1, 0
    .byte 0                  @ version
    .byte 0                  @ complement (patched after link)
    .byte 0, 0
reset:
    mov r0, #0x12            @ IRQ mode stack
    msr cpsr_c, r0
    ldr sp, =0x03007FA0
    mov r0, #0x1F            @ system mode
    msr cpsr_c, r0
    ldr sp, =0x03007F00
    ldr r0, =main
    bx r0
    .ltorg
    .section .rodata
    .ascii "SRAM_V113"       @ tells emulators this cart has 32 KB SRAM
    .align 2
