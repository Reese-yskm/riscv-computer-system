/* 软件模块 | entry.S | 切换应用栈并调用入口 */
.section .text.entry,"ax",@progbits
.global mario_entry
mario_entry:
    mv t0, sp
    mv t1, ra
    la sp, _stack_top
    addi sp,sp,-16
    sw t0,0(sp)
    sw t1,4(sp)
    la t0,_bss_start
    la t1,_bss_end
1:  bgeu t0,t1,2f
    sw zero,0(t0)
    addi t0,t0,4
    j 1b
2:  call mario_main
    lw ra,4(sp)
    lw sp,0(sp)
    ret
