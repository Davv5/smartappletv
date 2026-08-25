#include "CROpus.h"
#include <opus/opus.h>
#include <stdlib.h>

void *CROpusCreate(int sampleRate) {
    int err = 0;
    OpusDecoder *dec = opus_decoder_create(sampleRate, 1, &err);
    if (err != OPUS_OK) return NULL;
    return dec;
}

int CROpusDecode(void *decoder, const unsigned char *data, int len, int16_t *pcm, int maxSamples) {
    if (!decoder || !data || len <= 0) return 0;
    int n = opus_decode((OpusDecoder *)decoder, data, len, pcm, maxSamples, 0);
    return n < 0 ? 0 : n;
}

void CROpusDestroy(void *decoder) {
    if (decoder) opus_decoder_destroy((OpusDecoder *)decoder);
}
