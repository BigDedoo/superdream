// Counts frames in battery RAM. Mode 3 backdrop follows the counter, and a
// square wave plays so that audio continuity can be measured.
.syntax unified
.arm
.text
b .Lstart
.org 0xA0
.ascii "BATTERY     BTRY00"
.byte 0x96
.org 0xC0
.ascii "SRAM_V113\0\0\0"
.Lstart:
 mov r0, #0x04000000
 // Sound on, channel 2 at full volume to both sides, steady 440 Hz.
 mov r1, #0x80
 strh r1, [r0, #0x84]
 ldr r1, =0x2277
 strh r1, [r0, #0x80]
 mov r1, #2
 strh r1, [r0, #0x82]
 ldr r1, =0xf080
 strh r1, [r0, #0x68]
 ldr r1, =0x86d6
 strh r1, [r0, #0x6c]
 ldr r1, =0x0403
 strh r1, [r0]
 mov r6, #0x0E000000
 // Continue from the stored little-endian counter, unless it is erased.
 ldrb r4, [r6]
 ldrb r1, [r6, #1]
 orr r4, r4, r1, lsl #8
 ldr r1, =0xffff
 cmp r4, r1
 moveq r4, #0
.Lframe:
 ldrh r2, [r0, #6]
 cmp r2, #160
 bhs .Lframe
.Lblank:
 ldrh r2, [r0, #6]
 cmp r2, #160
 blo .Lblank
 add r4, r4, #1
 // Save twice a second, like a game that saves and then goes quiet.
 tst r4, #31
 strbeq r4, [r6]
 moveq r1, r4, lsr #8
 strbeq r1, [r6, #1]
 // One white pixel per 16 frames, drawn into the bitmap's top row.
 mov r1, #0x06000000
 mov r2, r4, lsr #4
 and r2, r2, #127
 add r1, r1, r2, lsl #1
 ldr r3, =0x7fff
 strh r3, [r1]
 b .Lframe
.ltorg
.org 1024
