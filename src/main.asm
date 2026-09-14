; main.asm - wires the full LeNet-5-shaped pipeline together:
;   C1 (conv 1->6, 5x5) -> S2 (pool) -> C3 (conv 6->16, 5x5) -> S4 (pool)
;   -> FC5 (400->120, ReLU) -> FC6 (120->10) -> argmax
;
; No real trained weights yet -- data\dummy_weights.bin is a deterministic
; stand-in (see the PowerShell one-liner that generated it) with every
; layer's weights set to a small uniform constant EXCEPT FC6's weight row
; for output class 3, which is boosted. With a uniform all-1.0 input image,
; that makes the entire network's output hand-computable in advance:
; every class should score 18.0 except class 3, which should score 90.0 --
; so this isn't just "does it crash", the expected numbers are known.
; This buys real end-to-end verification of the pipeline wiring (layer
; order, buffer sizes, channel counts all matching up) before real
; weights.bin/golden_outputs exist. See FinalProject_Plan.md and HAP-95.

INCLUDE Irvine32.inc
INCLUDE common.inc

main EQU start@0

; ---- byte offsets of each layer's weights/bias inside the blob ----
C1W_OFS  EQU 0
C1B_OFS  EQU 600        ;  150 floats *4
C3W_OFS  EQU 624         ; +6 floats
C3B_OFS  EQU 10224      ; +2400 floats
FC5W_OFS EQU 10288      ; +16 floats
FC5B_OFS EQU 202288    ; +48000 floats
FC6W_OFS EQU 202768    ; +120 floats
FC6B_OFS EQU 207568    ; +1200 floats
BLOB_BYTES EQU 207608  ; +10 floats

.data
weightsFile BYTE "data\dummy_weights.bin", 0
blob        REAL4 51902 DUP(?)         ; whole weights+biases blob
blobBytes   DWORD ?

image       REAL4 1024 DUP(1.0)         ; 1x32x32, uniform dummy input

c1out       REAL4 4704 DUP(?)           ; 6x28x28
s2out       REAL4 1176 DUP(?)           ; 6x14x14
c3out       REAL4 1600 DUP(?)           ; 16x10x10
s4out       REAL4  400 DUP(?)           ; 16x5x5 (== FC5 input, already flat)
fc5out      REAL4  120 DUP(?)
fc6out      REAL4   10 DUP(?)

bestIdx     DWORD 0
bestVal     REAL4 0.0

loadOk      DWORD ?

outName     BYTE "data\pipeline_result.bin", 0
outHandle   DWORD ?
written     DWORD ?

.code
main PROC
    ; ---- load the weights blob ----
    INVOKE ReadFloatBuffer, ADDR weightsFile, ADDR blob, BLOB_BYTES, ADDR blobBytes
    mov loadOk, eax
    cmp eax, 0
    je  pipeline_abort

    ; ---- C1: 1x32x32 -> 6x28x28 ----
    INVOKE Conv2DBiasRelu, ADDR image, 1, 32, 32, \
        OFFSET blob + C1W_OFS, OFFSET blob + C1B_OFS, 5, ADDR c1out, 6

    ; ---- S2: 6x28x28 -> 6x14x14 (pool each of the 6 channels) ----
    mov edi, 0
s2_loop:
    cmp edi, 6
    jge s2_done
    mov eax, edi
    imul eax, 784           ; 28*28 input elements per channel
    shl eax, 2
    mov esi, OFFSET c1out
    add esi, eax
    mov eax, edi
    imul eax, 196           ; 14*14 output elements per channel
    shl eax, 2
    mov edx, OFFSET s2out
    add edx, eax
    INVOKE MaxPool2x2, esi, 28, edx, 14, 14
    inc edi
    jmp s2_loop
s2_done:

    ; ---- C3: 6x14x14 -> 16x10x10 ----
    INVOKE Conv2DBiasRelu, ADDR s2out, 6, 14, 14, \
        OFFSET blob + C3W_OFS, OFFSET blob + C3B_OFS, 5, ADDR c3out, 16

    ; ---- S4: 16x10x10 -> 16x5x5 ----
    mov edi, 0
s4_loop:
    cmp edi, 16
    jge s4_done
    mov eax, edi
    imul eax, 100            ; 10*10 input elements per channel
    shl eax, 2
    mov esi, OFFSET c3out
    add esi, eax
    mov eax, edi
    imul eax, 25              ; 5*5 output elements per channel
    shl eax, 2
    mov edx, OFFSET s4out
    add edx, eax
    INVOKE MaxPool2x2, esi, 10, edx, 5, 5
    inc edi
    jmp s4_loop
s4_done:

    ; ---- FC5: 400 -> 120, ReLU (s4out is already a flat 400-float vector) ----
    INVOKE GemvForward, OFFSET blob + FC5W_OFS, ADDR s4out, \
        OFFSET blob + FC5B_OFS, ADDR fc5out, 400, 120
    INVOKE ReluInPlace, ADDR fc5out, 120

    ; ---- FC6: 120 -> 10, no ReLU (raw class scores) ----
    INVOKE GemvForward, OFFSET blob + FC6W_OFS, ADDR fc5out, \
        OFFSET blob + FC6B_OFS, ADDR fc6out, 120, 10

    ; ---- argmax over fc6out[0..9] ----
    mov ebx, 0                       ; bestIdx
    fld REAL4 PTR [fc6out]           ; ST0 = bestVal = fc6out[0]
    mov ecx, 1
argmax_loop:
    cmp ecx, 10
    jge argmax_done
    fld REAL4 PTR [fc6out + ecx*4]   ; ST0 = candidate, ST1 = bestVal
    fcom st(1)
    fnstsw ax
    sahf
    jbe argmax_keep
    fstp st(1)                        ; candidate wins -> ST0 = candidate
    mov ebx, ecx
    jmp argmax_continue
argmax_keep:
    fstp st(0)                         ; keep old best, discard candidate
argmax_continue:
    inc ecx
    jmp argmax_loop
argmax_done:
    fstp bestVal
    mov eax, ebx
    mov bestIdx, eax

    ; ---- write results: bestIdx, bestVal, then all 10 raw scores ----
    INVOKE CreateFileA, ADDR outName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR bestIdx, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR bestVal, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR fc6out, SIZEOF fc6out, ADDR written, NULL
    INVOKE CloseHandle, outHandle

pipeline_abort:
    exit
main ENDP
END main
