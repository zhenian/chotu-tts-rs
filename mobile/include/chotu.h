#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// Private bridge. Input spans and PCM buffers are borrowed for each call.
typedef bool (*ChotuSink)(void *context, const float *samples, size_t count);
uint64_t chotu_create(void);
uint64_t chotu_cancel(uint64_t id);
void chotu_destroy(uint64_t id);
int32_t chotu_run(uint64_t id, uint64_t epoch, const uint8_t *text, size_t len,
                  int32_t voice, const uint8_t *path, size_t path_len,
                  ChotuSink sink, void *context);
