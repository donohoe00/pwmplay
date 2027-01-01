; PWM-based audio player for the PC speaker.  Tested on an ; 8088-based
; XT clone @ 4.77Mhz, and several emulators (MartyPC, Mame, DosBOX).
;
; Based on UberPWM (https://github.com/jinshin/UberPWM) which in turn
; was based on the MUSHROOM.COM PC speaker demo.
;

.8086
.model small
assume es:dgroup

public pwm_play_

extrn disable_nmi:near
extrn enable_nmi:near

; IO Ports
PIC_PORT0       EQU 20h
PIC_IMR         EQU 21h
PIT_CHAN0       EQU 40h
PIT_CHAN2       EQU 42h
PIT_CONTROL     EQU 43h
KEYBD_DATA      EQU 60h
PORT_B          EQU 61h ; Keyboard and speaker control

int08_offset    EQU 08h*4

.data
old_08          dw 0,0
old_sp          dw 0
old_imr         db 0
do_nmi          db 0    ; Whether to disable/re-enable NMI
is_at           db 0    ; Whether an AT class machine is detected (for NMI)

.code
; Timer 0 interrupt handler. Fires at twice the sample rate - each sample
; generates two interrupts, to produce two pulses.  The pulse width is
; directly determined by the sample value.
;
; In order to be efficient, this routine relies on register contents
; persisting from one invocation to the next. The trick is to never return
; from the interrupt handler.  We fix up the stack without returning, and
; re-enable interrupts to allow the handler to be re-entered.  Also, we don't
; want to have to save and restore registers.  This requires that
; lower-priority interrupts must be blocked (since they are supposed to be
; able to enable interrupts without getting their registers trashed).  We
; block lower priority interrupts via the PIC IMR.
int08_handler:
    ; Write new sample value to timer 2.  This generates the leading edge
    ; of the pulse.  When timer 2 count expires, the trailing edge of the
    ; pulse is generated with no CPU intervention. This write automatically
    ; starts the counter.
    ;
    ; We do this write before anything else to keep the time from interrupt
    ; assertion to pulse start as consistent as possible (DRAM refresh
    ; cycles can sporadically stall instruction and data fetches).
    out     dx, al

    ; Pop return address and flags off the stack in lieu of an iret
    add     sp, di

    dec     bp
    jz      short next_chunk

    ; Load new sample every second interrupt
    xor     bh, bl
    jnz     load_next_sample

    mov     ah, al          ; Save the sample value
    mov     al, ch
    out     PIC_PORT0, al   ; Signal EOI
    mov     al, ah          ; Place sample in al for next interrupt

    sti

    hlt
    jmp     short eternal_wait

load_next_sample:
    mov     al, ch
    out     PIC_PORT0, al   ; Signal EOI

    lodsb                   ; Load sample to play upon next interrupt

    sti

eternal_wait:
    hlt
    jmp     short eternal_wait

next_chunk:
    pop     bp              ; Number of interrupts needed to play this chunk
    pop     si              ; Chunk offset
    pop     ds              ; Chunk segment

    or      bp, bp          ; Zero marks chunk list end
    je      terminate

    in      al, PIC_PORT0
    test    al, 2           ; Check for keyboard interrupt in IRR
    jz      load_next_sample

    ; Flag early exit due to key event to caller
    mov     bp, 1

; End of stream - restore things as best as possible and return to the
; calling C code.
terminate:
    ; Discard chunk data from stack (critical in the case of early exit,
    ; since all of the chunk data didn't get popped).
    mov     sp, es:old_sp

    ; We're still servicing an interrupt, so send EOI
    mov     al, 20h
    out     PIC_PORT0, al

    ; Restore Interrupt Mask Register
    mov     al, es:old_imr
    out     PIC_IMR, al

    ; Set timer interrupt to the conventional ~18Hz: write LSB + MSB
    mov     al, 0
    out     PIT_CHAN0, al
    out     PIT_CHAN0, al

    ; De-assert GATE2 for direct speaker drive.
    in      al, PORT_B
    and     al, 0fch
    out     PORT_B, al

    ; PIT channel 2: LSB+MSB, square wave
    mov     al, 0b6h
    out     PIT_CONTROL, al

    pop     ds

    ; Restore original system timer interrupt handler
    xor     ax, ax
    mov     es, ax
    mov     di, int08_offset
    mov     ax, old_08
    stosw
    mov     ax, old_08+2
    stosw

    mov     al, do_nmi
    or      al, al
    jz      no_enable_nmi
    mov     al, is_at
    call    enable_nmi
no_enable_nmi:

    sti

    mov     ax, bp      ; Return value

    pop     cx
    pop     di
    pop     si
    pop     bp
    pop     es

    ret

; pwm_play(uint16_t *chunks, uint16_t chunk_array_words, uint8_t disable_nmi)
; The chunk array is an array of chunk_desc_t, with chunk_array_words giving
; its size in words.
; The Watcom ABI is used - AX: chunks, DX: chunk_array_words, BL: disable_nmi
pwm_play_:
    push    es
    push    bp
    push    si
    push    di
    push    cx
    push    ds

    ; Push the chunk descriptor data, to use the stack as a sort of work
    ; queue that we can efficiently pull the data from.
    mov     old_sp, sp
    mov     si, ax
loop0:
    lodsw
    push    ax
    dec     dx
    jnz     loop0

    cli

    mov     do_nmi, bl
    or      bl, bl
    je      no_disable_nmi

    call    disable_nmi
    mov     is_at, al
no_disable_nmi:

    push    ds

    ; Save the system timer interrupt handler address from the IVT, then
    ; replace it with our own handler.
    push    ds
    xor     ax, ax
    mov     ds, ax
    pop     es
    mov     si, int08_offset
    mov     di, offset old_08
    movsw
    movsw
    push    ds
    pop     es
    mov     di, int08_offset
    mov     ax, offset int08_handler
    stosw
    mov     ax, cs
    stosw

    pop     es          ; Original DS -> ES

    ; Block any interrupts other than the timer interrupt, so that we can
    ; skip register save/restore.
    in      al, PIC_IMR
    mov     es:old_imr, al
    mov     al, 0feh
    out     PIC_IMR, al

    ; OCW3: PIC reads will return IRR
    mov	    al, 0ah
    out	    PIC_PORT0, al

    ; Set timer channel 0, square wave, LSB and MSB
    ; Chann  Seq     Mode    Bin/BCD
    ; 00     11      011     0
    mov     al, 36h
    out     PIT_CONTROL, al

    ; Set channel 0 to 18356Hz (1193180/18356 = 65)
    mov     ax, 65
    out     PIT_CHAN0, al
    mov     al, ah
    out     PIT_CHAN0, al

    ; PIT Channel 2: select mode 0 (effectively a software-triggered oneshot).
    ; The speaker will be driven low when timer starts upon counter value
    ; load, and will go high when the counter reaches 0.
    mov     al, 90h
    out     PIT_CONTROL, al

    ; Set bit 0 to assert PIT GATE2 input, which enables the channel 2
    ; counter when in mode 0.
    ; Bit 1 must be set to allow the PIT to drive the speaker.
    in      al, PORT_B
    or      al, 3
    out     PORT_B, al

    ; Set up registers to be used in the interrupt handler
    mov     ch, 20h          ; End of interrupt command for PIC
    mov     di, 6            ; Stack restore value
    mov     dx, PIT_CHAN2
    mov     bx, 1
    pop     bp               ; Number of interrupts to play this chunk
    pop     si               ; Offset of first chunk
    pop     ds               ; Segment of first chunk

    lodsb       ; Fetch the first sample into al

    sti
    jmp eternal_wait

end
