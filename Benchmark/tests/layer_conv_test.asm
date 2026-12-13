; layer_conv_test.asm - single input channel, spatial indexing only.
;
; input (4x4):        weight (3x3, all ones):     bias = -60
;  1  2  3  4           1 1 1
;  5  6  7  8           1 1 1
;  9 10 11 12           1 1 1
; 13 14 15 16
;
; raw window sums (no bias/relu yet):
;   (0,0): 1+2+3+5+6+7+9+10+11    = 54
;   (0,1): 2+3+4+6+7+8+10+11+12   = 63
;   (1,0): 5+6+7+9+10+11+13+14+15 = 90
;   (1,1): 6+7+8+10+11+12+14+15+16= 99
; after +bias(-60) and ReLU:
;   54-60=-6 -> 0     63-60=3
;   90-60=30          99-60=39
; expected output (2x2): 0 3 30 39

INCLUDE Irvine32.inc
INCLUDE common.inc

main EQU start@0

.data
inp     REAL4  1.0,  2.0,  3.0,  4.0
        REAL4  5.0,  6.0,  7.0,  8.0
        REAL4  9.0, 10.0, 11.0, 12.0
        REAL4 13.0, 14.0, 15.0, 16.0
wgt     REAL4 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0
bias    REAL4 -60.0
outp    REAL4 4 DUP(?)

outName BYTE "data\layer_conv_result.bin", 0
outHandle DWORD ?
written   DWORD ?

.code
main PROC
    INVOKE Conv2DBiasRelu, ADDR inp, 1, 4, 4, ADDR wgt, ADDR bias, 3, ADDR outp, 1

    INVOKE CreateFileA, ADDR outName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR outp, SIZEOF outp, ADDR written, NULL
    INVOKE CloseHandle, outHandle

    exit
main ENDP
END main
