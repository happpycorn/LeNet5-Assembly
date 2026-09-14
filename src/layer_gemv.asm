; layer_gemv.asm - fully-connected layer: y = W*x + b (matrix-vector
; multiply-add), scalar x87. W is outDim x inDim, row-major (row i = the
; weights feeding output neuron i). Correctness first; unrolling/scheduling
; tricks for the benchmark chapter come later once this is proven right.

INCLUDE Irvine32.inc
INCLUDE common.inc

.code

GemvForward PROC USES eax ebx ecx edx esi edi,
    pWeights:PTR REAL4,
    pInput:PTR REAL4,
    pBias:PTR REAL4,
    pOutput:PTR REAL4,
    inDim:DWORD,
    outDim:DWORD

    mov esi, pWeights          ; esi = start of the current output row
    mov edi, 0                 ; edi = output neuron index i

gemv_outer:
    cmp edi, outDim
    jge gemv_done

    fldz                        ; ST(0) = running dot-product accumulator
    mov ebx, 0                  ; ebx = input index j
gemv_inner:
    cmp ebx, inDim
    jge gemv_inner_done
    mov edx, pInput
    fld  REAL4 PTR [esi + ebx*4]
    fmul REAL4 PTR [edx + ebx*4]
    faddp st(1), st(0)
    inc ebx
    jmp gemv_inner
gemv_inner_done:

    mov edx, pBias
    fadd REAL4 PTR [edx + edi*4]

    mov edx, pOutput
    fstp REAL4 PTR [edx + edi*4]

    mov eax, inDim
    shl eax, 2                  ; inDim * 4 bytes = one row's width
    add esi, eax                ; advance to next weight row
    inc edi
    jmp gemv_outer

gemv_done:
    ret
GemvForward ENDP

END
