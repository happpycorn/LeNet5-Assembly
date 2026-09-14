; layer_pool_test.asm - hand-computed check for MaxPool2x2 (src/layer_pool.asm)
;
; input (4x4, row-major):
;   1 3 2 4
;   5 6 1 2
;   9 2 3 1
;   0 4 8 7
;
; expected output (2x2):
;   max(1,3,5,6)=6   max(2,4,1,2)=4
;   max(9,2,0,4)=9   max(3,1,8,7)=8

INCLUDE Irvine32.inc
INCLUDE common.inc

main EQU start@0

.data
inp     REAL4 1.0, 3.0, 2.0, 4.0
        REAL4 5.0, 6.0, 1.0, 2.0
        REAL4 9.0, 2.0, 3.0, 1.0
        REAL4 0.0, 4.0, 8.0, 7.0
outp    REAL4 4 DUP(?)

outName BYTE "data\layer_pool_result.bin", 0
outHandle DWORD ?
written   DWORD ?

.code
main PROC
    INVOKE MaxPool2x2, ADDR inp, 4, ADDR outp, 2, 2

    INVOKE CreateFileA, ADDR outName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR outp, SIZEOF outp, ADDR written, NULL
    INVOKE CloseHandle, outHandle

    exit
main ENDP
END main
