/* 软件模块 | startup.S | 初始化固件运行环境 */
    .section .text.entry, "ax", @progbits
    .globl entry
    .type entry, @function
entry:
    /* 须与 soc_defs.vh 中的 SOC_STACK_TOP = 0x00120000 一致。 */
    li      sp, 0x00120000
    lla     t0, _bss_start
    lla     t1, _bss_end
.Lbss:
    bgeu    t0, t1, .Lstart
    sw      zero, 0(t0)
    addi    t0, t0, 4
    j       .Lbss
.Lstart:
    call    main
.Lstop:
    j       .Lstop
    .size entry, .-entry
