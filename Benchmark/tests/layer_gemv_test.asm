; layer_gemv_test.asm - hand-computed check for GemvForward (src/layer_gemv.asm)
;
; W (2x3, row-major): [1 2 3]   x = [1 1 1]   b = [0 1]
;                      [4 5 6]
; y0 = 1+2+3+0  = 6
; y1 = 4+5+6+1  = 16
;
; Writes y[0], y[1] as two REAL4s to data\layer_gemv_result.bin.

INCLUDE Irvine32.inc
INCLUDE common.inc

main EQU start@0

.data
W       REAL4 1.0, 2.0, 3.0, 4.0, 5.0, 6.0
x       REAL4 1.0, 1.0, 1.0
b       REAL4 0.0, 1.0
y       REAL4 2 DUP(?)

outName BYTE "data\layer_gemv_result.bin", 0
outHandle DWORD ?
written   DWORD ?

.code
main PROC
    INVOKE GemvForward, ADDR W, ADDR x, ADDR b, ADDR y, 3, 2

    INVOKE CreateFileA, ADDR outName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR y, SIZEOF y, ADDR written, NULL
    INVOKE CloseHandle, outHandle

    exit
main ENDP
END main
