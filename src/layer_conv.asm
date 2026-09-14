; layer_conv.asm - 2D "valid" convolution + bias + ReLU, fused (Ch.3 of
; FinalProject_Plan.md). Dense connections between input/output channels
; (real LeNet-5's C3 uses a sparse connection table; we use full density,
; a standard, well-documented simplification -- see FinalProject_Plan.md).
;
; Correctness first: loop counters live in LOCAL stack slots and every
; address is recomputed from scratch each iteration (no running-pointer
; cleverness yet). That's the thing to optimize later once this is proven
; right -- see the plan's benchmark chapter.

INCLUDE Irvine32.inc
INCLUDE common.inc

.code

Conv2DBiasRelu PROC USES eax ebx ecx edx esi edi,
    pInput:PTR REAL4,       ; inChannels x inH x inW, channel-major
    inChannels:DWORD,
    inH:DWORD,
    inW:DWORD,
    pWeights:PTR REAL4,     ; outChannels x inChannels x kSize x kSize
    pBias:PTR REAL4,        ; outChannels
    kSize:DWORD,
    pOutput:PTR REAL4,      ; outChannels x outH x outW
    outChannels:DWORD

    LOCAL outH:DWORD
    LOCAL outW:DWORD
    LOCAL inChanStride:DWORD    ; inH*inW
    LOCAL outChanStride:DWORD   ; outH*outW
    LOCAL wChanStride:DWORD     ; kSize*kSize
    LOCAL wFilterStride:DWORD   ; inChannels*kSize*kSize
    LOCAL oc:DWORD
    LOCAL oy:DWORD
    LOCAL ox:DWORD
    LOCAL ic:DWORD
    LOCAL ky:DWORD
    LOCAL kx:DWORD

    mov eax, inH
    sub eax, kSize
    add eax, 1
    mov outH, eax

    mov eax, inW
    sub eax, kSize
    add eax, 1
    mov outW, eax

    mov eax, inH
    imul eax, inW
    mov inChanStride, eax

    mov eax, outH
    imul eax, outW
    mov outChanStride, eax

    mov eax, kSize
    imul eax, kSize
    mov wChanStride, eax

    mov eax, inChannels
    imul eax, wChanStride
    mov wFilterStride, eax

    mov oc, 0
oc_loop:
    mov eax, oc
    cmp eax, outChannels
    jge oc_done

    mov oy, 0
oy_loop:
    mov eax, oy
    cmp eax, outH
    jge oy_done

    mov ox, 0
ox_loop:
    mov eax, ox
    cmp eax, outW
    jge ox_done

    fldz                          ; ST(0) = accumulator for this output pixel

    mov ic, 0
ic_loop:
    mov eax, ic
    cmp eax, inChannels
    jge ic_done

    mov ky, 0
ky_loop:
    mov eax, ky
    cmp eax, kSize
    jge ky_done

    mov kx, 0
kx_loop:
    mov eax, kx
    cmp eax, kSize
    jge kx_done

    ; input index = ic*inChanStride + (oy+ky)*inW + (ox+kx)
    mov eax, ic
    imul eax, inChanStride
    mov ebx, oy
    add ebx, ky
    imul ebx, inW
    add eax, ebx
    mov ebx, ox
    add ebx, kx
    add eax, ebx
    mov esi, pInput
    fld REAL4 PTR [esi + eax*4]

    ; weight index = oc*wFilterStride + ic*wChanStride + ky*kSize + kx
    mov eax, oc
    imul eax, wFilterStride
    mov ebx, ic
    imul ebx, wChanStride
    add eax, ebx
    mov ebx, ky
    imul ebx, kSize
    add eax, ebx
    add eax, kx
    mov edx, pWeights
    fmul REAL4 PTR [edx + eax*4]

    faddp st(1), st(0)

    mov eax, kx
    inc eax
    mov kx, eax
    jmp kx_loop
kx_done:
    mov eax, ky
    inc eax
    mov ky, eax
    jmp ky_loop
ky_done:
    mov eax, ic
    inc eax
    mov ic, eax
    jmp ic_loop
ic_done:

    mov eax, oc
    mov edx, pBias
    fadd REAL4 PTR [edx + eax*4]

    ; output index = oc*outChanStride + oy*outW + ox
    mov eax, oc
    imul eax, outChanStride
    mov ebx, oy
    imul ebx, outW
    add eax, ebx
    add eax, ox
    mov edx, pOutput
    fstp REAL4 PTR [edx + eax*4]

    ; fused ReLU: clamp the value we just stored via its sign bit (same
    ; trick as activation.asm -- see that file for why this needs no x87
    ; compare at all)
    mov ebx, [edx + eax*4]
    test ebx, 80000000h
    jz  no_relu
    mov DWORD PTR [edx + eax*4], 0
no_relu:

    mov eax, ox
    inc eax
    mov ox, eax
    jmp ox_loop
ox_done:
    mov eax, oy
    inc eax
    mov oy, eax
    jmp oy_loop
oy_done:
    mov eax, oc
    inc eax
    mov oc, eax
    jmp oc_loop
oc_done:

    ret
Conv2DBiasRelu ENDP

END
