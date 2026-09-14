; struct_test.asm - just check MASM 6.11 accepts STRUCT/UNION syntax
; before we build the real Tensor/Layer data model on top of it.

INCLUDE Irvine32.inc

Tensor STRUCT
    rows    DWORD ?
    cols    DWORD ?
    chans   DWORD ?
    dataPtr DWORD ?
Tensor ENDS

main EQU start@0

.data
t1      Tensor <28, 28, 1, 0>
outName BYTE "data\struct_result.bin", 0
outHandle DWORD ?
written   DWORD ?

.code
main PROC
    ; write out rows, cols, chans as 3 DWORDs so we can check from outside
    ; whether the <28,28,1,0> initializer actually landed in the fields
    ; we think it did.
    INVOKE CreateFileA, ADDR outName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR t1.rows, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR t1.cols, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR t1.chans, 4, ADDR written, NULL
    INVOKE WriteFile, outHandle, ADDR t1.dataPtr, 4, ADDR written, NULL
    INVOKE CloseHandle, outHandle
    exit
main ENDP
END main
