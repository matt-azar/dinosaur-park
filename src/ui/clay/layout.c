#define CLAY_DISABLE_SIMD
#define CLAY_IMPLEMENTATION
#include "clay.h"
#include <stddef.h>

_Static_assert(sizeof(Clay_BoundingBox) == 16 && _Alignof(Clay_BoundingBox) == 4, "Rect layout");
_Static_assert(offsetof(Clay_BoundingBox, x) == 0 && offsetof(Clay_BoundingBox, y) == 4 &&
               offsetof(Clay_BoundingBox, width) == 8 && offsetof(Clay_BoundingBox, height) == 12, "Rect fields");
_Static_assert(CLAY_ALIGN_X_LEFT == 0 && CLAY_ALIGN_Y_TOP == 0 &&
               CLAY_ALIGN_X_RIGHT == 1 && CLAY_ALIGN_Y_BOTTOM == 1 &&
               CLAY_ALIGN_X_CENTER == 2 && CLAY_ALIGN_Y_CENTER == 2, "Align values");

// One arena for the interface thread. Each group has its own local IDs,
// so a change of screen cannot retain pointers to Zig stack storage.
static _Alignas(64) unsigned char arena[1024 * 1024];
static Clay_Context *context;
static bool failed;
static void report(Clay_ErrorData error) { (void)error; failed = true; }

int dp_clay_flow(const Clay_BoundingBox *parent, int vertical, int ax, int ay,
                 uint16_t gap, int count, const float *sizes, float cross,
                 Clay_BoundingBox *out) {
    if (count < 1 || count > 256) return 0;
    Clay_Dimensions dim = {parent->width, parent->height};
    failed = false;
    if (!context) {
        Clay_SetMaxElementCount(288);
        Clay_SetMaxMeasureTextCacheWordCount(512);
        if (Clay_MinMemorySize() > sizeof(arena)) return 0;
        context = Clay_Initialize(Clay_CreateArenaWithCapacityAndMemory(sizeof(arena), arena),
                                 dim, (Clay_ErrorHandler){.errorHandlerFunction = report});
        if (!context || failed) return 0;
        Clay_SetCullingEnabled(false);
    }
    Clay_SetLayoutDimensions(dim);
    Clay_BeginLayout();
    CLAY(CLAY_ID("Panel"), {.layout = {
        .sizing = {CLAY_SIZING_FIXED(dim.width), CLAY_SIZING_FIXED(dim.height)},
        .layoutDirection = vertical ? CLAY_TOP_TO_BOTTOM : CLAY_LEFT_TO_RIGHT,
        .childGap = gap,
        .childAlignment = {.x = ax, .y = ay}
    }}) {
        for (int i = 0; i < count; i++) {
            Clay_SizingAxis main = sizes[i] > 0 ? CLAY_SIZING_FIXED(sizes[i]) : CLAY_SIZING_GROW(-sizes[i]);
            Clay_SizingAxis side = cross >= 0 ? CLAY_SIZING_FIXED(cross) : CLAY_SIZING_GROW(0);
            CLAY(CLAY_IDI("Child", i), {.layout = {
                .sizing = {vertical ? side : main, vertical ? main : side}
            }}) {}
        }
    }
    Clay_EndLayout(0);
    if (failed) return 0;
    for (int i = 0; i < count; i++) {
        Clay_ElementData el = Clay_GetElementData(CLAY_IDI("Child", i));
        if (!el.found) return 0;
        out[i] = el.boundingBox;
        out[i].x += parent->x;
        out[i].y += parent->y;
    }
    return 1;
}
