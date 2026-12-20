// Tracy's allocator for the Godot host library (build.zig, -Dtracy=true).
//
// Tracy's own allocator (rpmalloc) keeps its thread heap in an initial-exec
// thread-local. That marks the whole library STATIC_TLS, and Godot's dlopen
// then fails with "cannot allocate memory in static TLS block" because the
// game's 256 KB of thread-locals must fit the small static reserve. The C
// allocator has no such variable.
//
// Tracy's objects are aligned to cache lines (the profiler itself to 32
// bytes or more), which rpmalloc guaranteed and malloc does not, so every
// block is 64-byte aligned.
#pragma once
#include <malloc.h>
#include <stdlib.h>
#include <string.h>

#define TRACY_HAS_CUSTOM_ALLOCATOR

namespace tracy {
static inline void PlatformAllocatorInit() {}
static inline void PlatformAllocatorThreadInit() {}
static inline void PlatformAllocatorThreadFinalize() {}
static inline void PlatformAllocatorFinalize() {}
static inline void* PlatformMalloc(size_t size) {
    void* p = nullptr;
    return posix_memalign(&p, 64, size ? size : 1) == 0 ? p : nullptr;
}
static inline void PlatformFree(void* ptr) { free(ptr); }
static inline void* PlatformRealloc(void* ptr, size_t size) {
    if (!ptr) return PlatformMalloc(size);
    void* p = PlatformMalloc(size);
    if (!p) return nullptr;
    const size_t old = malloc_usable_size(ptr);
    memcpy(p, ptr, old < size ? old : size);
    free(ptr);
    return p;
}
}
