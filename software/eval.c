/* 软件模块 | eval.c | 处理整数表达式 */
#include "sys.h"
#include "eval.h"

/* ============================================================
 * 终端整数表达式求值
 *
 * 数值：十进制或 0x 十六进制，字面量范围 0～0xFFFFFFFF。
 * 运算结果按 32 位补码解释；加减乘及取负按低 32 位回绕。
 * 比较、除法和余数使用有符号语义，除法向零取整。
 * INT_MIN / -1 返回 INT_MIN，INT_MIN % -1 返回 0。
 *
 * 优先级从低到高：||、&&、== !=、< <= > >=、+ -、* / %、一元 + - !。
 * 二元运算左结合，括号覆盖优先级，逻辑运算返回 0 或 1。
 * 短路时仍解析右侧语法，但不执行其运算，不触发除零错误。
 *
 * 使用优先级递归解析，不分配堆、不读取寄存器或外设。
 * 递归进入最多 24 次，为当前 4 KiB 栈保留余量。
 * 只实现约定的整数表达式，不扩展变量、赋值、浮点或指针解引用。
 * ============================================================ */
#define EVAL_MAX_DEPTH 24u
#define EVAL_SIGN_BIT UINT32_C(0x80000000)

typedef enum {
    OP_NONE,OP_OR,OP_AND,OP_EQ,OP_NE,OP_LT,OP_LE,OP_GT,OP_GE,
    OP_ADD,OP_SUB,OP_MUL,OP_DIV,OP_REM
} operator_kind;

typedef struct {
    operator_kind kind;
    unsigned int width,precedence;
} expression_operator;

typedef struct {
    const char *begin,*cursor,*error;
    unsigned int error_column,depth;
} expression_parser;

static void skip_space(expression_parser *parser)
{
    while(*parser->cursor==' ' || *parser->cursor=='\t') ++parser->cursor;
}

static void fail(expression_parser *parser,const char *message)
{
    if(!parser->error) {
        parser->error=message;
        parser->error_column=(unsigned int)(parser->cursor-parser->begin);
    }
}

static int digit_value(char ch)
{
    if(ch>='0' && ch<='9') return ch-'0';
    if(ch>='a' && ch<='f') return ch-'a'+10;
    if(ch>='A' && ch<='F') return ch-'A'+10;
    return -1;
}

static uint32_t parse_number(expression_parser *parser)
{
    uint32_t value=0,base=10;
    unsigned int digits=0;
    if(parser->cursor[0]=='0' && (parser->cursor[1]=='x' || parser->cursor[1]=='X')) {
        base=16; parser->cursor+=2;
    }
    for(;;) {
        int digit=digit_value(*parser->cursor);
        if(digit<0 || (uint32_t)digit>=base) break;
        if(value>(UINT32_MAX-(uint32_t)digit)/base) {
            fail(parser,"number exceeds 32 bits"); return 0;
        }
        value=value*base+(uint32_t)digit;
        ++digits; ++parser->cursor;
    }
    if(!digits) fail(parser,base==16?"expected hexadecimal digits after 0x":"expected a number or '('");
    return value;
}

static expression_operator peek_operator(const char *text)
{
    if(text[0]=='|' && text[1]=='|') return (expression_operator){OP_OR,2,1};
    if(text[0]=='&' && text[1]=='&') return (expression_operator){OP_AND,2,2};
    if(text[0]=='=' && text[1]=='=') return (expression_operator){OP_EQ,2,3};
    if(text[0]=='!' && text[1]=='=') return (expression_operator){OP_NE,2,3};
    if(text[0]=='<' && text[1]=='=') return (expression_operator){OP_LE,2,4};
    if(text[0]=='>' && text[1]=='=') return (expression_operator){OP_GE,2,4};
    switch(text[0]) {
    case '<': return (expression_operator){OP_LT,1,4};
    case '>': return (expression_operator){OP_GT,1,4};
    case '+': return (expression_operator){OP_ADD,1,5};
    case '-': return (expression_operator){OP_SUB,1,5};
    case '*': return (expression_operator){OP_MUL,1,6};
    case '/': return (expression_operator){OP_DIV,1,6};
    case '%': return (expression_operator){OP_REM,1,6};
    default: return (expression_operator){OP_NONE,0,0};
    }
}

/* 不把大于 INT_MAX 的 uint32_t 强制转成 signed，避免宿主差异。 */
static int signed_less(uint32_t left,uint32_t right)
{
    if((left^right)&EVAL_SIGN_BIT) return (left&EVAL_SIGN_BIT)!=0u;
    return left<right;
}

static uint32_t apply_operator(expression_parser *parser,operator_kind kind,
                               uint32_t left,uint32_t right)
{
    switch(kind) {
    case OP_OR: return left!=0u || right!=0u;
    case OP_AND: return left!=0u && right!=0u;
    case OP_EQ: return left==right;
    case OP_NE: return left!=right;
    case OP_LT: return (uint32_t)signed_less(left,right);
    case OP_LE: return (uint32_t)!signed_less(right,left);
    case OP_GT: return (uint32_t)signed_less(right,left);
    case OP_GE: return (uint32_t)!signed_less(left,right);
    case OP_ADD: return left+right;
    case OP_SUB: return left-right;
    case OP_MUL: return left*right;
    case OP_DIV:
    case OP_REM: {
        if(!right) {
            fail(parser,kind==OP_DIV?"division by zero":"remainder by zero"); return 0;
        }
        /* 对无符号幅值运算，再恢复符号，覆盖 INT_MIN/-1 而不引发 C 未定义行为。 */
        int negative_left=(left&EVAL_SIGN_BIT)!=0u;
        int negative_right=(right&EVAL_SIGN_BIT)!=0u;
        uint32_t magnitude_left=negative_left?0u-left:left;
        uint32_t magnitude_right=negative_right?0u-right:right;
        if(kind==OP_DIV) {
            uint32_t quotient=magnitude_left/magnitude_right;
            return negative_left!=negative_right?0u-quotient:quotient;
        }
        uint32_t remainder=magnitude_left%magnitude_right;
        return negative_left?0u-remainder:remainder;
    }
    default: return 0;
    }
}

static uint32_t parse_expression(expression_parser *parser,unsigned int minimum,
                                 int execute)
{
    uint32_t left=0;
    if(parser->error) return 0;
    if(parser->depth>=EVAL_MAX_DEPTH) {
        fail(parser,"expression nesting too deep"); return 0;
    }
    ++parser->depth;
    skip_space(parser);
    char prefix=*parser->cursor;
    if(prefix=='+' || prefix=='-' || prefix=='!') {
        ++parser->cursor;
        uint32_t operand=parse_expression(parser,7u,execute);
        if(execute) left=prefix=='-'?0u-operand:(prefix=='!'?(uint32_t)(operand==0u):operand);
    } else if(prefix=='(') {
        ++parser->cursor;
        left=parse_expression(parser,1u,execute);
        skip_space(parser);
        if(!parser->error) {
            if(*parser->cursor!=')') fail(parser,"missing ')'");
            else ++parser->cursor;
        }
    } else if(prefix>='0' && prefix<='9') {
        uint32_t number=parse_number(parser);
        if(execute) left=number;
    } else fail(parser,"expected a number or '('");

    while(!parser->error) {
        skip_space(parser);
        expression_operator op=peek_operator(parser->cursor);
        if(op.kind==OP_NONE || op.precedence<minimum) break;
        parser->cursor+=op.width;
        int execute_right=execute;
        if((op.kind==OP_AND && left==0u) || (op.kind==OP_OR && left!=0u))
            execute_right=0;
        uint32_t right=parse_expression(parser,op.precedence+1u,execute_right);
        if(execute && !parser->error) left=apply_operator(parser,op.kind,left,right);
    }
    --parser->depth;
    return left;
}

int eval_expression(const char *expression,eval_result_t *result)
{
    if(!result) return 0;
    const char *begin=expression?expression:"";
    expression_parser parser={ .begin=begin,.cursor=begin,.error=0,.error_column=0,.depth=0 };
    uint32_t value=parse_expression(&parser,1u,1);
    skip_space(&parser);
    if(!parser.error && *parser.cursor) {
        fail(&parser,*parser.cursor==')'?"unexpected ')'":"unexpected character or missing operator");
    }
    result->value=parser.error?0u:value;
    result->error=parser.error;
    result->error_column=parser.error_column;
    return parser.error==0;
}

/* 显示十进制和八位十六进制；错误只显示红字，不调用未知命令音效。 */
void eval_execute(const char *expression)
{
    eval_result_t result;
    if(!eval_expression(expression,&result)) {
        console_set_color(CONSOLE_RED);
        putstr("Error: "); putstr(result.error); putch('\n');
        console_set_color(CONSOLE_WHITE);
        return;
    }
    console_set_color(CONSOLE_WHITE);
    if(result.value&EVAL_SIGN_BIT) {
        putch('-'); print_uint32(0u-result.value);
    } else print_uint32(result.value);
    putstr("  (0x");
    for(int shift=28;shift>=0;shift-=4)
        putch("0123456789ABCDEF"[(result.value>>(unsigned int)shift)&15u]);
    putstr(")\n");
}
