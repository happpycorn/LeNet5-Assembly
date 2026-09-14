; activation.asm - ReLU, shared by FC (layer_gemv.asm) and conv layers.
;
; Deliberately does NOT touch the x87 stack: max(v,0) for IEEE-754 floats
; is just "clear the value if its sign bit is set" (ties into: 0.0's bit
; pattern is all-zero, so writing 0 as a DWORD *is* writing 0.0). This
; sidesteps needing any float compare here at all -- no fcom/fnstsw/sahf,
; no risk of the fcomi trap, just an integer AND/test on the raw bits.

INCLUDE Irvine32.inc
INCLUDE common.inc

.code

ReluInPlace PROC USES eax ecx edx,
    pVec:PTR REAL4,
    count:DWORD

    mov edx, pVec
    mov ecx, 0
relu_loop:
    cmp ecx, count
    jge relu_done
    mov eax, [edx + ecx*4]
    test eax, 80000000h        ; sign bit of the float's raw bits
    jz  relu_next               ; non-negative (or +0.0) -> leave as is
    mov DWORD PTR [edx + ecx*4], 0   ; negative -> clamp to 0.0
relu_next:
    inc ecx
    jmp relu_loop
relu_done:
    ret
ReluInPlace ENDP

END
