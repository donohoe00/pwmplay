.8086
.model small
assume es:dgroup

public disable_nmi
public enable_nmi

; IO Ports
PRI_PIC_IMR     EQU 021h
SEC_PIC_IMR     EQU 0A1h
XT_NMI          EQU 0A0h
AT_CMOS_IDX     EQU 070h
AT_CMOS_DATA    EQU 071h

.code

; Function to differentiate between PC/XT and AT class machines.
; We don't use the absence/presence of CMOS to determine if we're on
; an AT class machine, because that could be fooled by a PC/XT with an
; add-on RTC at 70h.
; Returns AL = 1 if secondary 8259 PIC is present, AL = 0 if absent
secondary_pic_present:
    push    bx
    pushf
    cli

    in      al, PRI_PIC_IMR     ; Save primary PIC IMR
    mov     bl, al
    in      al, SEC_PIC_IMR     ; Save potential secondary PIC IMR
    mov     bh, al

    ; Write pattern for primary PIC
    mov     al, 055h
    out     PRI_PIC_IMR, al
    jmp     short $+2           ; Small delay

    ; Write different pattern for secondary PIC
    mov     al, 0AAh
    out     SEC_PIC_IMR, al
    jmp     short $+2

    in      al, SEC_PIC_IMR
    cmp     al, 0aah
    jne     no_secondary

    ; Verify primary PIC was not overwritten (address range mirror check)
    in      al, PRI_PIC_IMR
    cmp     al, 55h
    jne     no_secondary

    ; Secondary PIC present: restore both IMRs
    mov     al, bh
    out     SEC_PIC_IMR, al
    mov     al, bl
    out     PRI_PIC_IMR, al

    popf
    pop     bx
    mov     al, 1
    ret

no_secondary:
    ; No secondary PIC: restore primary IMR only
    mov     al, bl
    out     PRI_PIC_IMR, al

    popf
    pop     bx
    xor     al, al
    ret

; Returns: 1 in AL if AT class machine with CMOS is detected, 0 if PC/XT
; The returned value can be subsequently passed to enable_nmi.
disable_nmi:
    call    secondary_pic_present

    or      al, al
    jnz     is_at

    ; Disable NMI for PC/XT
    xor     al, al
    out     XT_NMI, al

    xor     ax, ax              ; PC/XT detected
    ret

is_at:
    ; Disable NMI through CMOS ports
    pushf
    cli

    mov     al, 80h
    out     AT_CMOS_IDX, al
    jmp     short $+2
    in      al, AT_CMOS_DATA
    
    popf

    mov     ax, 1               ; AT detected
    ret

; AL: 0 if PC/XT machine, non-zero if AT
enable_nmi:
    or      al, al
    jnz     enable_at

    ; Enable NMI by setting bit 7 of port A0h.
    mov     al, 80h
    out     XT_NMI, al

    ret

enable_at:
    pushf
    cli

    ; Enable NMI through CMOS by writing 0
    xor     al, al
    out     AT_CMOS_IDX, al
    jmp     short $+2
    in      al, AT_CMOS_DATA

    popf

    ret

end
