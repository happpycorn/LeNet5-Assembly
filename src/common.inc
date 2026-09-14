; common.inc - shared STRUCT definitions and cross-module PROC prototypes.
; INCLUDEd by every .asm module so they agree on layouts/signatures without
; redeclaring them.

Tensor STRUCT
    rows    DWORD ?
    cols    DWORD ?
    chans   DWORD ?
    dataPtr DWORD ?
Tensor ENDS

; Reads exactly expectedBytes from pFileName into the buffer at pBuffer.
; Returns EAX = 1 on success (file opened AND byte count matched exactly),
; EAX = 0 otherwise. pActualBytes receives however many bytes ReadFile
; actually returned, win or lose, so the caller can report a size mismatch.
ReadFloatBuffer PROTO,
    pFileName:PTR BYTE,
    pBuffer:PTR BYTE,
    expectedBytes:DWORD,
    pActualBytes:PTR DWORD
