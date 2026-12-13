; main.asm - wires the full LeNet-5-shaped pipeline together:
;   C1 (conv 1->6, 5x5) -> S2 (pool) -> C3 (conv 6->16, 5x5) -> S4 (pool)
;   -> FC5 (400->120, ReLU) -> FC6 (120->10) -> argmax
;
; The default build verifies 10 labeled MNIST images. The demo build reads
; a single digit.bin and prints its predicted digit. The presentation build
; uses the same inference and keeps its console open for the result.
; The GUI worker reads
; 32x32 float frames from stdin and sends ten raw scores per frame to stdout.
; All three use RunInference.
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
RunInference PROTO, pImage:PTR REAL4
IFDEF PRESENTATION_MODE
GetModuleFileNameW PROTO, hModule:DWORD, lpFilename:PTR WORD, nSize:DWORD
SetCurrentDirectoryW PROTO, lpPathName:PTR WORD
SetPresentationDirectory PROTO
FinishPresentation PROTO, exitStatus:DWORD
ENDIF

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
IFDEF GUI_MODE
weightsFile BYTE "weights.bin", 0
digitImage  REAL4 1024 DUP(?)
inputHandle DWORD ?
outputHandle DWORD ?
frameBytes  DWORD ?
ELSEIFDEF DEMO_MODE
IFDEF PRESENTATION_MODE
weightsFile BYTE "..\FinalProject\data\weights.bin", 0
digitFile   BYTE "..\FinalProject\build\presentation\digit.bin", 0
demoDirectoryName BYTE "the presentation directory", 0
demoExePath WORD 1024 DUP(?)
demoExitPrompt BYTE 0dh, 0ah, "Press Enter to close.", 0dh, 0ah
demoPauseBuffer BYTE 32 DUP(?)
ELSE
weightsFile BYTE "weights.bin", 0
digitFile   BYTE "digit.bin", 0
ENDIF
digitImage  REAL4 1024 DUP(?)
demoResult  BYTE "Predicted digit: "
demoDigit   BYTE "0", 0dh, 0ah
DEMO_RESULT_BYTES EQU $ - demoResult
ELSE
weightsFile BYTE "data\weights.bin", 0
imagesFile  BYTE "data\test_images.bin", 0
labelsFile  BYTE "data\test_labels.bin", 0
images      REAL4 NUM_IMAGES*1024 DUP(?) ; 10 images, 32x32 each, [0,1]
labels      DWORD NUM_IMAGES DUP(?)    ; true digit of each image (int32)
preds       DWORD NUM_IMAGES DUP(?)    ; predicted digit of each image

imgIdx      DWORD ?                    ; which image is being processed
numCorrect  DWORD 0
ENDIF
blob        REAL4 51902 DUP(?)         ; whole weights+biases blob
bytesRead   DWORD ?
written     DWORD ?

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
IFNDEF GUI_MODE
IFNDEF DEMO_MODE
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
ENDIF
ENDIF

.code
main PROC
IFDEF PRESENTATION_MODE
    INVOKE SetPresentationDirectory
    mov edx, OFFSET demoDirectoryName
    test eax, eax
    jz  load_fail
ENDIF
    INVOKE ReadFloatBuffer, ADDR weightsFile, ADDR blob, BLOB_BYTES, ADDR bytesRead
    mov edx, OFFSET weightsFile
    cmp eax, 0
    je  load_fail
IFDEF GUI_MODE
    INVOKE GetStdHandle, STD_INPUT_HANDLE
    mov inputHandle, eax
    INVOKE GetStdHandle, STD_OUTPUT_HANDLE
    mov outputHandle, eax
next_frame:
    mov frameBytes, 0
read_frame:
    mov edx, OFFSET digitImage
    add edx, frameBytes
    mov ecx, IMG_BYTES
    sub ecx, frameBytes
    INVOKE ReadFile, inputHandle, edx, ecx, ADDR bytesRead, NULL
    cmp eax, 0
    je  gui_input_end
    mov eax, bytesRead
    test eax, eax
    jz  gui_input_end
    add frameBytes, eax
    cmp frameBytes, IMG_BYTES
    jb  read_frame

    INVOKE RunInference, ADDR digitImage
    INVOKE WriteFile, outputHandle, ADDR fc6out, SIZEOF fc6out, ADDR written, NULL
    cmp eax, 0
    je  gui_io_fail
    cmp written, SIZEOF fc6out
    jne gui_io_fail
    jmp next_frame
gui_input_end:
    cmp frameBytes, 0
    jne gui_io_fail
    exit
gui_io_fail:
    INVOKE ExitProcess, 1
ELSEIFDEF DEMO_MODE
    INVOKE ReadFloatBuffer, ADDR digitFile, ADDR digitImage, IMG_BYTES, ADDR bytesRead
    mov edx, OFFSET digitFile
    cmp eax, 0
    je  load_fail
    INVOKE RunInference, ADDR digitImage

    mov eax, bestIdx
    add al, '0'
    mov demoDigit, al
    INVOKE GetStdHandle, STD_OUTPUT_HANDLE
    INVOKE WriteFile, eax, ADDR demoResult, DEMO_RESULT_BYTES, ADDR written, NULL
    cmp eax, 0
    je  demo_output_fail
IFDEF PRESENTATION_MODE
    INVOKE FinishPresentation, 0
ELSE
    exit
ENDIF
demo_output_fail:
IFDEF PRESENTATION_MODE
    INVOKE FinishPresentation, 1
ELSE
    INVOKE ExitProcess, 1
ENDIF
ELSE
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
    INVOKE RunInference, eax
    mov eax, bestIdx
    mov esi, imgIdx
    mov preds[esi*4], eax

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
    exit
ENDIF

load_fail:                          ; EDX = name of the file that failed
IFNDEF GUI_MODE
    push edx
    mov edx, OFFSET msgLoadFail
    call WriteString
    pop edx
    call WriteString
    mov edx, OFFSET msgNewline
    call WriteString
ENDIF

IFDEF PRESENTATION_MODE
    INVOKE FinishPresentation, 1
ELSE
    INVOKE ExitProcess, 1
ENDIF
main ENDP

IFDEF PRESENTATION_MODE
SetPresentationDirectory PROC
    ; Resolve project files relative to the exe even when launched elsewhere.
    INVOKE GetModuleFileNameW, NULL, ADDR demoExePath, LENGTHOF demoExePath
    test eax, eax
    jz  demo_directory_failed
    cmp eax, LENGTHOF demoExePath
    jae demo_directory_failed
    mov ecx, eax
find_directory_separator:
    dec ecx
    cmp demoExePath[ecx*2], '\'
    je  change_to_exe_directory
    test ecx, ecx
    jnz find_directory_separator
demo_directory_failed:
    xor eax, eax
    ret

change_to_exe_directory:
    mov demoExePath[ecx*2 + 2], 0
    INVOKE SetCurrentDirectoryW, ADDR demoExePath
    ret
SetPresentationDirectory ENDP

FinishPresentation PROC, exitStatus:DWORD
    INVOKE GetStdHandle, STD_OUTPUT_HANDLE
    INVOKE WriteFile, eax, ADDR demoExitPrompt, LENGTHOF demoExitPrompt, ADDR written, NULL
    INVOKE GetStdHandle, STD_INPUT_HANDLE
    INVOKE ReadFile, eax, ADDR demoPauseBuffer, SIZEOF demoPauseBuffer, ADDR bytesRead, NULL
    INVOKE ExitProcess, exitStatus
FinishPresentation ENDP
ENDIF

RunInference PROC USES ebx esi edi, pImage:PTR REAL4
    ; ---- C1: 1x32x32 -> 6x28x28 ----
    rdtsc
    mov startLo, eax
    mov startHi, edx
    INVOKE Conv2DBiasRelu, pImage, 1, 32, 32, \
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
    ret
RunInference ENDP

END main
