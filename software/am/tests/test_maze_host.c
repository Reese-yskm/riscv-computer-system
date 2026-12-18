#include <assert.h>
#include <stdio.h>
#include <string.h>

/* Exercise the game's internal rules without mapping board MMIO on the host. */
#include "../../maze.c"

static unsigned sounds;
static unsigned drawn_pixels;
static char hud[64];
static unsigned scene_rows, scene_walls, scene_ball, scene_ink_at_edge, scene_pixels;
static uint32_t scene_hash;
static uint16_t image[VIEW_H][VIEW_W], partial[VIEW_H][VIEW_W];
void am_graphics_native_span(int x,int y,const uint16_t *pixels,unsigned count)
{
    int width = view_w * pixel_scale, height = view_h * pixel_scale;
    int origin_y = (screen_h+68-height)/2;
    if (pixel_scale == 2) origin_y &= ~1;
    assert(count <= (unsigned)width && x >= 0 && x + (int)count <= screen_w);
    assert(y >= 72 && y < screen_h - 24);
    int line = y - origin_y;
    int col = x - (screen_w-width)/2;
    assert(line>=0 && line<height && col>=0 && col+(int)count<=width);
    memcpy(&image[line][col],pixels,count*sizeof(*pixels));
    scene_pixels+=count;
    for(unsigned i=0;i<count;++i) {
        assert(pixels[i]<=0xfffu);
        scene_hash=(scene_hash^pixels[i])*16777619u;
        if(pixels[i]==0x6df) ++scene_walls;
        if(pixels[i]==0xfd5 || pixels[i]==0xffc) ++scene_ball;
        if(count==(unsigned)width && pixels[i] && (!i || i+1==count || !line || line+1==height))
            ++scene_ink_at_edge;
    }
    ++scene_rows;
}
void am_graphics_maze_scale(bool enable) { (void)enable; }
static unsigned target_slot;
unsigned am_graphics_scene_slot(void) { return target_slot; }
void am_graphics_scene_row(int x,int y,const uint16_t *pixels,unsigned count)
{
    uint16_t expanded[VIEW_W];
    assert(pixel_scale==2 && 2u*count<=VIEW_W && !(x&1));
    for (unsigned i=0; i<count; ++i) expanded[2*i]=expanded[2*i+1]=pixels[i];
    am_graphics_native_span(x,y,expanded,2u*count);
    am_graphics_native_span(x,y+1,expanded,2u*count);
}
void audio_maze_impact(void) { ++sounds; }
void am_gpu_draw(const AM_GPU_FBDRAW_T *draw)
{
    drawn_pixels += (unsigned)(draw->w * draw->h);
}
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
    assert(!save_best(&race, CRASHED, TRACE_US, next, false) && !race.best);
    assert(save_best(&race, CLEARED, TRACE_US + TRACE_US / 2, finish, false));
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
    assert(!save_best(&race, CLEARED, 2 * TRACE_US, finish, false));
    assert(!save_best(&race, CLEARED, race.best->time, finish, false));
    assert(!save_best(&race, CLEARED, TRACE_US / 2, finish, true));
    assert(race.best == &traces[0] && race.best->count == 2);
    race.attempt->count = 0;
    record_point(race.attempt, 0, start);
    assert(save_best(&race, CLEARED, TRACE_US / 2, next, false));
    assert(race.best == &traces[1] && race.attempt == &traces[0]);
    assert(replay_point(race.best, TRACE_US / 4).x == sx + 3);

    assert(round_action('r', RUNNING) == RETRY);
    assert(round_action('\n', CRASHED) == RETRY && round_action('\n', CLEARED) == RETRY);
    assert(round_action('\n', RUNNING) == KEEP_PLAYING);
    assert(round_action('N', RUNNING) == NEW_MAP && round_action('n', CLEARED) == NEW_MAP);
    assert(round_action('\x1b', RUNNING) == LEAVE);
}

static void check_scene(void)
{
    Ball ball={(left+cell_size/2)*UNIT,(top+rows*cell_size-cell_size/2)*UNIT,0,0};
    Trail trail={0};
    scene_rows=scene_walls=scene_ball=scene_ink_at_edge=0;scene_hash=2166136261u;
    draw_scene(&ball,&trail,0,NULL,true);
    assert(scene_rows==(unsigned)view_h && scene_walls>100 && scene_ball>0);
    assert(scene_ink_at_edge==0);
    scene_rows=scene_pixels=0;
    ball.x+=2*UNIT;
    draw_scene(&ball,&trail,0,NULL,false);
    assert(scene_rows<=28 && scene_pixels<800);
    memcpy(partial,image,sizeof(image));
    draw_scene(&ball,&trail,0,NULL,true);
    assert(memcmp(partial,image,sizeof(image))==0);
    span_first=0;
    span_end=12;
    for(int i=0;i<12;++i) { row_color[i]=0x134; row_depth[i]=100; }
    Marker sphere={(Vertex){6,10,20},5,0xfd5,true};
    paint_marker(&sphere,10);
    assert(row_color[6]==0x134);
    sphere.point.depth=102;
    paint_marker(&sphere,10);
    assert(row_color[6]==0xfd5);
}

static void check_tilt_scene(void)
{
    screen_w=800;
    screen_h=600;
    layout(2,47);
    Ball ball={(left+cell_size/2)*UNIT,(top+rows*cell_size-cell_size/2)*UNIT,0,0};
    Trail trail={0};
    pixel_scale=2;
    scene_roll=scene_pitch=0;
    draw_scene(&ball,&trail,0,NULL,true);
    memcpy(partial,image,sizeof(image));

    int roll=0;
    for (int i=0;i<40;++i) roll=camera_follow(roll,2000);
    assert(camera_angle(roll)==32);
    for (int i=0;i<40;++i) roll=camera_follow(roll,0);
    assert(roll==0 && camera_angle(roll)==0);
    assert(camera_angle(camera_follow(0,-2000))<0);

    for (int x=-32;x<=32;x+=64) {
        for (int y=-32;y<=32;y+=64) {
            scene_roll=x;
            scene_pitch=y;
            scene_ink_at_edge=scene_walls=scene_ball=0;
            draw_scene(&ball,&trail,0,NULL,true);
            assert(memcmp(partial,image,sizeof(image))!=0);
            assert(view_w==320 && view_h==180 && scene_ink_at_edge==0);
            assert(scene_walls>100 && scene_ball>0);
        }
    }
    ball.x+=2*UNIT;
    scene_pixels=0;
    draw_scene(&ball,&trail,0,NULL,false);
    assert(scene_pixels<2000);
    memcpy(partial,image,sizeof(image));
    draw_scene(&ball,&trail,0,NULL,true);
    assert(memcmp(partial,image,sizeof(image))==0);

    target_slot=1;
    memset(image,0,sizeof(image));
    scene_pixels=0;
    draw_scene(&ball,&trail,0,NULL,false);
    assert(scene_pixels==640u*360u && memcmp(partial,image,sizeof(image))==0);

    target_slot=0;
    ball.x+=UNIT;
    scene_pixels=0;
    draw_scene(&ball,&trail,0,NULL,false);
    assert(scene_pixels<2000);
    memcpy(partial,image,sizeof(image));
    draw_scene(&ball,&trail,0,NULL,true);
    assert(memcmp(partial,image,sizeof(image))==0);

    reset_scene_slots();
    pixel_scale=1;
    scene_roll=scene_pitch=0;
    draw_scene(&ball,&trail,0,NULL,true);
    assert(view_w==640 && view_h==360);
}

int main(void)
{
    screen_w = 800;
    screen_h = 600;
    page();
    assert(drawn_pixels == 36u * 8u * 112u);
    check_generated_layouts();
    screen_w = 640;
    screen_h = 480;
    check_generated_layouts();

    Ball ball = {(left + HALF_WALL + RADIUS) * UNIT,
                 (top + rows * cell_size - cell_size / 2) * UNIT, -UNIT, UNIT};
    int old_y = ball.y;
    assert(!blocked(ball.x, ball.y));
    Physics physics = {DEFAULT_BOUNCE, DEFAULT_FRICTION, false};
    tuning_info(&physics);
    assert(strcmp(hud, "Q E: BOUNCE 060 PCT   A D: FRICTION 10   F: RESET") == 0);
    assert(!tune(&physics, 'F') && !physics.practice);
    assert(tune(&physics, 'E') && physics.bounce == 70 && physics.practice);
    assert(tune(&physics, 'a') && physics.friction == 8);
    assert(tune(&physics, 'D') && physics.friction == 10);
    assert(tune(&physics, 'f') && physics.bounce == DEFAULT_BOUNCE && physics.practice);
    for (int i = 0; i < 20; ++i) (void)tune(&physics, 'q');
    assert(physics.bounce == 0 && !tune(&physics, 'q'));
    for (int i = 0; i < 30; ++i) (void)tune(&physics, 'd');
    assert(physics.friction == 40 && !tune(&physics, 'd'));
    assert(velocity(UNIT, 0, 0) == UNIT);
    assert(velocity(UNIT, 0, DEFAULT_FRICTION) == 15 * UNIT / 16);
    assert(velocity(UNIT, 0, 40) < velocity(UNIT, 0, DEFAULT_FRICTION));
    assert(rebound(UNIT, 0) == 0 && rebound(UNIT, 100) == -UNIT);
    assert(rebound(UNIT / 8, 100) == -UNIT / 8);
    assert(rebound(-UNIT / 8, 100) == UNIT / 8);
    assert(rebound(UNIT, DEFAULT_BOUNCE) == -UNIT * 3 / 5);
    assert(tune(&physics, 'F'));
    unsigned impact = move(&ball, 0, 0, &physics);
    assert(impact > 0 && ball.vx > 0 && ball.vy > 0 && ball.y > old_y);
    assert(!blocked(ball.x, ball.y));
    for (int step = 0; step < 40; ++step) {
        (void)move(&ball, -2000, 2000, &physics);
        assert(!blocked(ball.x, ball.y));
    }
    assert(round_result(&ball, impact, true) == CRASHED);
    assert(round_result(&ball, impact, false) == RUNNING);
    assert(rebound(UNIT / 8, DEFAULT_BOUNCE) == 0 && rebound(UNIT, DEFAULT_BOUNCE) < 0);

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
    for(unsigned mode=0;mode<2;++mode) {
        screen_w=mode ? 640 : 800;
        screen_h=mode ? 480 : 600;
        for(unsigned level=0;level<3;++level) {
            layout(level, 12345);
            check_scene();
    check_tilt_scene();
        }
    }
    puts("Maze host tests: 600 maps, physics, audio, replay, ghost and 3D raster PASS");
    return 0;
}
