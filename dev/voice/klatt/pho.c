// pho TEXT OUT.raw DATA_DIR [RATE]: prints espeak-ng phoneme events (name, start sample) for a text, and writes the audio as raw s16 to argv[2]
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <espeak-ng/speak_lib.h>
static FILE *out; static long total = 0;
static int cb(short *wav, int n, espeak_EVENT *ev) {
  if (wav && n > 0) { fwrite(wav, 2, n, out); total += n; }
  for (; ev && ev->type != espeakEVENT_LIST_TERMINATED; ev++) {
    if (ev->type == espeakEVENT_PHONEME) printf("P %ld %s\n", (long)ev->sample, ev->id.string);
    else if (ev->type == espeakEVENT_WORD) printf("W %ld\n", (long)ev->sample);
    else if (ev->type == espeakEVENT_END) printf("E %ld\n", (long)ev->sample);
  }
  return 0;
}
int main(int argc, char **argv) {
  out = fopen(argv[2], "wb");
  espeak_Initialize(AUDIO_OUTPUT_SYNCHRONOUS, 0, argv[3], espeakINITIALIZE_PHONEME_EVENTS);
  espeak_SetSynthCallback(cb);
  // fail loudly: espeak-ng ignores a missing variant (still EE_OK) and speaks with the default voice
  char path[1024]; snprintf(path, sizeof path, "%s/espeak-ng-data/voices/!v/atis1", argv[3]);
  FILE *v = fopen(path, "r");
  if (!v) { fprintf(stderr, "no atis1 voice at %s\n", path); return 1; }
  fclose(v);
  espeak_SetVoiceByName("en-us+atis1");
  espeak_SetParameter(espeakRATE, argc > 4 ? atoi(argv[4]) : 150, 0);   // words a minute
  espeak_Synth(argv[1], strlen(argv[1]) + 1, 0, POS_CHARACTER, 0, espeakCHARS_UTF8, NULL, NULL);
  espeak_Synchronize();
  printf("T %ld\n", total);
  fclose(out);
}
