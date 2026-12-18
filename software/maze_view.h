#ifndef MYOS_MAZE_VIEW_H
#define MYOS_MAZE_VIEW_H

/* Included by maze.c so the renderer uses exactly the collision geometry. */
enum { VIEW_W = 640, VIEW_H = 360, WALL_Z = 14,
       TRAY_Z = -9, SUBPIXEL = 256, GEOM = 16 };
typedef struct { int x, y, depth; } Vertex;
typedef struct { int16_t x, y, depth; } ProjectedWall;
typedef struct { Vertex point; int radius; uint16_t color; bool sphere; } Marker;

static ProjectedWall projected[MAX_WALLS];
static uint16_t row_color[VIEW_W];
static int16_t row_depth[VIEW_W];
static Vertex wall_dx[2], wall_dy[2], wall_up;
static int scene_x0, scene_y0, scene_scale, span_first, span_end, view_w, view_h;
typedef struct {
    Marker markers[TRAIL_POINTS + 3];
    unsigned count;
    int roll, pitch;
    bool ready;
} SceneSlot;

static SceneSlot scene_slots[3];
static void (*scene_slice)(void *);
static void *scene_slice_context;

static void reset_scene_slots(void)
{
    for (unsigned i=0; i<3; ++i) scene_slots[i].ready=false;
}
static int scene_roll, scene_pitch, pixel_scale;

static int camera_follow(int angle, int tilt)
{
    int target = clamp(tilt / 16, -32, 32) * 16;
    int delta = target - angle;
    return angle + (delta > 0 ? (delta + 3) / 4 : (delta - 3) / 4);
}

static int camera_angle(int angle)
{
    /* Signed Q8 slope, rounded in steps of 4 to avoid tiny redraws. */
    return angle < 0 ? -camera_angle(-angle) : ((angle + 32) / 64) * 4;
}

static Vertex add(Vertex a, Vertex b)
{
    return (Vertex){a.x + b.x, a.y + b.y, a.depth + b.depth};
}

static Vertex project_vector(int x, int y, int z)
{
    if (scene_roll || scene_pitch) {
        /* Small-angle rotation in board coordinates. Positive input lowers
           the surface in the direction that the same input rolls the ball. */
        int xx = x * 256 + scene_roll * z;
        int yy = y * 256 + scene_pitch * z;
        int zz = z * 256 - scene_roll * x - scene_pitch * y;
        return (Vertex){(xx - yy) * scene_scale / 4096,
                        ((xx + yy) * 8 - zz * 24) * scene_scale / 65536,
                        ((xx + yy) * 3 + zz * 2) / 256};
    }
    return (Vertex){(x - y) * scene_scale / 16,
                    ((x + y) * 8 - z * 24) * scene_scale / 256,
                    (x + y) * 3 + z * 2};
}

static Vertex project(int x, int y, int z)
{
    Vertex p = project_vector(x - scene_x0, y - scene_y0, z);
    p.x += view_w * GEOM / 2;
    p.y += (view_h / 2 + 3) * GEOM;
    return p;
}

static void paint_interval(int x, int end, int depth, int step, uint16_t color)
{
    if (x < span_first) { depth += (span_first - x) * step; x = span_first; }
    end = low(end, span_end);
    for (; x < end; ++x, depth += step) {
        int z=depth/SUBPIXEL;
        if (z >= row_depth[x]) {
            row_depth[x] = (int16_t)z;
            row_color[x] = color;
        }
    }
}

/* Orthographic depth is affine on each face. Two edge intersections
   give both its covered interval and the depth gradient for that line. */
static void paint_face(Vertex a, Vertex u, Vertex v, int line, uint16_t color)
{
    Vertex b = add(a, u), c = add(b, v), d = add(a, v);
    Vertex edge[5] = {a, b, c, d, a};
    int xs[2], zs[2], count = 0;
    for (int i = 0; i < 4 && count < 2; ++i) {
        Vertex p = edge[i], q = edge[i + 1];
        int ymin = low(p.y, q.y), ymax = high(p.y, q.y);
        int sample=line * GEOM + GEOM/2;
        if (sample < ymin || sample >= ymax) continue;
        int t = (sample - p.y) * SUBPIXEL / (q.y - p.y);
        xs[count] = p.x * GEOM + (q.x - p.x) * t / GEOM;
        zs[count++] = p.depth * SUBPIXEL + (q.depth - p.depth) * t;
    }
    if (count != 2 || xs[0] == xs[1]) return;
    int l = xs[0] < xs[1] ? 0 : 1, r = l ^ 1;
    int x = (xs[l] + SUBPIXEL + SUBPIXEL / 2 - 1) / SUBPIXEL - 1;
    int end = (xs[r] + SUBPIXEL + SUBPIXEL / 2 - 1) / SUBPIXEL - 1;
    if (end <= x) return;
    int delta=zs[r]-zs[l], width=xs[r]-xs[l];
    int step=delta*SUBPIXEL/width;
    paint_interval(x, end, zs[l] + delta * (x * SUBPIXEL + SUBPIXEL / 2 - xs[l]) / width,
                   step, color);
}

static void paint_box(Vertex base, Vertex u, Vertex v, Vertex up, int line,
                      uint16_t lid, uint16_t east, uint16_t south)
{
    paint_face(add(base, up), u, v, line, lid);
    paint_face(add(base, u), v, up, line, east);
    paint_face(add(base, v), u, up, line, south);
}

static void paint_marker(const Marker *marker, int line)
{
    Vertex p = marker->point;
    int dy = line - p.y, r = marker->radius;
    if (marker->color == 0x012) dy *= 2;
    if (dy < -r || dy > r) return;
    for (int dx = -r; dx <= r; ++dx) {
        int d = dx * dx + dy * dy;
        if (d > r * r) continue;
        uint16_t color = marker->color;
        if (marker->sphere) {
            if (d > (r - 1) * (r - 1) || dx + dy > r) color = 0xa62;
            else if (dx + dy < -r / 2) color = 0xffc;
        }
        paint_interval(p.x + dx, p.x + dx + 1,
                       (p.depth + (marker->sphere ? 32 * (r*r-d) / (r*r) : 0)) * SUBPIXEL,
                       0, color);
    }
}

static Vertex project_marker(int x,int y,int z)
{
    Vertex p=project(x,y,z);
    p.x=(p.x+GEOM/2)/GEOM;
    p.y=(p.y+GEOM/2)/GEOM;
    return p;
}

static void draw_scene(const Ball *ball, const Trail *trail, uint32_t now,
                       const Point *ghost, bool full)
{
    if (!pixel_scale) pixel_scale = 1;
    SceneSlot *slot = &scene_slots[pixel_scale == 2 ? am_graphics_scene_slot() : 0u];
    bool replace = full || !slot->ready ||
                   slot->roll != scene_roll || slot->pitch != scene_pitch;
    if (full || !slot->ready) {
        scene_x0 = left + cols * cell_size / 2;
        scene_y0 = top + rows * cell_size / 2;
        view_w=(screen_w>=800 ? VIEW_W : 560) / pixel_scale;
        view_h=(screen_h>=600 ? VIEW_H : 304) / pixel_scale;
        scene_scale = (view_w-(pixel_scale == 2 ? 24 : 28)) * 256 / ((cols + rows) * cell_size + 14);
        if (pixel_scale == 2) {
            /* Keep one zoom for all angles. Budget vertical room for both
               maximum slopes, the tray and the top of the walls. */
            int extent = 2816 * ((cols + rows) * cell_size + 24)
                       + 6656 * (WALL_Z - TRAY_Z);
            scene_scale = low(scene_scale, (view_h - 16) * 1048576 / extent);
        }
        int thick = 2 * HALF_WALL;
        wall_dx[0] = project_vector(cell_size + thick, 0, 0);
        wall_dx[1] = project_vector(thick, 0, 0);
        wall_dy[0] = project_vector(0, thick, 0);
        wall_dy[1] = project_vector(0, cell_size + thick, 0);
        wall_up = project_vector(0, 0, WALL_Z);
        for (unsigned i = 0; i < wall_count; ++i) {
            Box w = walls[i];
            Vertex base = project(w.x0, w.y0, 0);
            projected[i] = (ProjectedWall){(int16_t)base.x, (int16_t)base.y, (int16_t)base.depth};
        }
    }
    Vertex floor = project(left - 6, top - 6, TRAY_Z);
    Vertex floor_dx = project_vector(cols * cell_size + 12, 0, 0);
    Vertex floor_dy = project_vector(0, rows * cell_size + 12, 0);
    Vertex floor_up = project_vector(0, 0, -TRAY_Z);
    Vertex marker_dx = project_vector(cell_size - 10, 0, 0);
    Vertex marker_dy = project_vector(0, cell_size - 10, 0);
    Vertex start = project(start_mark.x0, start_mark.y0, 1);
    Vertex exit = project(left + (cols - 1) * cell_size + 5, top + exit_row * cell_size + 5, 1);
    Marker markers[TRAIL_POINTS + 3];
    unsigned n = 0;
    for (unsigned i = 0; i < trail->count; ++i) {
        TrailPoint p = trail->points[i];
        if (now - p.time < TRAIL_US)
            markers[n++] = (Marker){project_marker(p.x, p.y, 1), 2/pixel_scale, 0xcb3, false};
    }
    if (ghost) markers[n++] = (Marker){project_marker(ghost->x, ghost->y, RADIUS), 4/pixel_scale, 0x3ed, false};
    int x = ball->x / UNIT, y = ball->y / UNIT;
    int radius=high(5/pixel_scale,RADIUS*scene_scale/181);
    markers[n++] = (Marker){project_marker(x + 1, y + 1, 1), radius-1, 0x012, false};
    markers[n++] = (Marker){project_marker(x, y, RADIUS), radius, 0xfd5, true};
    int origin_x = (screen_w - view_w * pixel_scale) / 2;
    int origin_y = (screen_h + 68 - view_h * pixel_scale) / 2;
    if (pixel_scale == 2) origin_y &= ~1;
    int wall_first[2], wall_end[2];
    for (unsigned axis = 0; axis < 2; ++axis) {
        int u = wall_dx[axis].y, v = wall_dy[axis].y, z = wall_up.y;
        wall_first[axis] = low(0,u) + low(0,v) + low(0,z);
        wall_end[axis] = high(0,u) + high(0,v) + high(0,z);
    }
    uint16_t band_walls[MAX_WALLS];
    unsigned band_count = 0;
    int band = -1;
    for (int line = 0; line < view_h; ++line) {
        if (!(line&3) && scene_slice) scene_slice(scene_slice_context);
        span_first = replace ? 0 : view_w;
        span_end = replace ? view_w : 0;
        if (!replace) {
            for (unsigned i = 0; i < n + slot->count; ++i) {
                const Marker *p = i < n ? &markers[i] : &slot->markers[i-n];
                if (line < p->point.y-p->radius || line > p->point.y+p->radius) continue;
                span_first = low(span_first, p->point.x-p->radius);
                span_end = high(span_end, p->point.x+p->radius+1);
            }
            span_first = high(0, span_first);
            span_end = low(view_w, span_end);
            if (span_first >= span_end) continue;
        }
        for (int j = span_first; j < span_end; ++j) {
            row_color[j] = 0;
            row_depth[j] = INT16_MIN;
        }
        paint_box(floor, floor_dx, floor_dy, floor_up, line, 0x134, 0x035, 0x024);
        paint_face(start, marker_dx, marker_dy, line, 0x37a);
        paint_face(exit, marker_dx, marker_dy, line, 0x395);
        /* Reuse the wall candidates for eight rows. Keep map order so
           adjacent faces with equal depth have deterministic ownership. */
        if (line / 8 != band) {
            band = line / 8;
            band_count = 0;
            int first = band * 8 * GEOM + GEOM/2;
            int last = first + 7 * GEOM;
            for (unsigned i = 0; i < wall_count; ++i) {
                unsigned axis = walls[i].x1 - walls[i].x0 < walls[i].y1 - walls[i].y0;
                int y = projected[i].y;
                if (last >= y + wall_first[axis] && first < y + wall_end[axis])
                    band_walls[band_count++] = (uint16_t)(2*i + axis);
            }
        }
        for (unsigned candidate = 0; candidate < band_count; ++candidate) {
            unsigned entry = band_walls[candidate], axis = entry & 1u;
            ProjectedWall w = projected[entry / 2u];
            int sample=line*GEOM+GEOM/2;
            if (sample < w.y+wall_first[axis] || sample >= w.y+wall_end[axis]) continue;
            paint_box((Vertex){w.x, w.y, w.depth}, wall_dx[axis], wall_dy[axis],
                      wall_up, line, 0x6df, 0x079, 0x046);
        }
        for (unsigned i = 0; i < n; ++i) paint_marker(&markers[i], line);
        if (pixel_scale == 2)
            am_graphics_scene_row(origin_x + 2*span_first, origin_y + 2*line,
                                  row_color + span_first, (unsigned)(span_end-span_first));
        else
            am_graphics_native_span(origin_x + span_first, origin_y + line,
                                    row_color + span_first, (unsigned)(span_end-span_first));
    }
    slot->ready = true;
    slot->roll = scene_roll;
    slot->pitch = scene_pitch;
    slot->count = n;
    for (unsigned i = 0; i < n; ++i) slot->markers[i] = markers[i];
}

#endif
