    .section .text.entry, "ax", @progbits
    .globl entry
    .type entry, @function
entry:
    /* Must match SOC_STACK_TOP = 0x00120000 in soc_defs.vh. */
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
