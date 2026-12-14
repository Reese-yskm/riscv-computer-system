#include "sys.h"
#include "nexysa7.h"
#include <am-graphics.h>

enum { MAX_ROWS = 13, MAX_COLS = 17, MAX_CELLS = MAX_ROWS * MAX_COLS,
       MAX_WALLS = 2 * MAX_CELLS + MAX_ROWS + MAX_COLS };
enum { NORTH = 1, EAST = 2, SOUTH = 4, WEST = 8, ALL_WALLS = 15, VISITED = 16 };
enum { UNIT = 256, RADIUS = 7, HALF_WALL = 2, STEP_US = 10000, FRAME_US = 33333 };
enum { BACK = 0x000000, LIGHT = 0xeeeeee, WALL = 0x88bbff,
       START = 0x225588, BALL = 0xffff66, GHOST = 0x44ddff, GHOST_RADIUS = 6 };
enum { TRAIL_POINTS = 8, TRAIL_US = 240000, IMPACT_US = 150000 };
enum { TRACE_US = 100000, TRACE_LIMIT = 300000000, TRACE_POINTS = TRACE_LIMIT / TRACE_US + 1 };
typedef enum { RUNNING, CLEARED, CRASHED } RoundResult;
typedef enum { LEAVE, RETRY, NEW_MAP, KEEP_PLAYING } RoundAction;

typedef struct { int x0, y0, x1, y1; } Box;
typedef struct { int x, y, vx, vy; } Ball;
typedef struct { int x, y; uint32_t time; } TrailPoint;
typedef struct { TrailPoint points[TRAIL_POINTS]; unsigned count; } Trail;
typedef struct { int16_t x, y; } Point;
typedef struct {
    Point points[TRACE_POINTS], finish;
    uint32_t time;
    unsigned count;
} Trace;
typedef struct {
    uint32_t seed;
    unsigned level;
    bool challenge;
    Trace *best, *attempt;
} Race;

static const struct { int cols, rows; const char *name; } levels[] = {
    {9, 7, "EASY"}, {13, 9, "NORMAL"}, {17, 13, "HARD"}
};
static const int dc[] = {0, 1, 0, -1}, dr[] = {-1, 0, 1, 0};
static const uint8_t direction[] = {NORTH, EAST, SOUTH, WEST};
static uint8_t edges[MAX_CELLS];
static Box walls[MAX_WALLS], start_mark;
static unsigned wall_count;
static int cols, rows, left, top, cell_size, screen_w, screen_h, exit_row;
static uint32_t pixels[800];
static Trace traces[2];

static volatile const uint32_t *const accel = (volatile const uint32_t *)0x0040000cu;
static volatile const uint32_t *const timer = (volatile const uint32_t *)TIMER_LOW_ADDR;

static int low(int a, int b) { return a < b ? a : b; }
static int high(int a, int b) { return a > b ? a : b; }
static int clamp(int value, int lower, int upper) { return high(lower, low(value, upper)); }

static uint32_t random_word(uint32_t *state)
{
    uint32_t word = *state;
    word ^= word << 13;
    word ^= word >> 17;
    word ^= word << 5;
    return *state = word;
}

/* Carve a connected maze with a randomized depth-first traversal. */
static void generate(uint32_t state)
{
    uint16_t stack[MAX_CELLS];

    int start = (rows - 1) * cols;
    unsigned depth = 1, farthest = 0;
    stack[0] = (uint16_t)start;

    for (int i = 0; i < rows * cols; ++i) edges[i] = ALL_WALLS;
    edges[start] |= VISITED;

    while (depth) {
        int i = stack[depth - 1], row = i / cols, col = i % cols;
        unsigned choices[4], count = 0;
        if (col == cols - 1 && depth > farthest) {
            farthest = depth;
            exit_row = row;
        }
        for (unsigned d = 0; d < 4; ++d) {
            int y = row + dr[d], x = col + dc[d];
            if (y >= 0 && y < rows && x >= 0 && x < cols && !(edges[y * cols + x] & VISITED))
                choices[count++] = d;
        }
        if (!count) {
            --depth;
            continue;
        }
        unsigned d = choices[random_word(&state) % count];
        int next = (row + dr[d]) * cols + col + dc[d];
        edges[i] &= (uint8_t)~direction[d];
        edges[next] &= (uint8_t)~direction[(d + 2u) % 4u];
        edges[next] |= VISITED;
        stack[depth++] = (uint16_t)next;
    }
    for (int i = 0; i < rows * cols; ++i) edges[i] &= ALL_WALLS;
    edges[exit_row * cols + cols - 1] &= (uint8_t)~EAST;
}

static void wall(int x0, int y0, int x1, int y1)
{
    walls[wall_count++] = (Box){x0 - HALF_WALL, y0 - HALF_WALL,
                               x1 + HALF_WALL, y1 + HALF_WALL};
}

static void layout(unsigned level, uint32_t map_seed)
{
    cols = levels[level].cols;
    rows = levels[level].rows;
    cell_size = low((screen_w - 40) / cols, (screen_h - 112) / rows);
    left = (screen_w - cols * cell_size) / 2;
    top = 72 + (screen_h - 100 - rows * cell_size) / 2;
    generate(map_seed);

    wall_count = 0;
    for (int row = 0; row < rows; ++row)
        for (int col = 0; col < cols; ++col) {
            uint8_t e = edges[row * cols + col];
            int x = left + col * cell_size, y = top + row * cell_size;
            if (e & NORTH) wall(x, y, x + cell_size, y);
            if (e & WEST) wall(x, y, x, y + cell_size);
            if (row == rows - 1 && (e & SOUTH))
                wall(x, y + cell_size, x + cell_size, y + cell_size);
            if (col == cols - 1 && (e & EAST))
                wall(x + cell_size, y, x + cell_size, y + cell_size);
        }
    int sy = top + (rows - 1) * cell_size;
    start_mark = (Box){left + 5, sy + 5, left + cell_size - 5, sy + cell_size - 5};
}

static Box intersection(Box a, Box b)
{
    return (Box){high(a.x0,b.x0), high(a.y0,b.y0), low(a.x1,b.x1), low(a.y1,b.y1)};
}

static void rect(Box b, uint32_t color)
{
    int width = b.x1 - b.x0;
    if (width <= 0 || b.y1 <= b.y0) return;
    for (int x = 0; x < width; ++x) pixels[x] = color;
    for (int y = b.y0; y < b.y1; ++y) {
        AM_GPU_FBDRAW_T line = {.x=b.x0, .y=y, .w=width, .h=1, .pixels=pixels};
        am_gpu_draw(&line);
    }
}

static void background(Box region)
{
    rect(region, BACK);
    rect(intersection(region, start_mark), START);
    for (unsigned i = 0; i < wall_count; ++i)
        rect(intersection(region, walls[i]), WALL);
}

static void draw_disc(int x, int y, int radius, uint32_t color)
{
    for (int dy = -radius; dy <= radius; ++dy) {
        int dx = radius;
        while (dx * dx + dy * dy > radius * radius) --dx;
        rect((Box){x-dx, y+dy, x+dx+1, y+dy+1}, color);
    }
}

static Box ball_bounds(int x, int y)
{
    return (Box){x-RADIUS, y-RADIUS, x+RADIUS+1, y+RADIUS+1};
}

static void trail_add(Trail *trail, int x, int y, uint32_t now)
{
    if (trail->count == TRAIL_POINTS) {
        for (unsigned i = 1; i < TRAIL_POINTS; ++i) trail->points[i-1] = trail->points[i];
        --trail->count;
    }
    trail->points[trail->count++] = (TrailPoint){x, y, now};
}

static void trail_expire(Trail *trail, uint32_t now)
{
    unsigned kept = 0;
    for (unsigned i = 0; i < trail->count; ++i)
        if (now - trail->points[i].time < TRAIL_US)
            trail->points[kept++] = trail->points[i];
    trail->count = kept;
}

static Box draw_trail(const Trail *trail, Box bounds, uint32_t now)
{
    static const uint32_t colors[] = {0xb89643, 0x927135, 0x674b24, 0x413119};
    for (unsigned i = 0; i < trail->count; ++i) {
        TrailPoint point = trail->points[i];
        unsigned age = (now - point.time) / (TRAIL_US / 4);
        draw_disc(point.x, point.y, 4 - (int)age, colors[age]);
        Box b = ball_bounds(point.x, point.y);
        bounds = (Box){low(bounds.x0,b.x0), low(bounds.y0,b.y0),
                      high(bounds.x1,b.x1), high(bounds.y1,b.y1)};
    }
    return bounds;
}

static bool blocked(int x, int y)
{
    const int radius = RADIUS * UNIT;
    for (unsigned i = 0; i < wall_count; ++i) {
        Box b = walls[i];
        int dx = x - clamp(x, b.x0 * UNIT, b.x1 * UNIT);
        int dy = y - clamp(y, b.y0 * UNIT, b.y1 * UNIT);
        if (dx > -radius && dx < radius && dy > -radius && dy < radius &&
            dx * dx + dy * dy < radius * radius) return true;
    }
    return false;
}

static int velocity(int v, int tilt)
{
    const int dead_zone = 45;
    if (tilt > dead_zone) tilt -= dead_zone;
    else if (tilt < -dead_zone) tilt += dead_zone;
    else tilt = 0;
    return clamp(v * 15 / 16 + tilt / 10, -3 * UNIT, 3 * UNIT);
}

static int rebound(int speed)
{
    return speed > -UNIT/4 && speed < UNIT/4 ? 0 : -speed * 3 / 5;
}

static unsigned move(Ball *b, int tx, int ty)
{
    b->vx = velocity(b->vx, tx);
    b->vy = velocity(b->vy, ty);
    unsigned impact = 0;
    /* Substeps prevent tunnelling and allow sliding on the unblocked axis. */
    int dx = b->vx, dy = b->vy;
    for (int steps = 4; steps; --steps) {
        int x = dx / steps, y = dy / steps;
        if (x && blocked(b->x + x, b->y)) {
            impact = (unsigned)high(b->vx, -b->vx);
            b->vx = rebound(b->vx);
            dx = 0;
        } else { b->x += x; dx -= x; }
        if (y && blocked(b->x, b->y + y)) {
            unsigned vertical = (unsigned)high(b->vy, -b->vy);
            if (vertical > impact) impact = vertical;
            b->vy = rebound(b->vy);
            dy = 0;
        } else { b->y += y; dy -= y; }
    }
    return impact;
}

static RoundResult round_result(const Ball *ball, unsigned impact, bool challenge)
{
    if (challenge && impact) return CRASHED;
    int opening = top + exit_row * cell_size;
    int margin = HALF_WALL + RADIUS;
    if (ball->x >= (left + cols * cell_size) * UNIT &&
        ball->y >= (opening + margin) * UNIT &&
        ball->y <= (opening + cell_size - margin) * UNIT) return CLEARED;
    return RUNNING;
}

static RoundAction round_action(char key, RoundResult result)
{
    if (key == '\x1b') return LEAVE;
    if (key == 'n' || key == 'N') return NEW_MAP;
    if (key == 'r' || key == 'R' || (key == '\n' && result != RUNNING)) return RETRY;
    return KEEP_PLAYING;
}

static Point ball_point(const Ball *ball)
{
    return (Point){(int16_t)(ball->x / UNIT), (int16_t)(ball->y / UNIT)};
}

static void record_point(Trace *trace, uint32_t elapsed, Point point)
{
    if (elapsed > TRACE_LIMIT) return;
    unsigned index = elapsed / TRACE_US;
    // A delayed frame can skip a sample deadline. Fill up to the current slot.
    while (trace->count <= index) trace->points[trace->count++] = point;
}

static bool save_best(Race *race, RoundResult result, uint32_t elapsed, Point finish)
{
    if (result != CLEARED || (race->best && elapsed >= race->best->time)) return false;
    Trace *previous = race->best;
    race->attempt->time = elapsed;
    race->attempt->finish = finish;
    race->best = race->attempt;
    race->attempt = previous ? previous : &traces[1];
    return true;
}

static Point replay_point(const Trace *trace, uint32_t elapsed)
{
    if (elapsed >= trace->time) return trace->finish;
    unsigned i = elapsed / TRACE_US;
    uint32_t begin = i * TRACE_US;
    Point a = trace->points[i];
    Point b = i + 1 < trace->count ? trace->points[i + 1] : trace->finish;
    uint32_t end = i + 1 < trace->count ? begin + TRACE_US : trace->time;
    int offset = (int)(elapsed - begin), duration = (int)(end - begin);
    Point p = {(int16_t)(a.x + (b.x - a.x) * offset / duration),
               (int16_t)(a.y + (b.y - a.y) * offset / duration)};
    // A straight segment between samples can cut a corner the real ball went around.
    return blocked(p.x * UNIT, p.y * UNIT) ? a : p;
}

static void impact_sound(unsigned impact, bool challenge, uint32_t now,
                         uint32_t *last_sound)
{
    if ((impact >= UNIT / 2 || (challenge && impact)) &&
        now - *last_sound >= IMPACT_US) {
        audio_maze_impact();
        *last_sound = now;
    }
}

static char input(void)
{
    char key = get_key();
    uint8_t byte;
    if (!key && console_uart_selected() && uart_try_get(&byte)) key = (char)byte;
    return key == '\r' ? '\n' : key;
}

static bool sample(uint32_t *last, int *x, int *y)
{
    uint32_t seq = accel[0];
    if (!seq || seq == *last) return false;
    uint32_t xy = accel[1];
    if (accel[0] != seq) return false;
    *last = seq;
    *x = (int16_t)xy;
    *y = (int16_t)(xy >> 16);
    return true;
}

static void text(int y, const char *message)
{
    am_graphics_text(24, y, message, LIGHT, BACK);
}

static void page(void)
{
    rect((Box){0, 0, screen_w, screen_h}, BACK);
    text(16, "TILT MAZE");
}

static bool calibrate(int *zero_x, int *zero_y, uint32_t *sequence)
{
    for (;;) {
        page();
        text(56, "KEEP THE BOARD FLAT");
        text(80, "ESC: BACK TO MYOS");
        if (!am_graphics_show()) return false;
        int sx = 0, sy = 0, count = 0;
        uint32_t begin = *timer;
        *sequence = accel[0];
        while (count < 24 && *timer - begin < 2000000u) {
            int x, y;
            if (input() == '\x1b') return false;
            if (sample(sequence, &x, &y)) { sx += x; sy += y; ++count; }
        }
        if (count == 24) {
            *zero_x = sx / 24;
            *zero_y = sy / 24;
            return true;
        }
        page();
        text(56, "NO ACCELEROMETER DATA");
        text(80, "ENTER: RETRY   ESC: BACK TO MYOS");
        if (!am_graphics_show()) return false;
        char key;
        do { key = input(); } while (key != '\n' && key != '\x1b');
        if (key == '\x1b') return false;
    }
}

static int choose_level(void)
{
    page();
    text(56, "SELECT DIFFICULTY");
    text(88, "1 EASY      2 NORMAL      3 HARD");
    text(120, "ESC: BACK TO MYOS");
    if (!am_graphics_is_ddr()) text(152, "BRAM MODE");
    if (!am_graphics_show()) return -1;
    for (;;) {
        char key = input();
        if (key >= '1' && key <= '3') return key - '1';
        if (key == '\x1b') return -1;
    }
}

static int choose_rules(void)
{
    page();
    text(56, "SELECT RULES");
    text(88, "1 NORMAL      2 NO HIT");
    text(120, "NO HIT: TOUCH A WALL AND LOSE");
    text(152, "ESC: BACK TO MYOS");
    if (!am_graphics_show()) return -1;
    for (;;) {
        char key = input();
        if (key == '1' || key == '2') return key - '1';
        if (key == '\x1b') return -1;
    }
}

static void clock_text(int x, int y, const char *name, uint32_t elapsed)
{
    char label[] = "    : 000.00 S";
    for (unsigned i = 0; i < 4; ++i) label[i] = name[i];
    unsigned centis = elapsed / 10000u;
    if (centis > 99999u) centis = 99999u;
    label[6] = (char)('0' + centis / 10000u);
    label[7] = (char)('0' + centis / 1000u % 10u);
    label[8] = (char)('0' + centis / 100u % 10u);
    label[10] = (char)('0' + centis / 10u % 10u);
    label[11] = (char)('0' + centis % 10u);
    am_graphics_text(x, y, label, LIGHT, BACK);
}

static void race_info(const Race *race)
{
    const char hex[] = "0123456789ABCDEF";
    char map[] = "MAP: 00000000";
    for (unsigned i = 0; i < 8; ++i) map[5 + i] = hex[(race->seed >> (28 - 4 * i)) & 15u];
    text(56, map);
    if (race->best) clock_text(168, 56, "BEST", race->best->time);
    else am_graphics_text(168, 56, "BEST: NO TIME", LIGHT, BACK);
}

static RoundAction play(Race *race, int zero_x, int zero_y, uint32_t sequence)
{
    layout(race->level, race->seed);
    page();
    am_graphics_text(128, 16, levels[race->level].name, LIGHT, BACK);
    am_graphics_text(200, 16, race->challenge ? "NO HIT" : "NORMAL RULES", LIGHT, BACK);
    text(40, "R: SAME MAP    N: NEW MAP    ESC: EXIT");
    race_info(race);
    const Trace *ghost = race->best && race->best->time <= TRACE_LIMIT ? race->best : NULL;
    if (ghost) am_graphics_text(320, 56, "CYAN: BEST GHOST", GHOST, BACK);
    background((Box){left-HALF_WALL, top-HALF_WALL,
                     left+cols*cell_size+HALF_WALL, top+rows*cell_size+HALF_WALL});

    int px = left + cell_size / 2, py = top + rows * cell_size - cell_size / 2;
    Ball ball = {px * UNIT, py * UNIT, 0, 0};
    Point old_ghost = ball_point(&ball);
    Trail trail;
    trail.count = 0;
    Box previous = ball_bounds(px, py);
    race->attempt->count = 0;
    record_point(race->attempt, 0, ball_point(&ball));
    draw_disc(px, py, RADIUS, BALL);
    clock_text(screen_w - 128, 16, "TIME", 0);
    if (!am_graphics_show()) return LEAVE;

    const uint32_t begin = *timer;
    uint32_t tick = begin, frame = begin, last_sample = begin;
    uint32_t last_sound = begin - IMPACT_US;
    int tx = 0, ty = 0;
    RoundResult result = RUNNING;
    while (am_graphics_ok()) {
        RoundAction action = round_action(input(), result);
        if (action != KEEP_PLAYING) return action;
        if (result != RUNNING) continue;

        int x, y;
        uint32_t now = *timer;
        if (sample(&sequence, &x, &y)) {
            tx = (3 * tx + clamp(zero_y - y, -2000, 2000)) / 4;
            ty = (3 * ty + clamp(x - zero_x, -2000, 2000)) / 4;
            last_sample = now;
        }
        if (now - last_sample > 200000u) tx = ty = 0;
        if (now - tick > 4u * STEP_US) tick = now - 4u * STEP_US;
        while (now - tick >= STEP_US) {
            unsigned impact = move(&ball, tx, ty);
            tick += STEP_US;
            record_point(race->attempt, tick - begin, ball_point(&ball));
            impact_sound(impact, race->challenge, now, &last_sound);
            result = round_result(&ball, impact, race->challenge);
            if (result != RUNNING) break;
        }

        if (result != RUNNING || now - frame >= FRAME_US) {
            uint32_t elapsed = (result == RUNNING ? now : tick) - begin;
            x = ball.x / UNIT;
            y = ball.y / UNIT;
            bool moved = x != px || y != py;
            Point ghost_pos = ghost ? replay_point(ghost, elapsed) : old_ghost;
            bool ghost_moved = ghost_pos.x != old_ghost.x || ghost_pos.y != old_ghost.y;
            if (moved || trail.count || ghost_moved) {
                background(previous);
                if (ghost) background(ball_bounds(old_ghost.x, old_ghost.y));
                if (moved) trail_add(&trail, px, py, frame);
                trail_expire(&trail, now);
                previous = draw_trail(&trail, ball_bounds(x, y), now);
                if (ghost) draw_disc(ghost_pos.x, ghost_pos.y, GHOST_RADIUS, GHOST);
                draw_disc(x, y, RADIUS, BALL);
                px = x; py = y;
                old_ghost = ghost_pos;
            }
            clock_text(screen_w - 128, 16, "TIME", elapsed);
            if (save_best(race, result, elapsed, ball_point(&ball))) {
                race_info(race);
                text(screen_h - 24, "NEW BEST   ENTER: RACE AGAIN   N: NEW MAP");
            } else if (result == CLEARED)
                text(screen_h - 24, "MAZE CLEARED   ENTER: RACE AGAIN   N: NEW MAP");
            else if (result == CRASHED)
                text(screen_h - 24, "WALL HIT   ENTER: RETRY   N: NEW MAP");
            if (!am_graphics_show()) return LEAVE;
            frame = now;
        }
    }
    return LEAVE;
}

void maze_run(void)
{
    console_app_save();
    am_platform_begin();
    if (am_graphics_prepare()) {
        AM_GPU_CONFIG_T cfg;
        am_gpu_config(&cfg);
        screen_w = cfg.width;
        screen_h = cfg.height;
        int zero_x = 0, zero_y = 0;
        uint32_t sequence = 0;
        uint32_t map_seed = 0;
        bool calibrated = false;
        for (;;) {

            int level = choose_level();
            if (level < 0) break;
            int rules = choose_rules();
            if (rules < 0) break;
            if (!calibrated && !calibrate(&zero_x, &zero_y, &sequence)) break;
            calibrated = true;
            uint32_t next_seed = *timer ^ map_seed;
            if (!next_seed || next_seed == map_seed) next_seed = map_seed + 1u;
            map_seed = next_seed ? next_seed : 1u;
            Race race = {map_seed, (unsigned)level, rules != 0, NULL, &traces[0]};
            RoundAction action;
            do { action = play(&race, zero_x, zero_y, sequence); } while (action == RETRY);
            if (action != NEW_MAP) break;
        }
    }
    bool stopped = am_platform_end();
    console_app_restore();
    if (!stopped) putstr("Graphics stop timeout; reset the board.\n");
}
