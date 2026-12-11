; main.asm - wires the full LeNet-5-shaped pipeline together:
;   C1 (conv 1->6, 5x5) -> S2 (pool) -> C3 (conv 6->16, 5x5) -> S4 (pool)
;   -> FC5 (400->120, ReLU) -> FC6 (120->10) -> argmax
;
; Loads the trained weights (data\weights.bin) and the 10 MNIST test images
; + labels exported by export_bin.py, runs every image through the network,
; and prints label vs. prediction for each one.
;
; Output files:
;   data\asm_layers.bin      every layer's output for every image, in the
;                            same order as golden_i.bin (c1,s2,c3,s4,fc5,fc6
;                            = 8010 floats per image, 10 images back to back).
;                            compare_golden.ps1 checks it against golden_*.bin.
;   data\pipeline_result.bin the 10 predicted classes (DWORD each)
;   data\benchmark_result.bin per-layer cycle counts of the LAST image
;
; The C1/S2/C3/S4/FC5/FC6 buffers below are declared back to back in that
; order, matching the golden layout, but they are still written one by one
; so the file format does not depend on the assembler's data layout.

INCLUDE Irvine32.inc
INCLUDE common.inc

.586                    ; RDTSC needs Pentium mode; Irvine32.inc alone
                         ; leaves the processor level too low for it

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

NUM_IMAGES EQU 10
IMG_BYTES  EQU 1024*4   ; one 1x32x32 REAL4 image

.data
weightsFile BYTE "data\weights.bin", 0
imagesFile  BYTE "data\test_images.bin", 0
labelsFile  BYTE "data\test_labels.bin", 0
blob        REAL4 51902 DUP(?)         ; whole weights+biases blob
images      REAL4 NUM_IMAGES*1024 DUP(?) ; 10 images, 32x32 each, [0,1]
labels      DWORD NUM_IMAGES DUP(?)    ; true digit of each image (int32)
preds       DWORD NUM_IMAGES DUP(?)    ; predicted digit of each image
bytesRead   DWORD ?

imgIdx      DWORD ?                    ; which image is being processed
curImg      DWORD ?                    ; address of images[imgIdx]
numCorrect  DWORD 0

c1out       REAL4 4704 DUP(?)           ; 6x28x28
s2out       REAL4 1176 DUP(?)           ; 6x14x14
c3out       REAL4 1600 DUP(?)           ; 16x10x10
s4out       REAL4  400 DUP(?)           ; 16x5x5 (== FC5 input, already flat)
fc5out      REAL4  120 DUP(?)
fc6out      REAL4   10 DUP(?)

bestIdx     DWORD 0
bestVal     REAL4 0.0

; ---- RDTSC benchmarking: capture start/end around each stage, keep only
; the low 32 bits of the 64-bit delta (still a proper 64-bit subtract, so
; a wraparound mid-stage is handled correctly; the high dword is dropped
; because every stage here finishes in far fewer than 2^32 cycles -- would
; need to switch to 64-bit accumulation if that stopped being true) ----
startLo     DWORD ?
startHi     DWORD ?
cycleC1     DWORD ?
cycleS2     DWORD ?
cycleC3     DWORD ?
cycleS4     DWORD ?
cycleFC5    DWORD ?
cycleFC6    DWORD ?

msgLoadFail BYTE "Failed to load ", 0
msgNewline  BYTE 0dh, 0ah, 0
msgImg      BYTE "Image ", 0
msgLabel    BYTE ": label=", 0
msgPred     BYTE "  pred=", 0
msgOK       BYTE "  OK", 0dh, 0ah, 0
msgWrong    BYTE "  WRONG", 0dh, 0ah, 0
msgAcc      BYTE "Correct: ", 0
msgOf       BYTE " / 10", 0dh, 0ah, 0dh, 0ah, 0
msgCycHdr   BYTE "Cycles per layer (last image):", 0dh, 0ah, 0
msgC1       BYTE "C1  (conv 1->6)    : ", 0
msgS2       BYTE "S2  (pool)         : ", 0
msgC3       BYTE "C3  (conv 6->16)   : ", 0
msgS4       BYTE "S4  (pool)         : ", 0
msgFC5      BYTE "FC5 (gemv+relu)    : ", 0
msgFC6      BYTE "FC6 (gemv)         : ", 0
msgCycles   BYTE " cycles", 0dh, 0ah, 0

layersName  BYTE "data\asm_layers.bin", 0
outName     BYTE "data\pipeline_result.bin", 0
benchName   BYTE "data\benchmark_result.bin", 0
layersHandle DWORD ?
outHandle   DWORD ?
written     DWORD ?

.code
main PROC
    ; ---- load weights, test images and labels ----
    INVOKE ReadFloatBuffer, ADDR weightsFile, ADDR blob, BLOB_BYTES, ADDR bytesRead
    mov edx, OFFSET weightsFile
    cmp eax, 0
    je  load_fail
    INVOKE ReadFloatBuffer, ADDR imagesFile, ADDR images, \
        NUM_IMAGES*IMG_BYTES, ADDR bytesRead
    mov edx, OFFSET imagesFile
    cmp eax, 0
    je  load_fail
    INVOKE ReadFloatBuffer, ADDR labelsFile, ADDR labels, \
        NUM_IMAGES*4, ADDR bytesRead
    mov edx, OFFSET labelsFile
    cmp eax, 0
    je  load_fail

    INVOKE CreateFileA, ADDR layersName, GENERIC_WRITE, 0, NULL, \
        CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov layersHandle, eax

    mov imgIdx, 0
image_loop:
    cmp imgIdx, NUM_IMAGES
    jge image_done
    mov eax, imgIdx
    imul eax, IMG_BYTES
    add eax, OFFSET images
    mov curImg, eax                 ; curImg = &images[imgIdx]

    ; ---- C1: 1x32x32 -> 6x28x28 ----
    rdtsc
    mov startLo, eax
    mov startHi, edx
    INVOKE Conv2DBiasRelu, curImg, 1, 32, 32, \
        OFFSET blob + C1W_OFS, OFFSET blob + C1B_OFS, 5, ADDR c1out, 6
    rdtsc
    sub eax, startLo
    sbb edx, startHi
    mov cycleC1, eax

    ; ---- S2: 6x28x28 -> 6x14x14 (pool each of the 6 channels) ----
    rdtsc
    mov startLo, eax
    mov startHi, edx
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
    rdtsc
    sub eax, startLo
    sbb edx, startHi
    mov cycleS2, eax

    ; ---- C3: 6x14x14 -> 16x10x10 ----
    rdtsc
    mov startLo, eax
    mov startHi, edx
    INVOKE Conv2DBiasRelu, ADDR s2out, 6, 14, 14, \
        OFFSET blob + C3W_OFS, OFFSET blob + C3B_OFS, 5, ADDR c3out, 16
    rdtsc
    sub eax, startLo
    sbb edx, startHi
    mov cycleC3, eax

    ; ---- S4: 16x10x10 -> 16x5x5 ----
    rdtsc
    mov startLo, eax
    mov startHi, edx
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
    rdtsc
    sub eax, startLo
    sbb edx, startHi
    mov cycleS4, eax

    ; ---- FC5: 400 -> 120, ReLU (s4out is already a flat 400-float vector) ----
    rdtsc
    mov startLo, eax
    mov startHi, edx
    INVOKE GemvForward, OFFSET blob + FC5W_OFS, ADDR s4out, \
        OFFSET blob + FC5B_OFS, ADDR fc5out, 400, 120
    INVOKE ReluInPlace, ADDR fc5out, 120
    rdtsc
    sub eax, startLo
    sbb edx, startHi
    mov cycleFC5, eax

    ; ---- FC6: 120 -> 10, no ReLU (raw class scores) ----
    rdtsc
    mov startLo, eax
    mov startHi, edx
    INVOKE GemvForward, OFFSET blob + FC6W_OFS, ADDR fc5out, \
        OFFSET blob + FC6B_OFS, ADDR fc6out, 120, 10
    rdtsc
    sub eax, startLo
    sbb edx, startHi
    mov cycleFC6, eax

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
    mov bestIdx, ebx
    mov esi, imgIdx
    mov preds[esi*4], ebx

    ; ---- dump this image's layer outputs (golden_i.bin order) ----
    INVOKE WriteFile, layersHandle, ADDR c1out,  SIZEOF c1out,  ADDR written, NULL
    INVOKE WriteFile, layersHandle, ADDR s2out,  SIZEOF s2out,  ADDR written, NULL
    INVOKE WriteFile, layersHandle, ADDR c3out,  SIZEOF c3out,  ADDR written, NULL
    INVOKE WriteFile, layersHandle, ADDR s4out,  SIZEOF s4out,  ADDR written, NULL
    INVOKE WriteFile, layersHandle, ADDR fc5out, SIZEOF fc5out, ADDR written, NULL
    INVOKE WriteFile, layersHandle, ADDR fc6out, SIZEOF fc6out, ADDR written, NULL

    ; ---- print "Image i: label=L  pred=P  OK/WRONG" ----
    mov edx, OFFSET msgImg
    call WriteString
    mov eax, imgIdx
    call WriteDec
    mov edx, OFFSET msgLabel
    call WriteString
    mov esi, imgIdx
    mov eax, labels[esi*4]
    call WriteDec
    mov edx, OFFSET msgPred
    call WriteString
    mov eax, bestIdx
    call WriteDec
    mov eax, labels[esi*4]
    cmp eax, bestIdx
    jne print_wrong
    inc numCorrect
    mov edx, OFFSET msgOK
    jmp print_verdict
print_wrong:
    mov edx, OFFSET msgWrong
print_verdict:
    call WriteString

    inc imgIdx
    jmp image_loop

image_done:
    INVOKE CloseHandle, layersHandle

    mov edx, OFFSET msgAcc
    call WriteString
    mov eax, numCorrect
    call WriteDec
    mov edx, OFFSET msgOf
    call WriteString

    ; ---- write the 10 predicted classes ----
    INVOKE CreateFileA, ADDR outName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR preds, SIZEOF preds, ADDR written, NULL
    INVOKE CloseHandle, outHandle

    ; ---- print the per-layer cycle table (visible from a real terminal;
    ; see io_test.asm's notes on WriteConsoleA under redirection) ----
    mov edx, OFFSET msgCycHdr
    call WriteString

    mov edx, OFFSET msgC1
    call WriteString
    mov eax, cycleC1
    call WriteDec
    mov edx, OFFSET msgCycles
    call WriteString

    mov edx, OFFSET msgS2
    call WriteString
    mov eax, cycleS2
    call WriteDec
    mov edx, OFFSET msgCycles
    call WriteString

    mov edx, OFFSET msgC3
    call WriteString
    mov eax, cycleC3
    call WriteDec
    mov edx, OFFSET msgCycles
    call WriteString

    mov edx, OFFSET msgS4
    call WriteString
    mov eax, cycleS4
    call WriteDec
    mov edx, OFFSET msgCycles
    call WriteString

    mov edx, OFFSET msgFC5
    call WriteString
    mov eax, cycleFC5
    call WriteDec
    mov edx, OFFSET msgCycles
    call WriteString

    mov edx, OFFSET msgFC6
    call WriteString
    mov eax, cycleFC6
    call WriteDec
    mov edx, OFFSET msgCycles
    call WriteString

    ; ---- also write the 6 cycle counts to a file for automated checking ----
    INVOKE CreateFileA, ADDR benchName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR cycleC1, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR cycleS2, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR cycleC3, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR cycleS4, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR cycleFC5, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR cycleFC6, 4, ADDR written, NULL
    INVOKE CloseHandle, outHandle
    jmp pipeline_end

load_fail:                          ; EDX = name of the file that failed
    push edx
    mov edx, OFFSET msgLoadFail
    call WriteString
    pop edx
    call WriteString
    mov edx, OFFSET msgNewline
    call WriteString

pipeline_end:
    exit
main ENDP
END main
