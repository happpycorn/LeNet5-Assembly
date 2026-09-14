; activation_test.asm - hand-computed check for ReluInPlace (src/activation.asm)
;
; input:    -1  2  -3  0  5
; expected:  0  2   0  0  5

INCLUDE Irvine32.inc
INCLUDE common.inc

main EQU start@0

.data
vec     REAL4 -1.0, 2.0, -3.0, 0.0, 5.0

outName BYTE "data\activation_result.bin", 0
outHandle DWORD ?
written   DWORD ?

.code
main PROC
    INVOKE ReluInPlace, ADDR vec, 5

    INVOKE CreateFileA, ADDR outName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR vec, SIZEOF vec, ADDR written, NULL
    INVOKE CloseHandle, outHandle

    exit
main ENDP
END main
