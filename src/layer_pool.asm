; layer_pool.asm - 2x2 max pooling, stride 2, single channel per call.
;
; MASM 6.11 does not assemble fcomi/fcomip (verified -- they're Pentium
; Pro-era). Max2ST below uses the classic fcom + fnstsw ax + sahf +
; conditional fxch idiom instead, which this toolchain does accept.

INCLUDE Irvine32.inc
INCLUDE common.inc

.code

; Compares ST(0) and ST(1); on return ST(0) = max(original ST0, ST1) and
; the stack has shrunk by one (the smaller value is discarded). Private
; helper, only called from within this module, so no PROTO/PUBLIC needed.
Max2ST PROC
    ; fnstsw ax below clobbers EAX's low 16 bits -- push/pop it so callers
    ; can keep a live index in eax across a `call Max2ST` (found the hard
    ; way: MaxPool2x2 was corrupting its saved array index this way and
    ; crashing with an access violation until this was added).
    push eax
    fcom st(1)
    fnstsw ax
    sahf
    jbe mx_skip      ; ST(0) <= ST(1): ST(1) already holds the max
    fxch st(1)        ; ST(0) > ST(1): swap so the max ends up in ST(0)
mx_skip:
    fstp st(0)         ; discard whichever is now on top (the loser)
    pop eax
    ret
Max2ST ENDP

MaxPool2x2 PROC USES eax ebx ecx edx esi edi,
    pIn:PTR REAL4,
    inW:DWORD,
    pOut:PTR REAL4,
    outH:DWORD,
    outW:DWORD

    mov edi, 0                  ; edi = output row oy
mp_oy:
    cmp edi, outH
    jge mp_done
    mov ebx, 0                  ; ebx = output col ox
mp_ox:
    cmp ebx, outW
    jge mp_oy_next

    ; top-left input index = (2*oy)*inW + 2*ox
    mov eax, edi
    shl eax, 1
    imul eax, inW
    mov ecx, ebx
    shl ecx, 1
    add eax, ecx                ; eax = top-left element index

    mov esi, pIn
    fld REAL4 PTR [esi + eax*4]         ; top-left
    fld REAL4 PTR [esi + eax*4 + 4]     ; top-right
    call Max2ST

    mov edx, eax
    add edx, inW                        ; bottom row index
    fld REAL4 PTR [esi + edx*4]         ; bottom-left
    call Max2ST
    fld REAL4 PTR [esi + edx*4 + 4]     ; bottom-right
    call Max2ST

    mov edx, pOut
    mov ecx, edi
    imul ecx, outW
    add ecx, ebx
    fstp REAL4 PTR [edx + ecx*4]

    inc ebx
    jmp mp_ox
mp_oy_next:
    inc edi
    jmp mp_oy
mp_done:
    ret
MaxPool2x2 ENDP

END
