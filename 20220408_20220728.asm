; 22344 Microprocessors - Building Lift Controller, Phase 1
; Student A: 20220408   Student B: 20220728

#make_COM#
org 100h

FLOORS           equ 4
TRAVEL_MS        equ 600
DWELL_MS         equ 1000
DIR_IDLE         equ 0
DIR_UP           equ 1
DIR_DOWN         equ 2
IDLE_TIE         equ DIR_UP
TRIP_LOG_RAM_BASE equ 10000h           ; Physical address for Phase 2

INPUT_LIMIT      equ 16
LOG_LIMIT        equ 999              ; Largest three-digit arrival number
LOG_SIZE         equ 14               ; 11 characters, CR/LF and DOS terminator
RECENT_LIMIT     equ 10

    jmp start

requests        db FLOORS dup (0)
car_floor       db 0
car_direction   db DIR_IDLE
floor_total     dw 0
arrival_total   dw 0
log_end         dw 0

; DOS reserves room for Enter. A 17th character makes overflow detectable.
input_buffer    db INPUT_LIMIT + 2, 0, (INPUT_LIMIT + 2) dup (0)
log_line        db 'A00 DU N000', 13, 10, '$'
trip_log        db (LOG_LIMIT * LOG_SIZE) dup (0)

heading         db 'LIFT CONTROLLER   -   4 FLOORS', 13, 10, '$'
team            db 'Team: 20220408, 20220728', 13, 10, '$'
row_start       db '   [$'
row_car         db '   <== CAR$'
row_pending     db '   *$'
direction_text  db 'Direction: $'
idle_text       db 'idle        $'
up_text         db 'UP          $'
down_text       db 'DOWN        $'
arrivals_text   db 'Arrivals: $'
input_prompt    db 'Enter requested floors (0-3, max 16): $'
bad_floor       db 'Rejected: floor $'
bad_floor_end   db ' does not exist in this building.', 13, 10, '$'
bad_character   db 'Rejected: use digits 0-3 only.', 13, 10, '$'
bad_length      db 'Rejected: enter at most 16 digits.', 13, 10, '$'
log_full        db 'Rejected: this batch would exceed 999 logged arrivals.', 13, 10, '$'
served_text     db 'All requests served.', 13, 10, 'Floors travelled: $'
total_gap       db '      $'
exit_prompt     db 'Press N for new requests, any other key to exit...$'
line_break      db 13, 10, '$'

start:
    push cs
    pop ds
    push cs
    pop es
    cld
    mov ax, offset trip_log
    mov [log_end], ax

new_batch:
    mov al, 1
    call SHOW_BUILDING
    call READ_REQUESTS

choose_target:
    call NEXT_FLOOR
    mov [car_direction], dl
    cmp dl, DIR_IDLE
    je batch_done

travel:
    call MOVE_ONE_FLOOR               ; AL stays the target across each step.
    cmp al, [car_floor]
    jne travel
    call ON_ARRIVAL
    jmp choose_target

batch_done:
    xor ax, ax
    call SHOW_BUILDING
    mov dx, offset served_text
    call PUT_TEXT
    mov ax, [floor_total]
    call PRINT_WORD
    mov dx, offset total_gap
    call PUT_TEXT
    mov dx, offset arrivals_text
    call PUT_TEXT
    mov ax, [arrival_total]
    call PRINT_WORD
    call NEWLINE
    call NEWLINE
    mov dx, offset exit_prompt
    call PUT_TEXT
    xor ah, ah
    int 16h
    cmp al, 'N'
    jne exit_program
    jmp new_batch

exit_program:
    call NEWLINE
    call NEWLINE
    mov si, offset trip_log
    call PRINT_LOG
    mov ax, 4C00h
    int 21h

; Reads a batch with the car stopped and the request table empty.
; Preserves general registers. The direction and counters stay as they were.
READ_REQUESTS proc near
    push ax
    push bx
    push cx
    push dx
    push si
    push di

read_again:
    mov dx, offset input_prompt
    call PUT_TEXT
    mov byte ptr [input_buffer+1], 0
    mov dx, offset input_buffer
    mov ah, 0Ah
    int 21h
    call NEWLINE
    xor cx, cx
    mov cl, [input_buffer+1]
    jcxz read_again
    cmp cl, INPUT_LIMIT
    jbe validate_input
    call NEWLINE
    mov dx, offset bad_length
    call PUT_TEXT
    jmp read_again

validate_input:
    mov si, offset input_buffer + 2
validate_digit:
    mov al, [si]
    cmp al, '0'
    jb reject_character
    cmp al, '9'
    ja reject_character
    cmp al, '0' + FLOORS
    jae reject_floor
    inc si
    loop validate_digit
    jmp mark_requests

reject_character:
    call NEWLINE
    mov dx, offset bad_character
    call PUT_TEXT
    jmp read_again

reject_floor:
    call NEWLINE
    mov dx, offset bad_floor
    call PUT_TEXT
    mov dl, al
    call PUT_CHAR
    mov dx, offset bad_floor_end
    call PUT_TEXT
    jmp read_again

mark_requests:
    mov si, offset input_buffer + 2
    mov cl, [input_buffer+1]
    xor bx, bx
    xor di, di
mark_digit:
    mov bl, [si]
    sub bl, '0'
    cmp bl, [car_floor]
    je next_digit
    cmp byte ptr [requests+bx], 0
    jne next_digit
    mov byte ptr [requests+bx], 1
    inc di
next_digit:
    inc si
    loop mark_digit

    add di, [arrival_total]
    cmp di, LOG_LIMIT
    jbe read_done

    ; The whole batch must fit in the three-digit log.
    mov bx, FLOORS - 1
undo_batch:
    mov byte ptr [requests+bx], 0
    dec bx
    jns undo_batch
    call NEWLINE
    mov dx, offset log_full
    call PUT_TEXT
    jmp read_again

read_done:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
READ_REQUESTS endp

; Returns AL = target floor, DL = direction. Idle returns the current floor.
; Only AL, DL and flags change. Uses controller data without console calls.
NEXT_FLOOR proc near
    push bx
    push cx

    mov al, [car_floor]
    xor bx, bx
    mov bl, al
    mov cx, 0FFFFh                    ; CH above, CL below. FF means absent.

scan_above:
    inc bl
    cmp bl, FLOORS
    jae scan_below_start
    cmp byte ptr [requests+bx], 0
    je scan_above
    mov ch, bl

scan_below_start:
    mov bl, al
scan_below:
    dec bl
    js choose_direction
    cmp byte ptr [requests+bx], 0
    je scan_below
    mov cl, bl

choose_direction:
    cmp ch, 0FFh
    jne have_above
    cmp cl, 0FFh
    jne select_down
    mov dl, DIR_IDLE
    jmp next_done

have_above:
    cmp cl, 0FFh
    je select_up
    cmp byte ptr [car_direction], DIR_UP
    je select_up
    cmp byte ptr [car_direction], DIR_DOWN
    je select_down

    mov bl, ch
    sub bl, al                       ; Distance up
    mov bh, al
    sub bh, cl                       ; Distance down
    cmp bl, bh
    jb select_up
    ja select_down
    mov dl, IDLE_TIE
    cmp dl, DIR_UP
    je select_up

select_down:
    mov al, cl
    mov dl, DIR_DOWN
    jmp next_done

select_up:
    mov al, ch
    mov dl, DIR_UP
next_done:
    pop cx
    pop bx
    ret
NEXT_FLOOR endp

; Called with a moving direction. Preserves registers, including AL's target.
MOVE_ONE_FLOOR proc near
    push ax
    cmp byte ptr [car_direction], DIR_UP
    jne step_down
    inc byte ptr [car_floor]
    jmp step_taken
step_down:
    dec byte ptr [car_floor]
step_taken:
    inc word ptr [floor_total]
    xor ax, ax
    call SHOW_BUILDING
    mov ax, TRAVEL_MS
    call DELAY_MS
    pop ax
    ret
MOVE_ONE_FLOOR endp

; Called at a requested floor. Preserves general registers.
ON_ARRIVAL proc near
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    xor bx, bx
    mov bl, [car_floor]
    mov byte ptr [requests+bx], 0
    mov dl, 7                        ; Console bell
    call PUT_CHAR

    add bl, '0'
    mov [log_line+2], bl
    mov al, 'U'
    cmp byte ptr [car_direction], DIR_UP
    je store_direction
    mov al, 'D'
store_direction:
    mov [log_line+5], al

    inc word ptr [arrival_total]
    mov ax, [arrival_total]
    mov bl, 100
    div bl                           ; AL = hundreds, AH = remainder
    add al, '0'
    mov [log_line+8], al
    mov al, ah
    xor ah, ah
    mov bl, 10
    div bl                           ; AL = tens, AH = units
    add al, '0'
    add ah, '0'
    mov [log_line+9], al
    mov [log_line+10], ah

    mov si, offset log_line
    mov di, [log_end]
    mov cx, LOG_SIZE
    cld
    rep movsb
    mov [log_end], di
    xor ax, ax
    call SHOW_BUILDING
    mov ax, DWELL_MS
    call DELAY_MS

    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
ON_ARRIVAL endp

; AL = 1 for the input screen with team IDs, 0 for other screens.
; Preserves general registers.
SHOW_BUILDING proc near
    push ax
    push bx
    push dx
    push si

    push ax
    mov ax, 0003h                    ; Clear the 80-column text screen.
    int 10h
    pop ax
    mov dx, offset heading
    call PUT_TEXT
    cmp al, 1
    jne show_shaft
    mov dx, offset team
    call PUT_TEXT
show_shaft:
    call NEWLINE
    mov bx, FLOORS - 1
show_floor:
    mov dx, offset row_start
    call PUT_TEXT
    mov dl, bl
    add dl, '0'
    call PUT_CHAR
    mov dl, ']'
    call PUT_CHAR

    cmp bl, [car_floor]
    jne show_pending
    mov dx, offset row_car
    call PUT_TEXT
    jmp finish_row
show_pending:
    cmp byte ptr [requests+bx], 0
    je finish_row
    mov dx, offset row_pending
    call PUT_TEXT
finish_row:
    call NEWLINE
    dec bx
    jns show_floor

    call NEWLINE
    mov dx, offset direction_text
    call PUT_TEXT
    mov dx, offset idle_text
    cmp byte ptr [car_direction], DIR_IDLE
    je show_direction
    mov dx, offset up_text
    cmp byte ptr [car_direction], DIR_UP
    je show_direction
    mov dx, offset down_text
show_direction:
    call PUT_TEXT
    mov dx, offset arrivals_text
    call PUT_TEXT
    mov ax, [arrival_total]
    call PRINT_WORD
    call NEWLINE
    call NEWLINE
    mov si, offset trip_log
    cmp ax, RECENT_LIMIT
    jbe show_recent
    mov si, [log_end]
    sub si, RECENT_LIMIT * LOG_SIZE
show_recent:
    call PRINT_LOG
    cmp word ptr [arrival_total], 0
    je display_done
    call NEWLINE
display_done:
    pop si
    pop dx
    pop bx
    pop ax
    ret
SHOW_BUILDING endp

; AX = milliseconds. Preserves all general registers.
; At 5 MHz, 1 ms is 5000 clocks. Inner LOOP: 292*17 + 5 = 4969.
; MOV CX (4) + 4969 + three NOPs (9) + DEC BX (2) + JNZ (16) = 5000.
; The last JNZ costs 4, saving 12 clocks. For AX > 0, entry and exit
; cost 2*11 + 2 + 3 + 4 + 2*8 + 8 = 55 clocks. Near CALL adds 19.
; Nominal error including CALL is +62 clocks = +12.4 us per call.
DELAY_MS proc near
    push bx
    push cx
    mov bx, ax
    or bx, bx
    jz delay_done
delay_millisecond:
    mov cx, 293
delay_inner:
    loop delay_inner
    nop
    nop
    nop
    dec bx
    jnz delay_millisecond
delay_done:
    pop cx
    pop bx
    ret
DELAY_MS endp

; Prints records from DS:SI to log_end. Changes SI and DX.
PRINT_LOG proc near
print_record:
    cmp si, [log_end]
    jae print_log_done
    mov dx, si
    call PUT_TEXT
    add si, LOG_SIZE
    jmp print_record
print_log_done:
    ret
PRINT_LOG endp

; Prints unsigned AX in decimal without leading zeros. Preserves registers.
PRINT_WORD proc near
    push ax
    push bx
    push cx
    push dx
    mov bx, 10
    xor cx, cx
divide_word:
    xor dx, dx
    div bx
    push dx
    inc cx
    or ax, ax
    jnz divide_word
print_digit:
    pop dx
    add dl, '0'
    call PUT_CHAR
    loop print_digit
    pop dx
    pop cx
    pop bx
    pop ax
    ret
PRINT_WORD endp

; Prints DL, preserving AX.
PUT_CHAR proc near
    push ax
    mov ah, 02h
    int 21h
    pop ax
    ret
PUT_CHAR endp

; Prints the dollar-terminated string at DS:DX, preserving AX.
PUT_TEXT proc near
    push ax
    mov ah, 09h
    int 21h
    pop ax
    ret
PUT_TEXT endp

; Prints CR/LF, preserving DX.
NEWLINE proc near
    push dx
    mov dx, offset line_break
    call PUT_TEXT
    pop dx
    ret
NEWLINE endp

end
