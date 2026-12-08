; ============================================================================
; boot_echo.asm  -  Enhanced RISC8 test program (32B RAM + TX_COUNT query)
; ----------------------------------------------------------------------------
; 1. Prints "OK!\r\n" on the UART (tests ALU instructions).
; 2. Echoes received bytes through expanded RAM[0x1A].
; 3. If received byte is '?' (0x3F), reads TX_COUNT (0xF3) and sends it back.
;
; Build: ./scripts/asm8 programs/boot_echo.asm src/prog_rom.v
; ============================================================================

        LDI  r7, 0xF0          ; UART TX data address
        LDI  r6, 0xF1          ; UART status address
        LDI  r5, 0xF2          ; UART RX data address
        LDI  r3, 0x00
        ADDI r3, 0x01          ; r3 = 1 (TX busy mask)       tests ADDI

; ---- 'O' = 0x27 + 0x28 = 0x4F                               tests ADD
        LDI  r1, 0x27
        LDI  r2, 0x28
        ADD  r4, r1, r2
wait1:  LD   r2, [r6]          ; read status
        AND  r2, r2, r3        ; keep tx_busy bit             tests AND
        BNEZ r2, wait1         ; busy -> wait                 tests BNEZ
        ST   r4, [r7]          ; send                         tests ST

; ---- 'K' = 0x50 - 0x05 = 0x4B                               tests SUB
        LDI  r1, 0x50
        LDI  r2, 0x05
        SUB  r4, r1, r2
wait2:  LD   r2, [r6]
        AND  r2, r2, r3
        BNEZ r2, wait2
        ST   r4, [r7]

; ---- '!' = 0x42 >> 1 = 0x21                                 tests SHR
        LDI  r1, 0x42
        SHR  r4, r1
wait3:  LD   r2, [r6]
        AND  r2, r2, r3
        BNEZ r2, wait3
        ST   r4, [r7]

; ---- '\r' = 0x08 | 0x05 = 0x0D                              tests OR
        LDI  r1, 0x08
        LDI  r2, 0x05
        OR   r4, r1, r2
wait4:  LD   r2, [r6]
        AND  r2, r2, r3
        BNEZ r2, wait4
        ST   r4, [r7]

; ---- '\n' = 0x0F ^ 0x05 = 0x0A                              tests XOR
        LDI  r1, 0x0F
        LDI  r2, 0x05
        XOR  r4, r1, r2
wait5:  LD   r2, [r6]
        AND  r2, r2, r3
        BNEZ r2, wait5
        ST   r4, [r7]

; ---- echo loop (uses expanded 32B RAM at 0x1A + TX_COUNT query '?') -------
echo:   LDI  r1, 0x01
        SHL  r1, r1            ; r1 = 0x02 (rx_valid mask)    tests SHL
        LD   r2, [r6]          ; read status (0xF1)
        AND  r2, r2, r1
        BEQZ r2, echo          ; nothing received -> wait     tests BEQZ
        LD   r4, [r5]          ; read RX byte (clears rx_valid & error flags)
        LDI  r1, 0x1A          ; upper-half address in expanded 32B RAM
        ST   r4, [r1]          ; RAM[0x1A] = byte
        LD   r4, [r1]          ; read it back from RAM[0x1A]  tests 32B RAM
        LDI  r1, 0x3F          ; '?' command -> return TX_COUNT (0xF3)
        SUB  r2, r4, r1
        BNEZ r2, wait6         ; not '?' -> echo byte as normal
        LDI  r1, 0xF3          ; TX_COUNT register address
        LD   r4, [r1]          ; r4 = total bytes transmitted so far
wait6:  LD   r2, [r6]
        AND  r2, r2, r3
        BNEZ r2, wait6
        ST   r4, [r7]          ; send byte (or TX_COUNT)
        JMP  echo              ;                              tests JMP