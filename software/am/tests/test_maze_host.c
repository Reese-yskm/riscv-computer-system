#include <assert.h>
#include <stdio.h>
#include <string.h>

/* Exercise the game's internal rules without mapping board MMIO on the host. */
#include "../../maze.c"

static unsigned sounds;
static char hud[32];
void audio_maze_impact(void) { ++sounds; }
void am_graphics_text(int x, int y, const char *value, uint32_t fg, uint32_t bg)
{
    (void)x; (void)y; (void)fg; (void)bg;
    assert(strlen(value) < sizeof(hud));
    strcpy(hud, value);
}

static void check_generated_layouts(void)
{
    for (unsigned level = 0; level < 3; ++level) {
        for (uint32_t fixture = 1; fixture <= 100; ++fixture) {
            layout(level, fixture);
            int queue[MAX_CELLS], count = 1, links = 0;
            bool visited[MAX_CELLS] = {false};
            queue[0] = (rows - 1) * cols;
            visited[queue[0]] = true;
            for (int i = 0; i < count; ++i) {
                int index = queue[i], row = index / cols, col = index % cols;
                int px = left + col * cell_size + cell_size / 2;
                int py = top + row * cell_size + cell_size / 2;
                assert(!blocked(px * UNIT, py * UNIT));
                for (unsigned d = 0; d < 4; ++d) {
                    if (edges[index] & direction[d]) continue;
                    assert(!blocked((px + dc[d] * (cell_size / 2)) * UNIT,
                                    (py + dr[d] * (cell_size / 2)) * UNIT));
                    int y = row + dr[d], x = col + dc[d];
                    if (y < 0 || y >= rows || x < 0 || x >= cols) {
                        assert(row == exit_row && col == cols - 1 && d == 1);
                        continue;
                    }
                    int next = y * cols + x;
                    assert(!(edges[next] & direction[(d + 2u) % 4u]));
                    ++links;
                    if (!visited[next]) {
                        visited[next] = true;
                        queue[count++] = next;
                    }
                }
            }
            assert(count == rows * cols && links == 2 * (count - 1));
        }
    }
}

static void check_race(void)
{
    uint8_t original[MAX_CELLS];
    layout(1, 12345);
    memcpy(original, edges, sizeof(original));
    int opening = exit_row;
    layout(1, 67890);
    assert(memcmp(original, edges, (size_t)(cols * rows)) != 0);
    layout(1, 12345);
    assert(memcmp(original, edges, (size_t)(cols * rows)) == 0 && opening == exit_row);

    Race race = {12345, 1, false, NULL, &traces[0]};
    int sx = left + cell_size / 2, sy = top + rows * cell_size - cell_size / 2;
    Point start = {(int16_t)sx, (int16_t)sy};
    Point next = {(int16_t)(sx + 6), (int16_t)sy};
    Point finish = {(int16_t)(sx + 10), (int16_t)sy};
    race.attempt->count = 0;
    record_point(race.attempt, 0, start);
    record_point(race.attempt, TRACE_US - 1, next);
    assert(race.attempt->count == 1);
    record_point(race.attempt, TRACE_US, next);
    assert(!save_best(&race, CRASHED, TRACE_US, next) && !race.best);
    assert(save_best(&race, CLEARED, TRACE_US + TRACE_US / 2, finish));
    assert(race.best == &traces[0] && race.attempt == &traces[1]);
    assert(replay_point(race.best, 0).x == sx);
    assert(replay_point(race.best, TRACE_US / 2).x == sx + 3);
    assert(replay_point(race.best, TRACE_US + TRACE_US / 4).x == sx + 8);
    assert(replay_point(race.best, 2 * TRACE_US).x == finish.x);

    race.attempt->count = 0;
    record_point(race.attempt, 0, start);
    record_point(race.attempt, TRACE_LIMIT + 1u, next);
    assert(race.attempt->count == 1);
    record_point(race.attempt, TRACE_LIMIT, next);
    assert(race.attempt->count == TRACE_POINTS);
    assert(!save_best(&race, CLEARED, 2 * TRACE_US, finish));
    assert(!save_best(&race, CLEARED, race.best->time, finish));
    assert(race.best == &traces[0] && race.best->count == 2);
    race.attempt->count = 0;
    record_point(race.attempt, 0, start);
    assert(save_best(&race, CLEARED, TRACE_US / 2, next));
    assert(race.best == &traces[1] && race.attempt == &traces[0]);
    assert(replay_point(race.best, TRACE_US / 4).x == sx + 3);

    assert(round_action('r', RUNNING) == RETRY);
    assert(round_action('\n', CRASHED) == RETRY && round_action('\n', CLEARED) == RETRY);
    assert(round_action('\n', RUNNING) == KEEP_PLAYING);
    assert(round_action('N', RUNNING) == NEW_MAP && round_action('n', CLEARED) == NEW_MAP);
    assert(round_action('\x1b', RUNNING) == LEAVE);
}

int main(void)
{
    screen_w = 800;
    screen_h = 600;
    check_generated_layouts();
    screen_w = 640;
    screen_h = 480;
    check_generated_layouts();

    Ball ball = {(left + HALF_WALL + RADIUS) * UNIT,
                 (top + rows * cell_size - cell_size / 2) * UNIT, -UNIT, UNIT};
    int old_y = ball.y;
    assert(!blocked(ball.x, ball.y));
    unsigned impact = move(&ball, 0, 0);
    assert(impact > 0 && ball.vx > 0 && ball.vy > 0 && ball.y > old_y);
    assert(!blocked(ball.x, ball.y));
    for (int step = 0; step < 40; ++step) {
        (void)move(&ball, -2000, 2000);
        assert(!blocked(ball.x, ball.y));
    }
    assert(round_result(&ball, impact, true) == CRASHED);
    assert(round_result(&ball, impact, false) == RUNNING);
    assert(rebound(UNIT / 8) == 0 && rebound(UNIT) < 0);

    ball.x = (left + cols * cell_size) * UNIT;
    ball.y = (top + exit_row * cell_size + cell_size / 2) * UNIT;
    assert(round_result(&ball, 0, false) == CLEARED);
    assert(round_result(&ball, 0, true) == CLEARED);
    assert(round_result(&ball, impact, true) == CRASHED);
    ball.y = (top + exit_row * cell_size) * UNIT;
    assert(round_result(&ball, 0, false) == RUNNING);

    Trail trail = {0};
    uint32_t time = UINT32_MAX - 1000u;
    for (unsigned i = 0; i < TRAIL_POINTS + 2u; ++i)
        trail_add(&trail, (int)i, 100, time + i * FRAME_US);
    assert(trail.count == TRAIL_POINTS && trail.points[0].x == 2);
    trail_expire(&trail, time + 9u * FRAME_US);
    assert(trail.count != 0);
    trail_expire(&trail, time + 9u * FRAME_US + TRAIL_US);
    assert(trail.count == 0);

    uint32_t last = time - IMPACT_US;
    impact_sound(1, false, time, &last);
    assert(sounds == 0);
    impact_sound(UNIT, false, time, &last);
    impact_sound(UNIT, false, time + STEP_US, &last);
    assert(sounds == 1);
    impact_sound(1, true, time + IMPACT_US, &last);
    assert(sounds == 2);

    clock_text(0, 0, "TIME", 0);
    assert(strcmp(hud, "TIME: 000.00 S") == 0);
    clock_text(0, 0, "TIME", 12345678u);
    assert(strcmp(hud, "TIME: 012.34 S") == 0);
    clock_text(0, 0, "TIME", UINT32_MAX);
    assert(strcmp(hud, "TIME: 999.99 S") == 0);
    check_race();
    puts("Maze host tests: 600 maps, physics, audio, seed replay, ranking and ghost PASS");
    return 0;
}
