; Experimental TankMouse / Cocolino vertical scroll for the U976 wiring.
; The Amiga drives POT0X (RB1) low to query us. RB1 is always an input.
; Precompute the response while PS/2 is inhibited to minimize poll latency.
; Driver decodes active-low pins in order RB3 RB5 RB2 RB4 (MSB to LSB).
; During a query, RB6 reports middle and RB0 low marks a valid wheel code.
prepare_poll
        movf pins,w
        iorlw 0x41
        xorwf middle,w
        movwf reply
        movf scroll,f
        btfsc STATUS,Z
        goto make_half
        movlw 0x30              ; up = 0xA (RB3 and RB2 low)
        btfss scroll,7
        movlw 0x24              ; down = 0x9 (RB3 and RB4 low)
        movwf change
        movlw 0xc2
        andwf reply,f
        movf change,w
        iorwf reply,f
make_half
        ; Change H/V before HQ/VQ. Retrace that exact path on release.
        movf pins,w
        andlw 0x0c
        movwf halfway
        movf reply,w
        andlw 0xf3
        iorwf halfway,f
        return

poll_host
        ; Ignore a long/stuck low after the first response. Arm only on
        ; an observed high, so entering idle mid-pulse cannot consume a click.
        btfss flags,ARMED
        goto check_data
        bcf flags,ARMED
        bsf STATUS,RP0
        bcf TRISA,0
        bcf STATUS,RP0
        movf halfway,w
        movwf PORTB
        nop
        nop
        movf reply,w
        movwf PORTB
        arm
poll_wait
        btfsc PORTB,1
        goto accepted
        btfss INTCON,T0IF
        goto poll_wait
        goto restore
accepted
        movf scroll,f
        btfsc STATUS,Z
        goto restore
        btfsc scroll,7
        goto negative
        decf scroll,f
        goto restore
negative
        incf scroll,f
restore
        movf halfway,w
        movwf PORTB
        nop
        nop
        movf pins,w
        movwf PORTB
        call pause_step
        goto ready
