; layer_conv_multichan_test.asm - isolates multi-channel summation (this is
; the "highest risk" part per FinalProject_Plan.md: getting the channel
; index wrong silently mixes up which weights apply to which input). Kernel
; size = whole image, so there's exactly one output pixel and spatial
; indexing can't hide a channel-indexing bug.
;
; channel 0 input (2x2): 1 2 / 3 4      filter (2x2, all 1s):  1 1 / 1 1
; channel 1 input (2x2): 5 6 / 7 8      filter (2x2, all 2s):  2 2 / 2 2
;
; sum = (1+2+3+4)*1 + (5+6+7+8)*2 = 10 + 52 = 62, + bias(0) = 62, ReLU no-op
; expected output: 62
; (if channel 0/1 or their weights got swapped, this would come out as
;  (1+2+3+4)*2 + (5+6+7+8)*1 = 20+26 = 46 instead -- a different, wrong
;  number, so this test actually discriminates the bug it's meant to catch)

INCLUDE Irvine32.inc
INCLUDE common.inc

main EQU start@0

.data
inp     REAL4 1.0, 2.0, 3.0, 4.0        ; channel 0
        REAL4 5.0, 6.0, 7.0, 8.0        ; channel 1
wgt     REAL4 1.0, 1.0, 1.0, 1.0        ; filter for channel 0
        REAL4 2.0, 2.0, 2.0, 2.0        ; filter for channel 1
bias    REAL4 0.0
outp    REAL4 1 DUP(?)

outName BYTE "data\layer_conv_multichan_result.bin", 0
outHandle DWORD ?
written   DWORD ?

.code
main PROC
    INVOKE Conv2DBiasRelu, ADDR inp, 2, 2, 2, ADDR wgt, ADDR bias, 2, ADDR outp, 1

    INVOKE CreateFileA, ADDR outName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR outp, SIZEOF outp, ADDR written, NULL
    INVOKE CloseHandle, outHandle

    exit
main ENDP
END main
