/* Desktop compact-audio builds only. The caller owns the file bytes and
   the interleaved output. No FILE or allocator crosses a runtime boundary. */
#include <limits.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define OV_EXCLUDE_STATIC_CALLBACKS
#include <vorbis/vorbisfile.h>

typedef struct {
    OggVorbis_File file;
    const unsigned char *bytes;
    size_t length, cursor, samples;
    unsigned channels;
} Source;

static size_t read_bytes(void *dest, size_t size, size_t items, void *ctx) {
    Source *s = ctx;
    if (!size) return 0;
    size_t available = (s->length - s->cursor) / size;
    if (items > available) items = available;
    memcpy(dest, s->bytes + s->cursor, items * size);
    s->cursor += items * size;
    return items;
}

static int seek_bytes(void *ctx, ogg_int64_t offset, int whence) {
    Source *s = ctx;
    size_t from;
    switch (whence) {
        case SEEK_SET: from = 0; break;
        case SEEK_CUR: from = s->cursor; break;
        case SEEK_END: from = s->length; break;
        default: return -1;
    }
    if (offset < -(ogg_int64_t)from || offset > (ogg_int64_t)(s->length - from)) return -1;
    s->cursor = (size_t)((ogg_int64_t)from + offset);
    return 0;
}

static long tell_bytes(void *ctx) {
    return (long)((Source *)ctx)->cursor;
}

void dp_vorbis_close(Source *s) {
    ov_clear(&s->file);
    free(s);
}

Source *dp_vorbis_open(const unsigned char *bytes, size_t length, size_t max_frames,
                       size_t *samples, uint32_t *rate, uint8_t *channels) {
    if (!length || length > LONG_MAX || max_frames > SIZE_MAX / (2 * sizeof(float))) return NULL;
    Source *s = calloc(1, sizeof *s);
    if (!s) return NULL;
    s->bytes = bytes;
    s->length = length;
    ov_callbacks callbacks = {read_bytes, seek_bytes, NULL, tell_bytes};
    if (ov_open_callbacks(s, &s->file, NULL, 0, callbacks) < 0) {
        free(s);
        return NULL;
    }

    /* Each recording has one stream and one format from start to finish. */
    vorbis_info *info = ov_info(&s->file, 0);
    ogg_int64_t frames = ov_pcm_total(&s->file, -1);
    if (ov_streams(&s->file) != 1 || !info || (info->channels != 1 && info->channels != 2) ||
        info->rate < 8000 || info->rate > 96000 || frames <= 0 || (uint64_t)frames > max_frames) {
        dp_vorbis_close(s);
        return NULL;
    }
    s->channels = (unsigned)info->channels;
    s->samples = (size_t)frames * s->channels;
    *samples = s->samples;
    *rate = (uint32_t)info->rate;
    *channels = (uint8_t)s->channels;
    return s;
}

int dp_vorbis_read(Source *s, float *out, size_t count) {
    if (count != s->samples) return 0;
    float **pcm;
    int section;
    while (count) {
        long n = ov_read_float(&s->file, &pcm, 4096, &section);
        if (n <= 0 || section != 0 || (size_t)n > count / s->channels) return 0;
        for (long i = 0; i < n; i++) {
            for (unsigned ch = 0; ch < s->channels; ch++) {
                float value = pcm[ch][i];
                if (!isfinite(value)) return 0;
                *out++ = value;
            }
        }
        count -= (size_t)n * s->channels;
    }
    return ov_read_float(&s->file, &pcm, 1, &section) == 0;
}
