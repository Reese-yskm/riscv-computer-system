#include "sys.h"
#include "ddr_video.h"

enum { ROWS = 9, COLS = 13, CELL = 48, LEFT = 88, TOP = 84 };
enum { WALL = 0x358, FLOOR = 0x124, START = 0x157, EXIT = 0x3a4, BALL = 0xff7 };
static const char map[ROWS][COLS + 1] = {
    "#############",
    "#...#......E#",
    "#.#.#.#####.#",
    "#.#.....#...#",
    "#.#####.#.#.#",
    "#.....#...#.#",
    "#.###.###.#.#",
    "#S........#.#",
    "#############",
};

static volatile uint32_t *const video = (volatile uint32_t *)DDR_VIDEO_BASE;
static volatile uint32_t *const accel = (volatile uint32_t *)0x0040000cu;
static volatile uint32_t *const frame = (volatile uint32_t *)DDR_VIDEO_DEFAULT_FB;
static volatile const uint32_t *const timer =
    (volatile const uint32_t *)TIMER_LOW_ADDR;

static void rect(int x, int y, int width, int height, uint32_t color)
{
    uint32_t pair = color | (color << 16);
    for (int row = y; row < y + height; row++)
        for (int word = x / 2; word < (x + width) / 2; word++)
            frame[row * 512 + word] = pair;
}

static void cell(int row, int col)
{
    char type = map[row][col];
    uint32_t color = type == '#' ? WALL :
        type == 'E' ? EXIT : type == 'S' ? START : FLOOR;
    int x = LEFT + col * CELL, y = TOP + row * CELL;
    rect(x, y, CELL, CELL, 0x012);
    rect(x + 2, y + 2, CELL - 4, CELL - 4, color);
}

static void ball(int row, int col)
{
    int cx = LEFT + col * CELL + CELL / 2;
    int cy = TOP + row * CELL + CELL / 2;
    volatile uint16_t *pixels = (volatile uint16_t *)frame;
    for (int dy = -13; dy <= 13; dy++)
        for (int dx = -13; dx <= 13; dx++)
            if (dx * dx + dy * dy <= 169)
                pixels[(cy + dy) * 1024 + cx + dx] = BALL;
}

static void draw_board(void)
{
    rect(0, 0, 800, 600, 0x012);
    for (int row = 0; row < ROWS; row++)
        for (int col = 0; col < COLS; col++)
            cell(row, col);
}

static void victory(void)
{
    static const uint16_t win[5] = {
        0x575, 0x527, 0x527, 0x727, 0x575
    };
    rect(LEFT, 32, COLS * CELL, 40, EXIT);
    for (int y = 0; y < 5; y++)
        for (int x = 0; x < 11; x++)
            if (win[y] & (1u << (10 - x)))
                rect(378 + 4 * x, 42 + 4 * y, 4, 4, 0xfff);
}

static char input(void)
{
    char key = get_key();
    uint8_t byte;
    if (!key && console_uart_selected() && uart_try_get(&byte))
        key = (char)byte;
    return key == '\r' ? '\n' : key;
}

static int sample(uint32_t *last, int *x, int *y)
{
    uint32_t seq = accel[0];
    if (!seq || seq == *last) return 0;
    uint32_t xy = accel[1];
    if (accel[0] != seq) return 0;
    *last = seq;
    *x = (int16_t)xy;
    *y = (int16_t)(xy >> 16);
    return 1;
}

void maze_run(void)
{
    uint32_t begin = *timer;
    while ((video[5] & 3u) != 1u) {
        if (input() == '\x1b') return;
        if (*timer - begin >= 2000000u) {
            putstr("Maze: DDR video unavailable.\n");
            return;
        }
    }

    putstr("Maze: hold the board flat. Esc exits; Enter restarts after winning.\n");
    uint32_t seq = accel[0];
    int sx = 0, sy = 0;
    begin = *timer;
    for (int count = 0; count < 24;) {
        int x, y;
        if (input() == '\x1b') return;
        if (*timer - begin >= 2000000u) {
            putstr("Maze: accelerometer unavailable.\n");
            return;
        }
        if (sample(&seq, &x, &y)) {
            sx += x;
            sy += y;
            count++;
        }
    }
    const int zero_x = sx / 24, zero_y = sy / 24;

    int row = ROWS - 2, col = 1, won = 0;
    int horizontal = 0, vertical = 0;
    uint32_t last_move = *timer - 150000u;
    uint32_t saved_base = video[4], saved_slot = video[10];
    draw_board();
    ball(row, col);
    video[4] = DDR_VIDEO_DEFAULT_FB;
    video[10] = 0;
    video[0] = 1;

    for (;;) {
        char key = input();
        if (key == '\x1b') break;
        if (won) {
            if (key == '\n') {
                row = ROWS - 2;
                col = 1;
                won = horizontal = vertical = 0;
                draw_board();
                ball(row, col);
            }
            continue;
        }
        int x, y;
        if (!sample(&seq, &x, &y)) continue;
        horizontal = (3 * horizontal + zero_y - y) / 4;
        vertical = (3 * vertical + x - zero_x) / 4;
        int ax = horizontal < 0 ? -horizontal : horizontal;
        int ay = vertical < 0 ? -vertical : vertical;
        uint32_t now = *timer;
        if ((ax < 110 && ay < 110) || now - last_move < 150000u) continue;
        last_move = now;

        int next_row = row, next_col = col;
        if (ax >= ay) next_col += horizontal > 0 ? 1 : -1;
        else next_row += vertical > 0 ? 1 : -1;
        if (next_row < 0 || next_row >= ROWS || next_col < 0 ||
            next_col >= COLS || map[next_row][next_col] == '#') continue;
        cell(row, col);
        row = next_row;
        col = next_col;
        ball(row, col);
        if (map[row][col] == 'E') {
            won = 1;
            victory();
            putstr("Maze cleared! Enter restarts; Esc exits.\n");
        }
    }
    while (video[5] & 2u) {}
    video[0] = 0;
    while (video[5] & 6u) {}
    video[4] = saved_base;
    video[10] = saved_slot;
}
