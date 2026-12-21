// Linux benchmark-only SDL3 interposer. No changes to the game or its settings.
#define _GNU_SOURCE
#include <SDL3/SDL.h>
#include <dlfcn.h>
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "presentation-time.h"

#define RESOLVE(fn) static typeof(&fn) real; if (!real) real = dlsym(RTLD_NEXT, #fn)
typedef uint64_t ns;
static ns now(clockid_t id) {
    struct timespec t;
    clock_gettime(id, &t);
    return (ns)t.tv_sec * 1000000000 + t.tv_nsec;
}
static ns mono(void) { return now(CLOCK_MONOTONIC); }

// The viewer records and submits on one thread. The benchmark drains at load,
// then once after each warmup and measured pass. See presentation/benchmark.zig.
static FILE *out;
static SDL_GPUDevice *gpu;
static SDL_GPUCommandBuffer *drawing;
static unsigned phase, serial, pending;
static SDL_GPUFence *fences[16];
static ns period, deadline, last_cpu, acquired;
static int offset_ms = -1;
static bool monotonic;
static ns reference, refresh_ns;
static struct {
    ns slot, image, map, waits, bytes, texels, creates;
    unsigned before, after, aux, copies, allocs, maps;
} frame;

static struct wp_presentation *presentation;
static struct wl_surface *surface;

static void clock_id(void *data, struct wp_presentation *p, uint32_t id) {
    monotonic = id == CLOCK_MONOTONIC;
    fprintf(out, "clock %u\n", id);
}
static const struct wp_presentation_listener clock_listener = {clock_id};

static void global(void *data, struct wl_registry *reg, uint32_t name, const char *iface, uint32_t version) {
    if (!presentation && !strcmp(iface, "wp_presentation")) {
        presentation = wl_registry_bind(reg, name, &wp_presentation_interface, 1);
        wp_presentation_add_listener(presentation, &clock_listener, NULL);
    }
}
static void removed(void *data, struct wl_registry *reg, uint32_t name) {}
static const struct wl_registry_listener globals = {global, removed};

static void sync_output(void *data, struct wp_presentation_feedback *f, struct wl_output *output) {}
static void presented(void *data, struct wp_presentation_feedback *f, uint32_t hi, uint32_t lo,
                      uint32_t nsec, uint32_t refresh, uint32_t seq_hi, uint32_t seq_lo, uint32_t flags) {
    ns stamp = (((ns)hi << 32) | lo) * 1000000000 + nsec;
    if (monotonic && refresh >= 16000000 && refresh <= 17000000) {
        reference = stamp;
        refresh_ns = refresh;
    }
    fprintf(out, "present %" PRIuPTR " %" PRIu64 " %u %" PRIu64 " %u\n", (uintptr_t)data,
            stamp, refresh, ((ns)seq_hi << 32) | seq_lo, flags);
    wp_presentation_feedback_destroy(f);
}
static void discarded(void *data, struct wp_presentation_feedback *f) {
    fprintf(out, "discard %" PRIuPTR "\n", (uintptr_t)data);
    wp_presentation_feedback_destroy(f);
}
static const struct wp_presentation_feedback_listener feedback = {sync_output, presented, discarded};

SDL_Window *SDL_CreateWindow(const char *title, int w, int h, SDL_WindowFlags flags) {
    RESOLVE(SDL_CreateWindow);
    // Keep the physical pixel count constant under tiling and fractional scaling.
    return real(title, w, h, flags & ~(SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIGH_PIXEL_DENSITY));
}

bool SDL_SetGPUSwapchainParameters(SDL_GPUDevice *device, SDL_Window *window,
                                 SDL_GPUSwapchainComposition composition, SDL_GPUPresentMode mode) {
    RESOLVE(SDL_SetGPUSwapchainParameters);
    if (getenv("PACE_VSYNC")) mode = SDL_GPU_PRESENTMODE_VSYNC;
    if (!real(device, window, composition, mode)) return false;
    if (getenv("PACE_DEPTH") && !SDL_SetGPUAllowedFramesInFlight(device, atoi(getenv("PACE_DEPTH"))))
        return false;
    if (getenv("PACE_CONTROL")) return true;
    gpu = device;
    period = getenv("PACE_30") ? 1000000000 / 30 : 0;
    if (getenv("PACE_PHASE")) offset_ms = atoi(getenv("PACE_PHASE"));
    const char *path = getenv("PACE_TRACE");
    if (!path) { fputs("Missing PACE_TRACE\n", stderr); exit(1); }
    out = fopen(path, "wx");
    if (!out) { perror("PACE_TRACE"); exit(1); }
    setvbuf(out, NULL, _IOFBF, 65536);
    fprintf(out, "mode %s %s %s %d\n", SDL_GetCurrentVideoDriver(),
            mode == SDL_GPU_PRESENTMODE_IMMEDIATE ? "immediate" :
            mode == SDL_GPU_PRESENTMODE_MAILBOX ? "mailbox" : "vsync",
            getenv("PACE_DEPTH") ?: "2", period ? 30 : 0);
    if (offset_ms >= 0) fprintf(out, "offset %d\n", offset_ms);
    SDL_PropertiesID props = SDL_GetWindowProperties(window);
    struct wl_display *display = SDL_GetPointerProperty(props, SDL_PROP_WINDOW_WAYLAND_DISPLAY_POINTER, NULL);
    surface = SDL_GetPointerProperty(props, SDL_PROP_WINDOW_WAYLAND_SURFACE_POINTER, NULL);
    if (display && surface) {
        struct wl_registry *reg = wl_display_get_registry(display);
        wl_registry_add_listener(reg, &globals, NULL);
        wl_display_roundtrip(display); // Only during setup. SDL pumps events during play.
        wl_registry_destroy(reg);
    }
    fprintf(out, "fields id phase start end cpu before after at_submit slot image encode sleep submit "
                 "aux copies bytes texels allocs creates maps map waits\n");
    return true;
}

// Sample unfinished previous swapchain submissions without waiting for a fence.
static unsigned sample(void) {
    for (unsigned i = 0; i < pending;) {
        if (SDL_QueryGPUFence(gpu, fences[i])) {
            SDL_ReleaseGPUFence(gpu, fences[i]);
            fences[i] = fences[--pending];
        } else i++;
    }
    return pending;
}

bool SDL_WaitAndAcquireGPUSwapchainTexture(SDL_GPUCommandBuffer *cmd, SDL_Window *window,
                                          SDL_GPUTexture **texture, Uint32 *w, Uint32 *h) {
    RESOLVE(SDL_WaitAndAcquireGPUSwapchainTexture);
    if (!out) return real(cmd, window, texture, w, h);
    frame.before = sample();
    ns begin = mono();
    // Split off SDL's in-flight limit. The normal combined call checks it again.
    if (!SDL_WaitForGPUSwapchain(gpu, window)) return false;
    ns split = mono();
    bool ok = real(cmd, window, texture, w, h);
    acquired = mono();
    frame.slot = split - begin;
    frame.image = acquired - split;
    frame.after = sample();
    if (ok && *texture) drawing = cmd;
    return ok;
}

bool SDL_SubmitGPUCommandBuffer(SDL_GPUCommandBuffer *cmd) {
    RESOLVE(SDL_SubmitGPUCommandBuffer);
    if (!out || cmd != drawing) {
        if (out) frame.aux++;
        return real(cmd);
    }
    drawing = NULL;
    ns ready = mono();
    // At a fixed 60 Hz, try submitting at a repeatable offset after vblank.
    // Re-anchor to the latest feedback so a small period error cannot accumulate.
    bool locked = offset_ms >= 0 && reference;
    if (locked) {
        ns base = reference + offset_ms * 1000000;
        ns target = deadline ? deadline : ready;
        ns steps = target > base ? (target - base + refresh_ns / 2) / refresh_ns : 0;
        deadline = base + steps * refresh_ns;
        if (ready > deadline + refresh_ns / 2) deadline = ready;
    }
    if (ready < deadline) {
        struct timespec ts = {deadline / 1000000000, deadline % 1000000000};
        while (clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &ts, NULL) == EINTR) {}
    }
    ns awake = mono();
    // Missed targets reset the clock. Do not queue a burst to recover.
    if (offset_ms >= 0 && !locked && phase >= 2) {
        fputs("No monotonic 60 Hz Wayland feedback\n", stderr);
        exit(1);
    }
    if (locked) deadline += 2 * refresh_ns;
    else deadline = period ? awake + period : 0;
    unsigned queued = sample();
    if (queued == sizeof(fences) / sizeof(*fences)) { fputs("Fence overflow\n", stderr); exit(1); }
    serial++;
    if (presentation) {
        struct wp_presentation_feedback *f = wp_presentation_feedback(presentation, surface);
        wp_presentation_feedback_add_listener(f, &feedback, (void *)(uintptr_t)serial);
    }
    ns start = mono();
    SDL_GPUFence *fence = SDL_SubmitGPUCommandBufferAndAcquireFence(cmd);
    ns end = mono(), cpu = now(CLOCK_THREAD_CPUTIME_ID);
    if (!fence) return false;
    fences[pending++] = fence;
    fprintf(out, "frame %u %u %" PRIu64 " %" PRIu64 " %" PRIu64 " %u %u %u "
                 "%" PRIu64 " %" PRIu64 " %" PRIu64 " %" PRIu64 " %" PRIu64 " "
                 "%u %u %" PRIu64 " %" PRIu64 " %u %" PRIu64 " %u %" PRIu64 " %" PRIu64 "\n",
            serial, phase, start, end, cpu - last_cpu, frame.before, frame.after, queued,
            frame.slot, frame.image, ready - acquired, awake - ready, end - start,
            frame.aux, frame.copies, frame.bytes, frame.texels, frame.allocs, frame.creates,
            frame.maps, frame.map, frame.waits);
    last_cpu = cpu;
    memset(&frame, 0, sizeof(frame));
    return true;
}

bool SDL_WaitForGPUIdle(SDL_GPUDevice *device) {
    RESOLVE(SDL_WaitForGPUIdle);
    ns begin = mono();
    bool ok = real(device);
    if (out && device == gpu) {
        fprintf(out, "idle %u %u %" PRIu64 "\n", phase++, serial, mono() - begin);
        if (pending) sample();
        last_cpu = now(CLOCK_THREAD_CPUTIME_ID);
        deadline = 0;
    }
    return ok;
}

bool SDL_WaitForGPUFences(SDL_GPUDevice *device, bool all, SDL_GPUFence *const *list, Uint32 count) {
    RESOLVE(SDL_WaitForGPUFences);
    ns begin = mono();
    bool ok = real(device, all, list, count);
    frame.waits += mono() - begin;
    return ok;
}

void *SDL_MapGPUTransferBuffer(SDL_GPUDevice *device, SDL_GPUTransferBuffer *buffer, bool cycle) {
    RESOLVE(SDL_MapGPUTransferBuffer);
    ns begin = mono();
    void *p = real(device, buffer, cycle);
    frame.maps++;
    frame.map += mono() - begin;
    return p;
}

#define TRACK_CREATE(type) \
    SDL_GPU##type *SDL_CreateGPU##type(SDL_GPUDevice *device, const SDL_GPU##type##CreateInfo *info) { \
        RESOLVE(SDL_CreateGPU##type); \
        ns begin = mono(); \
        SDL_GPU##type *p = real(device, info); \
        frame.allocs++; \
        frame.creates += mono() - begin; \
        return p; \
    }
TRACK_CREATE(Buffer)
TRACK_CREATE(TransferBuffer)
TRACK_CREATE(Texture)

void SDL_UploadToGPUBuffer(SDL_GPUCopyPass *pass, const SDL_GPUTransferBufferLocation *from,
                           const SDL_GPUBufferRegion *to, bool cycle) {
    RESOLVE(SDL_UploadToGPUBuffer);
    frame.copies++;
    frame.bytes += to->size;
    real(pass, from, to, cycle);
}

void SDL_UploadToGPUTexture(SDL_GPUCopyPass *pass, const SDL_GPUTextureTransferInfo *from,
                            const SDL_GPUTextureRegion *to, bool cycle) {
    RESOLVE(SDL_UploadToGPUTexture);
    frame.texels += (ns)to->w * to->h * to->d;
    real(pass, from, to, cycle);
}
