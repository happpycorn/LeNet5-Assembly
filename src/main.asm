; LeNet inference shared by the double-click demo and the GUI.
; The demo reads digit.bin. The GUI sends one 32x32 float frame at a time
; through stdin and receives the ten FC6 scores through stdout.
; Benchmark workers also return six QPC durations after those scores.

INCLUDE Irvine32.inc
INCLUDE common.inc

main EQU start@0
GetEnvironmentVariableA PROTO, lpName:PTR BYTE, lpBuffer:PTR BYTE, nSize:DWORD
GetModuleFileNameW PROTO, hModule:DWORD, lpFilename:PTR WORD, nSize:DWORD
SetCurrentDirectoryW PROTO, lpPathName:PTR WORD
QueryPerformanceCounter PROTO, lpPerformanceCount:PTR QWORD
SetRecognizerDirectory PROTO
FinishDemo PROTO, exitStatus:DWORD
RunWorker PROTO
RunInference PROTO, pImage:PTR REAL4
WriteProbabilities PROTO, outputHandle:DWORD, winner:DWORD

; Byte offsets in the float32 weights blob.
C1W_OFS EQU 0
C1B_OFS EQU 600
C3W_OFS EQU 624
C3B_OFS EQU 10224
FC5W_OFS EQU 10288
FC5B_OFS EQU 202288
FC6W_OFS EQU 202768
FC6B_OFS EQU 207568
BLOB_BYTES EQU 207608
IMG_BYTES EQU 1024*4

.data
workerEnv    BYTE "LENET_GUI_WORKER", 0
workerMode   DWORD ?
benchmarkEnv BYTE "LENET_BENCHMARK", 0
benchmarkMode DWORD 0
benchmarkStart QWORD ?
benchmarkEnd QWORD ?
layerTicks   DWORD 6 DUP(?)
weightsFile  BYTE "..\data\weights.bin", 0
digitFile    BYTE "digit.bin", 0
directoryName BYTE "the demo directory", 0
exePath      WORD 1024 DUP(?)
digitImage   REAL4 1024 DUP(?)
blob         REAL4 51902 DUP(?)
bytesRead    DWORD ?
written      DWORD ?

demoResult   BYTE "Predicted digit: "
demoDigit    BYTE "0", 0dh, 0ah
DEMO_RESULT_BYTES EQU $ - demoResult
probabilityHeader BYTE 0dh, 0ah, "Class probabilities (softmax):", 0dh, 0ah
probabilityFormat BYTE "  %u: %3u.%04u%%", 0dh, 0ah, 0
probabilityLine BYTE 32 DUP(?)
percentScale SDWORD 1000000
exitPrompt   BYTE 0dh, 0ah, "Press Enter to close.", 0dh, 0ah
pauseBuffer  BYTE 32 DUP(?)
msgLoadFail  BYTE "Failed to load ", 0

c1out        REAL4 4704 DUP(?)
s2out        REAL4 1176 DUP(?)
c3out        REAL4 1600 DUP(?)
s4out        REAL4 400 DUP(?)
fc5out       REAL4 120 DUP(?)
fc6out       REAL4 10 DUP(?)

.code
BeginTiming MACRO
    LOCAL skipTiming
    cmp benchmarkMode, 0
    je skipTiming
    INVOKE QueryPerformanceCounter, ADDR benchmarkStart
skipTiming:
ENDM

EndTiming MACRO layerIndex
    LOCAL skipTiming
    cmp benchmarkMode, 0
    je skipTiming
    INVOKE QueryPerformanceCounter, ADDR benchmarkEnd
    ; Each layer takes less than 2^32 QPC ticks.
    mov eax, DWORD PTR benchmarkEnd
    sub eax, DWORD PTR benchmarkStart
    mov layerTicks[layerIndex*4], eax
skipTiming:
ENDM

main PROC
    LOCAL demoOutput:DWORD
    LOCAL winningDigit:DWORD

    INVOKE GetEnvironmentVariableA, ADDR workerEnv, NULL, 0
    mov workerMode, eax

    INVOKE SetRecognizerDirectory
    mov edx, OFFSET directoryName
    test eax, eax
    jz load_fail

    INVOKE ReadFloatBuffer, ADDR weightsFile, ADDR blob, BLOB_BYTES, ADDR bytesRead
    mov edx, OFFSET weightsFile
    test eax, eax
    jz load_fail

    cmp workerMode, 0
    je run_demo
    INVOKE GetEnvironmentVariableA, ADDR benchmarkEnv, NULL, 0
    mov benchmarkMode, eax
    INVOKE RunWorker
    INVOKE ExitProcess, eax

run_demo:
    INVOKE ReadFloatBuffer, ADDR digitFile, ADDR digitImage, IMG_BYTES, ADDR bytesRead
    mov edx, OFFSET digitFile
    test eax, eax
    jz load_fail

    INVOKE RunInference, ADDR digitImage
    mov winningDigit, eax
    add al, '0'
    mov demoDigit, al
    INVOKE GetStdHandle, STD_OUTPUT_HANDLE
    mov demoOutput, eax
    INVOKE WriteFile, demoOutput, ADDR demoResult, DEMO_RESULT_BYTES, ADDR written, NULL
    test eax, eax
    jz demo_fail
    INVOKE WriteProbabilities, demoOutput, winningDigit
    test eax, eax
    jz demo_fail
    INVOKE FinishDemo, 0

load_fail:                         ; EDX points to the path that failed.
    cmp workerMode, 0
    jne worker_fail
    push edx
    mov edx, OFFSET msgLoadFail
    call WriteString
    pop edx
    call WriteString
    call Crlf
demo_fail:
    INVOKE FinishDemo, 1
worker_fail:
    INVOKE ExitProcess, 1
main ENDP

SetRecognizerDirectory PROC
    ; Resolve sibling project directories relative to the exe.
    INVOKE GetModuleFileNameW, NULL, ADDR exePath, LENGTHOF exePath
    test eax, eax
    jz directory_failed
    cmp eax, LENGTHOF exePath
    jae directory_failed
    mov ecx, eax
find_separator:
    dec ecx
    cmp exePath[ecx*2], '\'
    je change_directory
    test ecx, ecx
    jnz find_separator
directory_failed:
    xor eax, eax
    ret
change_directory:
    mov exePath[ecx*2 + 2], 0
    INVOKE SetCurrentDirectoryW, ADDR exePath
    ret
SetRecognizerDirectory ENDP

FinishDemo PROC, exitStatus:DWORD
    INVOKE GetStdHandle, STD_OUTPUT_HANDLE
    INVOKE WriteFile, eax, ADDR exitPrompt, LENGTHOF exitPrompt, ADDR written, NULL
    INVOKE GetStdHandle, STD_INPUT_HANDLE
    INVOKE ReadFile, eax, ADDR pauseBuffer, SIZEOF pauseBuffer, ADDR bytesRead, NULL
    INVOKE ExitProcess, exitStatus
FinishDemo ENDP

WriteProbabilities PROC USES ebx esi, outputHandle:DWORD, winner:DWORD
    LOCAL exponentials[10]:REAL8
    LOCAL total:REAL8
    LOCAL scaled:DWORD

    ; Softmax uses exp(score - maxScore) so all exponents are nonpositive.
    mov esi, winner
    fldz
    fstp total
    xor ebx, ebx
compute_exponent:
    fld fc6out[ebx*4]
    fsub fc6out[esi*4]
    ; exp(x) = 2^(x * log2(e)). F2XM1 works on the fractional part.
    fldl2e
    fmulp st(1), st(0)
    fld st(0)
    frndint
    fsub st(1), st(0)
    fxch st(1)
    f2xm1
    fld1
    faddp st(1), st(0)
    fscale
    fstp st(1)
    fst exponentials[ebx*8]
    fadd total
    fstp total
    inc ebx
    cmp ebx, 10
    jb compute_exponent

    INVOKE WriteFile, outputHandle, ADDR probabilityHeader, LENGTHOF probabilityHeader, ADDR written, NULL
    test eax, eax
    jz probability_output_failed

    xor ebx, ebx
print_probability:
    ; Round the percentage to four decimal places before formatting.
    fld exponentials[ebx*8]
    fdiv total
    fimul percentScale
    fistp scaled
    mov eax, scaled
    xor edx, edx
    mov ecx, 10000
    div ecx
    INVOKE wsprintf, ADDR probabilityLine, ADDR probabilityFormat, ebx, eax, edx
    INVOKE WriteFile, outputHandle, ADDR probabilityLine, eax, ADDR written, NULL
    test eax, eax
    jz probability_output_failed
    inc ebx
    cmp ebx, 10
    jb print_probability
    mov eax, 1
    ret

probability_output_failed:
    xor eax, eax
    ret
WriteProbabilities ENDP

RunWorker PROC
    LOCAL inputHandle:DWORD
    LOCAL outputHandle:DWORD
    LOCAL frameBytes:DWORD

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
    test eax, eax
    jz input_end
    mov eax, bytesRead
    test eax, eax
    jz input_end
    add frameBytes, eax
    cmp frameBytes, IMG_BYTES
    jb read_frame

    INVOKE RunInference, ADDR digitImage
    INVOKE WriteFile, outputHandle, ADDR fc6out, SIZEOF fc6out, ADDR written, NULL
    test eax, eax
    jz io_failed
    cmp written, SIZEOF fc6out
    jne io_failed
    cmp benchmarkMode, 0
    je next_frame
    INVOKE WriteFile, outputHandle, ADDR layerTicks, SIZEOF layerTicks, ADDR written, NULL
    test eax, eax
    jz io_failed
    cmp written, SIZEOF layerTicks
    jne io_failed
    jmp next_frame

input_end:
    cmp frameBytes, 0
    jne io_failed
    xor eax, eax
    ret
io_failed:
    mov eax, 1
    ret
RunWorker ENDP

RunInference PROC USES ebx esi edi, pImage:PTR REAL4
    ; ---- C1: 1x32x32 -> 6x28x28 ----
    BeginTiming
    INVOKE Conv2DBiasRelu, pImage, 1, 32, 32, \
        OFFSET blob + C1W_OFS, OFFSET blob + C1B_OFS, 5, ADDR c1out, 6
    EndTiming 0

    ; ---- S2: 6x28x28 -> 6x14x14 (pool each of the 6 channels) ----
    BeginTiming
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
    EndTiming 1

    ; ---- C3: 6x14x14 -> 16x10x10 ----
    BeginTiming
    INVOKE Conv2DBiasRelu, ADDR s2out, 6, 14, 14, \
        OFFSET blob + C3W_OFS, OFFSET blob + C3B_OFS, 5, ADDR c3out, 16
    EndTiming 2

    ; ---- S4: 16x10x10 -> 16x5x5 ----
    BeginTiming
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
    EndTiming 3

    ; ---- FC5: 400 -> 120, ReLU (s4out is already a flat 400-float vector) ----
    BeginTiming
    INVOKE GemvForward, OFFSET blob + FC5W_OFS, ADDR s4out, \
        OFFSET blob + FC5B_OFS, ADDR fc5out, 400, 120
    INVOKE ReluInPlace, ADDR fc5out, 120
    EndTiming 4

    ; ---- FC6: 120 -> 10, no ReLU (raw class scores) ----
    BeginTiming
    INVOKE GemvForward, OFFSET blob + FC6W_OFS, ADDR fc5out, \
        OFFSET blob + FC6B_OFS, ADDR fc6out, 120, 10
    EndTiming 5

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
    fstp st(0)
    mov eax, ebx
    ret
RunInference ENDP

END main
