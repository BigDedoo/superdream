#pragma once
#include <stdbool.h>
// A tape is text. Each line is a frame number and the keys held from that frame
// until the next line, such as "120 A+RIGHT". "-" releases all. # comments.
typedef struct { int frame, keys; } TapeStep;
typedef struct { TapeStep *steps; int count; } Tape;
bool tapeLoad(Tape *tape, const char *path);
int tapeKeys(const Tape *tape, int frame);
