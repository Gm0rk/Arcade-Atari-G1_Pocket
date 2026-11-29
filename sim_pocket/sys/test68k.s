| ---------------------------------------------------------------------------
| test68k.s - 68000 test program for the system simulation (sim_pocket/sys)
|
| Runs from the ROM file's program region. It exercises what the Pocket port
| changed: work RAM $FF8000-$FFFFFF in the SRAM (words, bytes, the stack), the
| lower half in M10K, the EEPROM and its save port, and (Pit Fighter) the RLE
| CHECKSUM write-back into object RAM through the lower half's port A.
| The result word at $FFFFE0 (SRAM): $600D all passed, $BADn test n failed,
| $DEAD an exception. $FFFFE2 counts the main loop. The checksum words are
| copied to $FFA000 for the harness to compare with the image.
| The byte at $0003F0 is 1 in the Pit Fighter image (run the checksum test).
| ---------------------------------------------------------------------------
        .text
        .org    0
        .long   0x00FFFFF0              | SSP (in the SRAM half)
        .long   start
        .rept   62
        .long   fault
        .endr

        .org    0x3F0
pitflag: .byte  0
        .org    0x400
start:
        move.w  #0x2700,%sr
        move.w  #0,0xFFFFE2
        move.w  #0x1111,0xFFFFE0        | started

| ---- 1: SRAM half, 256 words ----
        moveq   #1,%d7
        movea.l #0xFF8000,%a0
        clr.w   %d1
1:      move.w  %d1,%d2
        eor.w   #0xA55A,%d2
        move.w  %d2,(%a0)+
        addq.w  #1,%d1
        cmp.w   #256,%d1
        bne.s   1b
        movea.l #0xFF8000,%a0
        clr.w   %d1
2:      move.w  %d1,%d2
        eor.w   #0xA55A,%d2
        cmp.w   (%a0)+,%d2
        bne     fail
        addq.w  #1,%d1
        cmp.w   #256,%d1
        bne.s   2b

| ---- 2: SRAM half, byte lanes ----
        moveq   #2,%d7
        move.w  #0xFFFF,0xFF9000
        move.b  #0x12,0xFF9000
        move.b  #0x34,0xFF9001
        cmp.w   #0x1234,0xFF9000
        bne     fail
        move.b  #0x56,0xFF9001
        cmp.w   #0x1256,0xFF9000
        bne     fail
        cmp.b   #0x12,0xFF9000
        bne     fail

| ---- 3: the stack (SRAM) ----
        moveq   #3,%d7
        move.l  #0xCAFEF00D,%d0
        bsr     sub3
        cmp.l   #0xF00DCAFE,%d0
        bne     fail
        move.l  %sp,%d1
        cmp.l   #0x00FFFFF0,%d1
        bne     fail

| ---- 4: lower half (M10K), across the old copy's range ----
        moveq   #4,%d7
        movea.l #0xFF1000,%a0
        move.w  #0x0F0F,%d2
        move.w  #255,%d1
4:      move.w  %d2,(%a0)+
        rol.w   #1,%d2
        dbra    %d1,4b
        movea.l #0xFF1000,%a0
        move.w  #0x0F0F,%d2
        move.w  #255,%d1
5:      cmp.w   (%a0)+,%d2
        bne     fail
        rol.w   #1,%d2
        dbra    %d1,5b
        move.l  #0x89ABCDEF,0xFF7FFC    | the last long of the lower half
        move.l  #0x01234567,0xFF8000    | the first of the upper
        cmp.l   #0x89ABCDEF,0xFF7FFC
        bne     fail
        cmp.l   #0x01234567,0xFF8000
        bne     fail

| ---- 5: EEPROM: two writes (each needs an unlock), read back ----
        moveq   #5,%d7
        move.w  #0,0xF88000             | unlock
        move.b  #0x5A,0xFD8001          | EEPROM byte 0
        move.w  #0,0xF88000
        move.b  #0xC3,0xFD8003          | byte 1
        move.b  #0x99,0xFD8005          | byte 2: locked, ignored
        move.b  0xFD8001,%d0
        cmp.b   #0x5A,%d0
        bne     fail
        move.b  0xFD8003,%d0
        cmp.b   #0xC3,%d0
        bne     fail
        move.b  0xFD8005,%d0            | byte 2: the save slot's value (harness: $77)
        cmp.b   #0x77,%d0
        bne     fail

| ---- 6: RLE CHECKSUM (Pit Fighter): 16 sums into object RAM ----
        moveq   #6,%d7
        tst.b   pitflag
        beq.s   7f
        move.w  #15,0xFF0000            | objram[0]: 16 sums
        move.w  #0,0xFF2000             | the command: 0 = CHECKSUM
        move.b  #0,0xFA0001
        move.b  #1,0xFA0001             | MOGO
        move.w  #3000,%d1
6:      move.w  %d1,0xF80000            | watchdog
        dbra    %d1,6b
        movea.l #0xFF0000,%a0
        movea.l #0xFFA000,%a1
        moveq   #15,%d1
8:      move.w  (%a0)+,(%a1)+
        dbra    %d1,8b
7:

| ---- 7: inputs (the harness holds A: Pit Fighter Punch, Hydra Left Trigger) ----
        moveq   #7,%d7
        move.w  0xFC0000,%d0            | IN0
        tst.b   pitflag
        beq.s   10f
        and.w   #0x7FFF,%d0             | bit 15 is VBLANK
        cmp.w   #0x7FEF,%d0             | Punch (bit 4) pressed, the rest released
        bne     fail
        cmp.w   #0xFFFF,0xFC8000        | IN1: players 2 and 3, released
        bne     fail
        bra.s   11f
10:     and.w   #0x5FFF,%d0             | bit 15 VBLANK, bit 13 the ADC's EOC
        cmp.w   #0x5FFE,%d0             | Left Trigger (bit 0) pressed
        bne     fail
| ---- 7b: Hydra's ADC0809: stick X centred ($80), pedal at rest ($00) ----
        moveq   #8,%d7
        move.w  #0,0xFC8000             | start channel 0
        move.w  #100,%d1
12:     dbra    %d1,12b
        move.w  0xFC8000,%d0
        lsr.w   #8,%d0
        cmp.b   #0x80,%d0
        bne     fail
        moveq   #9,%d7
        move.w  #0,0xFC8004             | start channel 2
        move.w  #100,%d1
13:     dbra    %d1,13b
        move.w  0xFC8004,%d0
        lsr.w   #8,%d0
        tst.b   %d0
        bne     fail
11:

| ---- all passed ----
        move.w  #0x600D,0xFFFFE0
loop:   move.w  %d0,0xF80000            | watchdog
        addq.w  #1,0xFFFFE2
        bra.s   loop

sub3:   swap    %d0
        move.l  %d0,-(%sp)
        move.l  (%sp)+,%d0
        rts

fail:   move.w  %d7,%d0
        or.w    #0xBAD0,%d0
        move.w  %d0,0xFFFFE0
9:      move.w  %d0,0xF80000
        bra.s   9b

fault:  move.w  #0xDEAD,0xFFFFE0
        bra.s   fault
