/* 软件模块 | eval.h | 处理整数表达式 */
#ifndef MYOS_EVAL_H
#define MYOS_EVAL_H
#include <stdint.h>

/* ============================================================
 * 表达式结果保存 32 位补码位型，不依赖宿主 signed 溢出行为。
 * error_column 为相对表达式开头的零起始字节位置，供后续界面使用。
 * 返回 1 表示成功，返回 0 时 value 为 0，error 保存静态错误说明。
 * ============================================================ */
typedef struct {
    uint32_t value;
    const char *error;
    unsigned int error_column;
} eval_result_t;

int eval_expression(const char *expression,eval_result_t *result);
void eval_execute(const char *expression);
#endif
