; io_test.asm
; W1 milestone: prove Win32 file I/O + x87 float load/add + Irvine32 console
; output all work together in this toolchain, using dummy binary data (no
; real weights.bin needed yet). See ../../FinalProject_Plan.md.
;
; NOTE: Irvine32's WriteString/WriteDec/WriteFloat call WriteConsoleA
; directly, which only works against a REAL console. When this .exe is run
; through an automated/redirected shell (e.g. an agent's tool, `foo.exe >
; out.txt`), WriteConsoleA silently does nothing -- no crash, no output,
; exit code 0. So this program ALSO writes its result to a plain binary
; file via WriteFile (which works fine under redirection), so correctness
; can be checked programmatically instead of by eyeballing console text.
; Run it from a real terminal window to see the console output too.

INCLUDE Irvine32.inc

main EQU start@0

.data
; Paths are relative to the process's current working directory at run
; time (NOT relative to this source file) -- these assume you run the
; .exe from FinalProject\ as `.\build\io_test.exe` (see build.bat).
fileName    BYTE "data\test_data.bin", 0
outName     BYTE "data\result.bin", 0
fileHandle  DWORD ?
outHandle   DWORD ?
bytesRead   DWORD ?
bytesWritten DWORD ?
buffer      REAL4 5 DUP(?)      ; 5 float32 values = 20 bytes
sumVal      REAL4 ?

; result.bin layout (12 bytes): status DWORD, bytesRead DWORD, sum REAL4
; status: 0 = ok, 1 = open failed, 2 = read failed
result      DWORD 1              ; status, default = "open failed"
resultBytes DWORD 0
resultSum   REAL4 0.0

msgOpenErr  BYTE "Failed to open file", 0dh, 0ah, 0
msgReadErr  BYTE "Failed to read file", 0dh, 0ah, 0
msgBytes    BYTE "Bytes read: ", 0
msgVal      BYTE "  value = ", 0
msgSum      BYTE "  sum    = ", 0

.code
main PROC
    ; --- Open file ---
    INVOKE CreateFileA, ADDR fileName, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL
    cmp eax, INVALID_HANDLE_VALUE
    je  openFailed
    mov fileHandle, eax

    ; --- Read file into buffer ---
    INVOKE ReadFile, fileHandle, ADDR buffer, SIZEOF buffer, ADDR bytesRead, NULL
    cmp eax, 0
    je  readFailed

    INVOKE CloseHandle, fileHandle
    mov result, 0                  ; status = ok
    mov eax, bytesRead
    mov resultBytes, eax

    ; --- Print bytes read ---
    mov edx, OFFSET msgBytes
    call WriteString
    mov eax, bytesRead
    call WriteDec
    call Crlf

    ; --- Pass 1: accumulate sum via x87, independent of any library call's
    ; FPU-stack behaviour (round-trips through memory each step, so it
    ; can't be corrupted by however WriteFloat treats ST(0) below) ---
    mov sumVal, 0                   ; REAL4 0.0 is all-zero bits
    mov esi, 0
    mov ecx, 5
sumLoop:
    fld  sumVal
    fadd REAL4 PTR [buffer + esi]
    fstp sumVal
    add  esi, 4
    loop sumLoop
    mov eax, sumVal
    mov resultSum, eax

    ; --- Pass 2: print each value + the sum. Each iteration only pushes
    ; what it needs; we never rely on what WriteFloat leaves on the FPU
    ; stack afterwards, so its (undocumented, to us) pop behaviour can't
    ; break anything here. ---
    mov esi, 0
    mov ecx, 5
printLoop:
    mov edx, OFFSET msgVal
    call WriteString
    fld REAL4 PTR [buffer + esi]
    call WriteFloat
    call Crlf
    add esi, 4
    loop printLoop

    mov edx, OFFSET msgSum
    call WriteString
    fld sumVal
    call WriteFloat
    call Crlf

    jmp writeResult

openFailed:
    mov edx, OFFSET msgOpenErr
    call WriteString
    mov result, 1
    jmp writeResult

readFailed:
    mov edx, OFFSET msgReadErr
    call WriteString
    mov result, 2

writeResult:
    INVOKE CreateFileA, ADDR outName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    cmp eax, INVALID_HANDLE_VALUE
    je  done
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR result, 12, ADDR bytesWritten, NULL
    INVOKE CloseHandle, outHandle

done:
    exit
main ENDP
END main
