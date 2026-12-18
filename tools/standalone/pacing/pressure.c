// A single pinned reader. Both sizes run the same loop. Counts are logical
// bytes requested by this worker, never a DRAM or GPU counter.
#define _GNU_SOURCE
#include <immintrin.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static long long stamp(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000000000LL + t.tv_nsec;
}

int main(int argc, char **argv) {
    if (argc != 3 || (strcmp(argv[1], "cache") && strcmp(argv[1], "memory"))) return 1;
    cpu_set_t mask;
    CPU_ZERO(&mask);
    CPU_SET(atoi(argv[2]), &mask);
    if (sched_setaffinity(0, sizeof mask, &mask)) { perror("affinity"); return 1; }
    size_t size = !strcmp(argv[1], "cache") ? 16384 : 128 * 1024 * 1024;
    void *mem = aligned_alloc(64, size);
    if (!mem) return 1;
    memset(mem, 42, size);
    volatile const __m256i *p = mem;
    unsigned long long bytes = 0;
    long long prev = stamp();
    for (;;) {
        // Volatile aligned reads must reach the generated loop even at -O2.
        for (size_t i = 0; i < size / sizeof(*p); i += 4) {
            (void)p[i];
            (void)p[i + 1];
            (void)p[i + 2];
            (void)p[i + 3];
        }
        bytes += size;
        if (bytes % (8 * 1024 * 1024) != 0) continue;
        long long t = stamp();
        if (t - prev >= 200000000) {
            printf("%lld %llu\n", t, bytes);
            fflush(stdout);
            prev = t;
        }
    }
}
