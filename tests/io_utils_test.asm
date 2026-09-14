; io_utils_test.asm - entry-point module that calls ReadFloatBuffer (defined
; in io_utils.asm, a SEPARATE .obj) to prove multi-module assemble+link
; works with this toolchain, and that the success/failure paths both behave.
;
; Case 1: read data\test_data.bin (20 bytes) expecting 20 bytes -> success.
; Case 2: read the same file expecting 99 bytes (wrong size) -> failure.
; Results written to data\io_utils_result.bin: 4 DWORDs
;   [0] case1 return value (expect 1)
;   [1] case1 actual bytes read (expect 20)
;   [2] case2 return value (expect 0)
;   [3] case2 actual bytes read (expect 20, ReadFile still reports it)

INCLUDE Irvine32.inc
INCLUDE common.inc

main EQU start@0

.data
fileName    BYTE "data\test_data.bin", 0
buffer      REAL4 5 DUP(?)
actual1     DWORD ?
actual2     DWORD ?
ret1        DWORD ?
ret2        DWORD ?

outName     BYTE "data\io_utils_result.bin", 0
outHandle   DWORD ?
written     DWORD ?

.code
main PROC
    INVOKE ReadFloatBuffer, ADDR fileName, ADDR buffer, 20, ADDR actual1
    mov ret1, eax

    INVOKE ReadFloatBuffer, ADDR fileName, ADDR buffer, 99, ADDR actual2
    mov ret2, eax

    INVOKE CreateFileA, ADDR outName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR ret1, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR actual1, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR ret2, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR actual2, 4, ADDR written, NULL
    INVOKE CloseHandle, outHandle

    exit
main ENDP
END main
