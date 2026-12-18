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
enum { PANEL = 0x0d2233, PANEL_EDGE = 0x2a687e, PANEL_MUTED = 0x9bc9dd };
enum { TRACE_US = 100000, TRACE_LIMIT = 300000000, TRACE_POINTS = TRACE_LIMIT / TRACE_US + 1 };
typedef enum { RUNNING, CLEARED, CRASHED } RoundResult;
typedef enum { LEAVE, RETRY, NEW_MAP, KEEP_PLAYING } RoundAction;

typedef struct { int x0, y0, x1, y1; } Box;
typedef struct { int x, y, vx, vy; } Ball;
typedef struct { int bounce, friction; bool practice; } Physics;
enum { DEFAULT_BOUNCE = 60, DEFAULT_FRICTION = 10, FRICTION_SCALE = 160 };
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
static uint32_t pixels[128];
static Trace traces[2];
static uint32_t menu_us, load_us, peak_draw_us;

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

static void rect(Box b, uint32_t color)
{
    int width = b.x1 - b.x0;
    if (width <= 0 || b.y1 <= b.y0) return;
    for (int x = 0; x < low(width, 128); ++x) pixels[x] = color;
    for (int y = b.y0; y < b.y1; ++y) {
        for (int x = b.x0; x < b.x1; x += 128) {
            AM_GPU_FBDRAW_T line = {.x=x, .y=y, .w=low(b.x1-x,128), .h=1, .pixels=pixels};
            am_gpu_draw(&line);
        }
    }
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

#include "maze_view.h"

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

static bool tune(Physics *physics, char key)
{
    int bounce = physics->bounce, friction = physics->friction;
    switch (key) {
        case 'q': case 'Q': bounce -= 10; break;
        case 'e': case 'E': bounce += 10; break;
        case 'a': case 'A': friction -= 2; break;
        case 'd': case 'D': friction += 2; break;
        case 'f': case 'F': bounce = DEFAULT_BOUNCE; friction = DEFAULT_FRICTION; break;
        default: return false;
    }
    bounce = clamp(bounce, 0, 100);
    friction = clamp(friction, 0, 40);
    if (bounce == physics->bounce && friction == physics->friction) return false;
    *physics = (Physics){bounce, friction, true};
    return true;
}

static int velocity(int v, int tilt, int friction)
{
    const int dead_zone = 45;
    if (tilt > dead_zone) tilt -= dead_zone;
    else if (tilt < -dead_zone) tilt += dead_zone;
    else tilt = 0;
    return clamp(v * (FRICTION_SCALE - friction) / FRICTION_SCALE + tilt / 10, -3 * UNIT, 3 * UNIT);
}

static int rebound(int speed, int bounce)
{
    /* Full restitution keeps even slow impacts elastic. */
    if (bounce == 100) return -speed;
    return speed > -UNIT/4 && speed < UNIT/4 ? 0 : -speed * bounce / 100;
}

static unsigned move(Ball *b, int tx, int ty, const Physics *physics)
{
    b->vx = velocity(b->vx, tx, physics->friction);
    b->vy = velocity(b->vy, ty, physics->friction);
    unsigned impact = 0;
    /* Substeps prevent tunnelling and allow sliding on the unblocked axis. */
    int dx = b->vx, dy = b->vy;
    for (int steps = 4; steps; --steps) {
        int x = dx / steps, y = dy / steps;
        if (x && blocked(b->x + x, b->y)) {
            impact = (unsigned)high(b->vx, -b->vx);
            b->vx = rebound(b->vx, physics->bounce);
            dx = 0;
        } else { b->x += x; dx -= x; }
        if (y && blocked(b->x, b->y + y)) {
            unsigned vertical = (unsigned)high(b->vy, -b->vy);
            if (vertical > impact) impact = vertical;
            b->vy = rebound(b->vy, physics->bounce);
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

static bool save_best(Race *race, RoundResult result, uint32_t elapsed, Point finish, bool practice)
{
    if (practice || result != CLEARED || (race->best && elapsed >= race->best->time)) return false;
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
    rect((Box){24, 56, 24 + 36 * 8, 168}, BACK);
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

static int choose_level(uint32_t started)
{
    page();
    text(56, "SELECT DIFFICULTY");
    text(88, "1 EASY      2 NORMAL      3 HARD");
    text(120, "ESC: BACK TO MYOS");
    if (!am_graphics_is_ddr()) text(152, "BRAM MODE");
    if (!am_graphics_show()) return -1;
    menu_us = *timer - started;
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
    am_graphics_text(x, y, label, name[0]=='T' ? BALL : LIGHT, PANEL);
}

static void card(int x,int y,int width,int height)
{
    rect((Box){x,y,x+width,y+height},PANEL_EDGE);
    rect((Box){x+1,y+1,x+width-1,y+height-1},PANEL);
}

static void panel_text(int x,int y,const char *s)
{
    am_graphics_text(x,y,s,LIGHT,PANEL);
}

static void race_info(const Race *race)
{
    const char hex[] = "0123456789ABCDEF";
    char map[] = "MAP: 00000000";
    for (unsigned i = 0; i < 8; ++i) map[5 + i] = hex[(race->seed >> (28 - 4 * i)) & 15u];
    panel_text(24,56,map);
    if (race->best) clock_text(168, 56, "BEST", race->best->time);
    else panel_text(168,56,"BEST: NO TIME");
}

static void tuning_info(const Physics *physics)
{
    char label[] = "Q E: BOUNCE 000 PCT   A D: FRICTION 00   F: RESET";
    label[12] = (char)('0' + physics->bounce / 100);
    label[13] = (char)('0' + physics->bounce / 10 % 10);
    label[14] = (char)('0' + physics->bounce % 10);
    label[36] = (char)('0' + physics->friction / 10);
    label[37] = (char)('0' + physics->friction % 10);
    panel_text(24,screen_h-24,label);
    if (physics->practice) am_graphics_text(304, 16, "PRACTICE", BALL, PANEL);
}

typedef struct {
    Race *race;
    Ball *ball;
    const Physics *physics;
    int zero_x, zero_y, tx, ty;
    uint32_t sequence, begin, tick, last_sample, last_sound;
    RoundResult result;
} Motion;

static void advance_motion(void *context)
{
    Motion *motion = context;
    if (motion->result != RUNNING) return;
    uint32_t now = *timer;
    int x,y;
    if (sample(&motion->sequence, &x, &y)) {
        int dx=clamp(motion->zero_y-y,-2000,2000);
        int dy=clamp(x-motion->zero_x,-2000,2000);
        if (motion->race->level==0) {
            motion->tx=(motion->tx+dx)/2;
            motion->ty=(motion->ty+dy)/2;
        } else {
            motion->tx=(3*motion->tx+dx)/4;
            motion->ty=(3*motion->ty+dy)/4;
        }
        motion->last_sample=now;
    }
    if (now-motion->last_sample>200000u) motion->tx=motion->ty=0;
    if (now-motion->tick>12u*STEP_US) motion->tick=now-12u*STEP_US;
    while (now-motion->tick>=STEP_US) {
        unsigned impact=move(motion->ball,motion->tx,motion->ty,motion->physics);
        motion->tick+=STEP_US;
        record_point(motion->race->attempt,motion->tick-motion->begin,ball_point(motion->ball));
        impact_sound(impact,motion->race->challenge,now,&motion->last_sound);
        motion->result=round_result(motion->ball,impact,motion->race->challenge);
        if (motion->result==CLEARED) audio_game_effect(SFX_WIN);
        if (motion->result!=RUNNING) break;
    }
}

static RoundAction play(Race *race, int zero_x, int zero_y, uint32_t sequence, uint32_t selected_at)
{
    Physics physics = {DEFAULT_BOUNCE, DEFAULT_FRICTION, false};
    layout(race->level, race->seed);
    rect((Box){24,56,312,168},BACK);
    card(16,8,380,71);
    card(screen_w-164,8,148,56);
    card(16,screen_h-30,398,29);
    card(screen_w-206,screen_h-30,190,29);
    panel_text(24,16,"TILT MAZE");
    am_graphics_text(128,16,levels[race->level].name,PANEL_MUTED,PANEL);
    am_graphics_text(200,16,race->challenge ? "NO HIT" : "NORMAL RULES",PANEL_MUTED,PANEL);
    panel_text(screen_w-198,screen_h-24,"V VIEW R/N ESC");
    race_info(race);
    const Trace *ghost = race->best && race->best->time <= TRACE_LIMIT ? race->best : NULL;
    if (ghost) am_graphics_text(24, 36, "CYAN: BEST GHOST", GHOST, PANEL);
    bool tilt_view = screen_w >= 800;
    int roll = 0, pitch = 0;
    scene_roll = scene_pitch = 0;
    pixel_scale = tilt_view ? 2 : 1;
    am_graphics_maze_scale(tilt_view);
    reset_scene_slots();
    panel_text(232,36,tilt_view ? "VIEW: TILT " : "VIEW: FIXED");

    int px = left + cell_size / 2, py = top + rows * cell_size - cell_size / 2;
    Ball ball = {px * UNIT, py * UNIT, 0, 0};
    Point old_ghost = ball_point(&ball);
    Trail trail;
    trail.count = 0;
    race->attempt->count = 0;
    record_point(race->attempt, 0, ball_point(&ball));
    draw_scene(&ball, &trail, 0, ghost ? &old_ghost : NULL, true);
    clock_text(screen_w - 156, 16, "TIME", 0);
    tuning_info(&physics);
    if (!am_graphics_show()) return LEAVE;

    const uint32_t begin = *timer;
    load_us = begin - selected_at;
    clock_text(screen_w - 156, 40, "LOAD", load_us);
    uint32_t frame = begin;
    Motion motion = {.race=race,.ball=&ball,.physics=&physics,.zero_x=zero_x,.zero_y=zero_y,
                     .sequence=sequence,.begin=begin,.tick=begin,.last_sample=begin,
                     .last_sound=begin-IMPACT_US,.result=RUNNING};
    bool tuning_changed = false;
    RoundResult result = RUNNING;
    while (am_graphics_ok()) {
        char key = input();
        RoundAction action = round_action(key, result);
        if (action != KEEP_PLAYING) return action;
        if (result != RUNNING) continue;
        if (tune(&physics, key)) tuning_changed = true;
        if ((key == 'v' || key == 'V') && screen_w >= 800) {
            tilt_view = !tilt_view;
            panel_text(232,36,tilt_view ? "VIEW: TILT " : "VIEW: FIXED");
        }

        advance_motion(&motion);
        uint32_t now = *timer;
        uint32_t interval = race->level==0 && tilt_view ? 16667u : FRAME_US;
        result = motion.result;
        if (result != RUNNING || now - frame >= interval) {
            uint32_t elapsed = (result == RUNNING ? now : motion.tick) - begin;
            int x,y;
            x = ball.x / UNIT;
            y = ball.y / UNIT;
            bool moved = x != px || y != py;
            Point ghost_pos = ghost ? replay_point(ghost, elapsed) : old_ghost;
            if (moved) trail_add(&trail, px, py, frame);
            trail_expire(&trail, now);
            uint32_t draw_started = *timer;
            roll = camera_follow(roll, tilt_view ? motion.tx : 0);
            pitch = camera_follow(pitch, tilt_view ? motion.ty : 0);
            int next_roll = tilt_view ? camera_angle(roll) : 0;
            int next_pitch = tilt_view ? camera_angle(pitch) : 0;
            int next_scale = tilt_view ? 2 : 1;
            bool switch_view = next_scale != pixel_scale;
            bool redraw = switch_view || next_roll != scene_roll || next_pitch != scene_pitch;
            if (switch_view) {
                am_graphics_maze_scale(tilt_view);
                reset_scene_slots();
            }
            scene_roll = next_roll;
            scene_pitch = next_pitch;
            pixel_scale = next_scale;
            scene_slice = advance_motion;
            scene_slice_context = &motion;
            draw_scene(&ball, &trail, now, ghost ? &ghost_pos : NULL, redraw);
            scene_slice = NULL;
            scene_slice_context = NULL;
            result = motion.result;
            if (result != RUNNING) elapsed = motion.tick - begin;
            uint32_t draw_us = *timer - draw_started;
            if (draw_us > peak_draw_us) peak_draw_us = draw_us;
            px = x; py = y;
            clock_text(screen_w - 156, 16, "TIME", elapsed);
            if (tuning_changed) {
                tuning_info(&physics);
                tuning_changed = false;
            }
            if (result != RUNNING)
                rect((Box){18, screen_h - 27, 412, screen_h - 3}, PANEL);
            if (save_best(race, result, elapsed, ball_point(&ball), physics.practice)) {
                race_info(race);
                panel_text(24,screen_h - 24, "NEW BEST   ENTER: RACE AGAIN");
            } else if (result != RUNNING) {
                if (result == CLEARED && physics.practice)
                    panel_text(24,screen_h - 24, "PRACTICE CLEARED   ENTER: AGAIN");
                else if (result == CLEARED)
                    panel_text(24,screen_h - 24, "MAZE CLEARED   ENTER: RACE AGAIN");
                else
                    panel_text(24,screen_h - 24, "WALL HIT   ENTER: RETRY");
            }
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
    uint32_t entered = *timer;
    menu_us = load_us = peak_draw_us = 0;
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
            int level = choose_level(entered);
            if (level < 0) break;
            int rules = choose_rules();
            if (rules < 0) break;
            if (!calibrated && !calibrate(&zero_x, &zero_y, &sequence)) break;
            calibrated = true;
            uint32_t selected = *timer;
            uint32_t next_seed = selected ^ map_seed;
            if (!next_seed || next_seed == map_seed) next_seed = map_seed + 1u;
            map_seed = next_seed ? next_seed : 1u;
            Race race = {map_seed, (unsigned)level, rules != 0, NULL, &traces[0]};
            RoundAction action = play(&race, zero_x, zero_y, sequence, selected);
            while (action == RETRY) action = play(&race, zero_x, zero_y, sequence, *timer);
            if (action != NEW_MAP) break;
            entered = *timer;
            if (!am_graphics_prepare()) break;
        }
    }
    audio_game_effect(SFX_STOP);
    bool stopped = am_platform_end();
    console_app_restore();
    putstr("Maze us: menu "); print_uint32(menu_us);
    putstr("  map "); print_uint32(load_us);
    putstr("  peak draw "); print_uint32(peak_draw_us); putch('\n');
    if (!stopped) putstr("Graphics stop timeout; reset the board.\n");
}
