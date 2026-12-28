// Copyright 2026 liyun6666
// SPDX-License-Identifier: Apache-2.0
// Standalone C reference for cmd/bench. This is never linked into the codec.
#define _POSIX_C_SOURCE 200809L
#include <lc3.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

enum { FRAMES = 500, TRIALS = 5 };
struct profile {
    const char *name;
    int hz, us, bps, channels;
};

static double now_us(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t)) exit(1);
    return t.tv_sec * 1e6 + t.tv_nsec / 1e3;
}

static int compare(const void *a, const void *b) {
    double x = *(const double *)a, y = *(const double *)b;
    return (x > y) - (x < y);
}

static int measure(const struct profile *p, int frames, double *enc_us, double *dec_us) {
    int ch = p->channels, n = lc3_frame_samples(p->us, p->hz);
    int bytes = lc3_frame_block_bytes(p->us, ch, p->bps);
    int16_t pcm[2 * 480], out[2 * 480];
    lc3_encoder_t enc[2];
    lc3_decoder_t dec[2];
    uint8_t *blocks = malloc(frames * bytes);
    if (!blocks || bytes <= 0 || bytes % ch || n < 1 || n > 480) exit(1);
    for (int i = 0; i < ch; ++i) {
        enc[i] = lc3_setup_encoder(p->us, p->hz, 0, malloc(lc3_encoder_size(p->us, p->hz)));
        dec[i] = lc3_setup_decoder(p->us, p->hz, 0, malloc(lc3_decoder_size(p->us, p->hz)));
        if (!enc[i] || !dec[i]) exit(1);
    }
    const double pi = 3.14159265358979323846;
    for (int i = 0; i < n * ch; ++i) {
        double t = (double)i / p->hz;
        pcm[i] = (int16_t)(11000 * sin(2 * pi * (320 + 1200 * t) * t)
                         + 5000 * sin(2 * pi * 940 * t)
                         + 2500 * cos(2 * pi * 2600 * t));
    }
    int sum = 0;
    double start = now_us();
    for (int f = 0; f < frames; ++f) {
        uint8_t *b = blocks + f * bytes;
        for (int i = 0; i < ch; ++i)
            if (lc3_encode(enc[i], LC3_PCM_FORMAT_S16, pcm + i, ch,
                           bytes / ch, b + i * (bytes / ch))) exit(1);
        sum += b[0];
    }
    *enc_us = now_us() - start;
    start = now_us();
    for (int f = 0; f < frames; ++f) {
        const uint8_t *b = blocks + f * bytes;
        for (int i = 0; i < ch; ++i)
            if (lc3_decode(dec[i], b + i * (bytes / ch), bytes / ch,
                           LC3_PCM_FORMAT_S16, out + i, ch)) exit(1);
        sum += out[0];
    }
    *dec_us = now_us() - start;
    for (int i = 0; i < ch; ++i) {
        free(enc[i]);
        free(dec[i]);
    }
    free(blocks);
    return sum;
}

int main(void) {
    const struct profile profiles[] = {
        {"sr8k_10m_24k_mono",     8000, 10000,  24000, 1},
        {"sr16k_10m_32k_mono",   16000, 10000,  32000, 1},
        {"sr16k_7m5_32k_mono",   16000,  7500,  32000, 1},
        {"sr32k_10m_64k_mono",   32000, 10000,  64000, 1},
        {"sr48k_10m_96k_mono",   48000, 10000,  96000, 1},
        {"sr48k_10m_160k_stereo",48000, 10000, 160000, 2},
    };
    int total = 0;
    for (size_t i = 0; i < sizeof(profiles) / sizeof(*profiles); ++i) {
        const struct profile *p = profiles + i;
        double e[TRIALS], d[TRIALS], audio = FRAMES * p->us;
        measure(p, 20, e, d);
        int sum = 0;
        for (int j = 0; j < TRIALS; ++j) {
            int s = measure(p, FRAMES, &e[j], &d[j]);
            if (j && s != sum) return 1;
            sum = s;
        }
        qsort(e, TRIALS, sizeof(double), compare);
        qsort(d, TRIALS, sizeof(double), compare);
        double enc = e[TRIALS / 2], dec = d[TRIALS / 2];
        if (enc <= 0 || dec <= 0) return 1;
        printf("  %s | enc %.3f ms RTF=%.6f %.1fx RT | dec %.3f ms RTF=%.6f %.1fx RT | checksum=%d\n",
               p->name, enc / 1000, enc / audio, audio / enc,
               dec / 1000, dec / audio, audio / dec, sum);
        total += sum;
    }
    printf("  done, total_checksum=%d\n", total);
}
