#ifndef MYOS_MAZE_VIEW_H
#define MYOS_MAZE_VIEW_H

/* Included by maze.c so the renderer uses exactly the collision geometry. */
enum { VIEW_W = 240, VIEW_H = 160, WALL_Z = 15, WALL_MARGIN = 3,
       TRAY_Z = -9, SUBPIXEL = 256 };
typedef struct { int x, y, depth; } Vertex;
typedef struct { int16_t x, y, depth; uint8_t first, end; } ProjectedWall;
typedef struct { Vertex point; int radius; uint16_t color; bool sphere; } Marker;

static ProjectedWall projected[MAX_WALLS];
static uint16_t row_color[VIEW_W];
static int32_t row_depth[VIEW_W];
static Vertex wall_dx[2], wall_dy[2], wall_up;
static int scene_x0, scene_y0, scene_scale, span_first, span_end;
static Marker previous_markers[TRAIL_POINTS + 3];
static unsigned previous_count;

static Vertex add(Vertex a, Vertex b)
{
    return (Vertex){a.x + b.x, a.y + b.y, a.depth + b.depth};
}

static Vertex project_vector(int x, int y, int z)
{
    return (Vertex){(x - y) * scene_scale / 256,
                    ((x + y) * 9 - z * 24) * scene_scale / 4096,
                    (x + y) * 3 + z * 4};
}

static Vertex project(int x, int y, int z)
{
    Vertex p = project_vector(x - scene_x0, y - scene_y0, z);
    p.x += VIEW_W / 2;
    p.y += VIEW_H / 2 + 3;
    return p;
}

static void paint_interval(int x, int end, int depth, int step, uint16_t color)
{
    if (x < span_first) { depth += (span_first - x) * step; x = span_first; }
    end = low(end, span_end);
    for (; x < end; ++x, depth += step) {
        if (depth >= row_depth[x]) {
            row_depth[x] = depth;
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
        if (line < ymin || line >= ymax) continue;
        int t = (line - p.y) * SUBPIXEL / (q.y - p.y);
        xs[count] = p.x * SUBPIXEL + (q.x - p.x) * t;
        zs[count++] = p.depth * SUBPIXEL + (q.depth - p.depth) * t;
    }
    if (count != 2 || xs[0] == xs[1]) return;
    int l = xs[0] < xs[1] ? 0 : 1, r = l ^ 1;
    int x = (xs[l] + SUBPIXEL + SUBPIXEL / 2 - 1) / SUBPIXEL - 1;
    int end = (xs[r] + SUBPIXEL + SUBPIXEL / 2 - 1) / SUBPIXEL - 1;
    int step = (zs[r] - zs[l]) * SUBPIXEL / (xs[r] - xs[l]);
    paint_interval(x, end, zs[l] + step * (x * SUBPIXEL + SUBPIXEL / 2 - xs[l]) / SUBPIXEL,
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
    if (dy < -r || dy > r) return;
    for (int dx = -r; dx <= r; ++dx) {
        int d = dx * dx + dy * dy;
        if (d > r * r) continue;
        uint16_t color = marker->color;
        if (marker->sphere) {
            if (d > (r - 1) * (r - 1)) color = 0xa62;
            else if (dx + dy < -r / 2) color = 0xffc;
        }
        paint_interval(p.x + dx, p.x + dx + 1,
                       (p.depth + (marker->sphere ? r - d / r : 0)) * SUBPIXEL,
                       0, color);
    }
}

static void draw_scene(const Ball *ball, const Trail *trail, uint32_t now,
                       const Point *ghost, bool full)
{
    if (full) {
        previous_count = 0;
        scene_x0 = left + cols * cell_size / 2;
        scene_y0 = top + rows * cell_size / 2;
        scene_scale = 210 * 256 / ((cols + rows) * cell_size + 14);
        int thick = 2 * (HALF_WALL + WALL_MARGIN);
        wall_dx[0] = project_vector(cell_size + thick, 0, 0);
        wall_dx[1] = project_vector(thick, 0, 0);
        wall_dy[0] = project_vector(0, thick, 0);
        wall_dy[1] = project_vector(0, cell_size + thick, 0);
        wall_up = project_vector(0, 0, WALL_Z);
        for (unsigned i = 0; i < wall_count; ++i) {
            Box w = walls[i];
            unsigned axis = w.x1 - w.x0 < w.y1 - w.y0;
            Vertex base = project(w.x0 - WALL_MARGIN, w.y0 - WALL_MARGIN, 0);
            int y = base.y, uy = wall_dx[axis].y, vy = wall_dy[axis].y;
            int first = y + low(0, uy) + low(0, vy) + low(0, wall_up.y);
            int end = y + high(0, uy) + high(0, vy) + high(0, wall_up.y);
            projected[i] = (ProjectedWall){(int16_t)base.x, (int16_t)base.y,
                (int16_t)base.depth, (uint8_t)clamp(first, 0, VIEW_H),
                (uint8_t)clamp(end, 0, VIEW_H)};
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
            markers[n++] = (Marker){project(p.x, p.y, 2), 1, 0xcb3, false};
    }
    if (ghost) markers[n++] = (Marker){project(ghost->x, ghost->y, 8), 3, 0x3ed, false};
    int x = ball->x / UNIT, y = ball->y / UNIT;
    markers[n++] = (Marker){project(x + 2, y + 2, 1), 3, 0x012, false};
    markers[n++] = (Marker){project(x, y, 10), 4, 0xfd5, true};
    int origin_x = (screen_w - 2 * VIEW_W) / 2;
    int origin_y = (screen_h + 68 - 2 * VIEW_H) / 2;
    for (int line = 0; line < VIEW_H; ++line) {
        span_first = full ? 0 : VIEW_W;
        span_end = full ? VIEW_W : 0;
        if (!full) {
            for (unsigned i = 0; i < n + previous_count; ++i) {
                const Marker *p = i < n ? &markers[i] : &previous_markers[i-n];
                if (line < p->point.y-p->radius || line > p->point.y+p->radius) continue;
                span_first = low(span_first, p->point.x-p->radius);
                span_end = high(span_end, p->point.x+p->radius+1);
            }
            span_first = high(0, span_first);
            span_end = low(VIEW_W, span_end);
            if (span_first >= span_end) continue;
        }
        for (int j = span_first; j < span_end; ++j) {
            row_color[j] = 0;
            row_depth[j] = INT32_MIN;
        }
        paint_box(floor, floor_dx, floor_dy, floor_up, line, 0x012, 0x035, 0x024);
        paint_face(start, marker_dx, marker_dy, line, 0x37a);
        paint_face(exit, marker_dx, marker_dy, line, 0x395);
        for (unsigned i = 0; i < wall_count; ++i) {
            ProjectedWall w = projected[i];
            if (line < w.first || line >= w.end) continue;
            unsigned axis = walls[i].x1 - walls[i].x0 < walls[i].y1 - walls[i].y0;
            paint_box((Vertex){w.x, w.y, w.depth}, wall_dx[axis], wall_dy[axis],
                      wall_up, line, 0x6df, 0x079, 0x046);
        }
        for (unsigned i = 0; i < n; ++i) paint_marker(&markers[i], line);
        am_graphics_patch_row(origin_x + 2 * span_first, origin_y + 2 * line,
                              row_color + span_first, (unsigned)(span_end-span_first));
    }
    previous_count = n;
    for (unsigned i = 0; i < n; ++i) previous_markers[i] = markers[i];
}

#endif
