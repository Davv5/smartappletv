#ifndef CROpus_h
#define CROpus_h

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

void *CROpusCreate(int sampleRate);
int CROpusDecode(void *decoder, const unsigned char *data, int len, int16_t *pcm, int maxSamples);
void CROpusDestroy(void *decoder);

#ifdef __cplusplus
}
#endif

#endif
