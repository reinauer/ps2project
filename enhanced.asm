; PIC16F84 U976, 3.4-4 MHz. Polling only. RA0=PS/2 clock, RA1=data.
; Latches on RA0/RA1 stay zero. Change TRIS to drive low or release.
        list p=16f84, r=dec
        ifdef XT_CLOCK
        __config 0x3ff1         ; XT, watchdog off, PWRT on, protection off
        else
        __config 0x3ff3         ; same with external RC
        endif

TMR0    equ 1
STATUS  equ 3
PORTA   equ 5
PORTB   equ 6
INTCON  equ 11
RP0     equ 5
Z       equ 2
C       equ 0
T0IF    equ 2
; Bank 1 offsets
OPTIONS equ 1
TRISA   equ 5
TRISB   equ 6

        cblock 0x0c
        octet, parity, bits, periods, ticks
        buttons, dx, dy, pins, stepmask, flags
        scroll, middle, reply, halfway, change
        endc
FOUR    equ 0
FALLBACK equ 1
ARMED   equ 2

; Timer0 rolls over in 4.096 ms at 4 MHz. All edge waits return C clear
; on timeout to the immediate caller. No outstanding CALLs on recovery.
arm     macro
        clrf TMR0
        bcf INTCON,T0IF
        endm

waitpin macro pin,level
        local again
        arm
again
        btfsc INTCON,T0IF
        goto failed
        if level
        btfss PORTA,pin
        else
        btfsc PORTA,pin
        endif
        goto again
        endm

; Wait W timer periods for the first falling clock edge.
startbit macro
        local poll,more
        movwf periods
        arm
poll
        btfss PORTA,0
        goto more
        btfss INTCON,T0IF
        goto poll
        bcf INTCON,T0IF
        decfsz periods,f
        goto poll
        goto failed
more
        endm

send    macro value
        movlw value
        call command
        btfss STATUS,C
        goto recover
        endm

getbyte macro dest
        movlw 5
        call receive
        btfss STATUS,C
        goto recover
        movf octet,w
        movwf dest
        endm

        org 0
boot
        clrf PORTA
        movlw 0xff
        movwf pins
        movwf PORTB
        bsf STATUS,RP0
        movlw 0x83              ; Timer0 internal, prescaler 1:16
        movwf OPTIONS
        movlw 0x1f
        movwf TRISA
        ifdef WHEEL
        movlw 2                 ; Amiga drives RB1 (POT0X) during polls
        movwf TRISB
        else
        clrf TRISB
        endif
        bcf STATUS,RP0
        clrf flags
        goto selftest

; Release stuck buttons and both bus lines. After a short backoff, reset
; the mouse to solicit a fresh BAT even when only the PIC was restarted.
recover
        bsf STATUS,RP0
        movlw 0x1f
        movwf TRISA
        bcf STATUS,RP0
        movlw 0x43
        iorwf pins,f
        movf pins,w
        movwf PORTB
        movlw 25
        movwf periods
backoff
        arm
backwait
        btfss INTCON,T0IF
        goto backwait
        decfsz periods,f
        goto backoff
        send 0xff
selftest
        clrf scroll
        clrf middle
        bcf flags,FOUR
        movlw 255
        call receive
        btfss STATUS,C
        goto recover
        movf octet,w
        xorlw 0xaa
        btfss STATUS,Z
        goto recover
        movlw 5
        call receive
        btfss STATUS,C
        goto recover
        movf octet,w
        btfss STATUS,Z
        goto recover

        ifdef WHEEL
        ; If negotiation fails part-way through, reset before falling
        ; back to three-byte packets. Never guess framing after a timeout.
        btfsc flags,FALLBACK
        goto enable
        bsf flags,FALLBACK
        send 0xf3
        send 200
        send 0xf3
        send 100
        send 0xf3
        send 80
        send 0xf2
        movlw 5
        call receive
        btfss STATUS,C
        goto recover
        movf octet,w
        btfsc STATUS,Z
        goto configure
        xorlw 3
        btfss STATUS,Z
        goto recover
        bsf flags,FOUR
        endif
configure
        ifndef SIMPLE
        send 0xe8
        send 3
        send 0xe6
        send 0xf3
        send RATE
        endif
enable
        send 0xf4
        bcf flags,FALLBACK

ready
        ifdef WHEEL
        bcf flags,ARMED
        call prepare_poll
        endif
        bsf STATUS,RP0
        bsf TRISA,0
        bcf STATUS,RP0
; An idle mouse can legally be silent forever. Time only partial frames.
idle
        btfss PORTA,0
        goto packet
        ifdef WHEEL
        btfss PORTB,1
        goto poll_host
        bsf flags,ARMED
check_data
        endif
        btfsc PORTA,1
        goto idle
        ; DATA low with no clock is a stalled start, not idle.
        movlw 5
        call receive
        goto first_byte
packet
        call rx_start
first_byte
        btfss STATUS,C
        goto recover
        btfss octet,3
        goto recover
        movf octet,w
        movwf buttons
        getbyte dx
        getbyte dy
        ifdef WHEEL
        btfss flags,FOUR
        goto convert
        movlw 5
        call receive
        btfss STATUS,C
        goto recover
        ; Signed wheel displacement. Clamp signed overflow before wraparound.
        movf octet,w
        xorwf scroll,w
        andlw 0x80
        btfss STATUS,Z
        goto add_scroll
        movf octet,w
        addwf scroll,w
        xorwf scroll,w
        andlw 0x80
        btfsc STATUS,Z
        goto add_scroll
        movlw 127
        btfsc scroll,7
        movlw 0x81
        movwf scroll
        goto convert
add_scroll
        movf octet,w
        addwf scroll,f
        endif
convert
        call motion
        goto ready

; Receive a frame, validate start, odd parity and stop. At the final
; rising edge take clock ownership before processing the received byte.
receive
        bsf STATUS,RP0
        bsf TRISA,0
        bcf STATUS,RP0
        startbit
rx_start
        btfsc PORTA,1
        goto failed
        clrf parity
        movlw 8
        movwf bits
rx_loop
        waitpin 0,1
        waitpin 0,0
        bcf STATUS,C
        btfsc PORTA,1
        bsf STATUS,C
        btfsc STATUS,C
        incf parity,f
        rrf octet,f
        decfsz bits,f
        goto rx_loop
        waitpin 0,1
        waitpin 0,0
        btfsc PORTA,1
        incf parity,f
        btfss parity,0
        goto failed
        waitpin 0,1
        waitpin 0,0
        btfss PORTA,1
        goto failed
        waitpin 0,1
        bsf STATUS,RP0
        bcf TRISA,0
        bcf STATUS,RP0
        bsf STATUS,C
        return
failed
        bcf STATUS,C
        return

; Request-to-send, eight bits LSB first, odd parity and released stop.
; The mouse supplies the clocks, a wire ACK and then a framed 0xFA.
command
        movwf octet
        bsf STATUS,RP0
        bcf TRISA,0
        bsf TRISA,1
        bcf STATUS,RP0
        call pause_step
        bsf STATUS,RP0
        bcf TRISA,1
        nop
        nop
        bsf TRISA,0
        bcf STATUS,RP0
        movlw 5
        startbit
        movlw 8
        movwf bits
        clrf parity
tx_loop
        rrf octet,f
        btfsc STATUS,C
        incf parity,f
        bsf STATUS,RP0
        btfsc STATUS,C
        bsf TRISA,1
        btfss STATUS,C
        bcf TRISA,1
        bcf STATUS,RP0
        waitpin 0,1
        waitpin 0,0
        decfsz bits,f
        goto tx_loop
        bsf STATUS,RP0
        btfss parity,0
        bsf TRISA,1
        btfsc parity,0
        bcf TRISA,1
        bcf STATUS,RP0
        waitpin 0,1
        waitpin 0,0
        bsf STATUS,RP0
        bsf TRISA,1
        bcf STATUS,RP0
        waitpin 0,1
        waitpin 0,0
        btfsc PORTA,1
        goto failed
        waitpin 0,1
        waitpin 1,1
        movlw 5
        call receive
        btfss STATUS,C
        return
        movf octet,w
        xorlw 0xfa
        btfss STATUS,Z
        goto failed
        return

pause_step
        movlw 50
        movwf ticks
delay_loop
        decfsz ticks,f
        goto delay_loop
        return

; Update one Gray-code edge per active axis in the same PORTB write.
; X positive toggles H first from 11, Y positive toggles VQ first.
axis    macro delta,signbit,overflow,primary,quad,forward,reverse
        local skip,positive,choose
        btfsc buttons,overflow
        goto skip
        movf delta,f
        btfsc STATUS,Z
        goto skip
        movlw forward
        btfss buttons,signbit
        goto positive
        incf delta,f
        movlw reverse
        goto choose
positive
        decf delta,f
choose
        btfsc pins,primary
        xorlw (forward | reverse)
        btfsc pins,quad
        xorlw (forward | reverse)
        iorwf stepmask,f
skip
        endm

motion
        movlw 0x43
        iorwf pins,f
        btfsc buttons,0
        bcf pins,6
        btfsc buttons,1
        bcf pins,0
        ifdef WHEEL
        clrf middle
        btfsc buttons,2
        bsf middle,6
        else
        btfsc buttons,2
        bcf pins,1
        endif
        movf pins,w
        movwf PORTB
next_step
        clrf stepmask
        axis dx,4,6,4,2,0x10,0x04
        axis dy,5,7,5,3,0x08,0x20
        movf stepmask,f
        btfsc STATUS,Z
        return
        call pause_step
        movf stepmask,w
        xorwf pins,f
        movf pins,w
        movwf PORTB
        goto next_step

        ifdef WHEEL
        include "tankmouse.inc"
        endif
        end
