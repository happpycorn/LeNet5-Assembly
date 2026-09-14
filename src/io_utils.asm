; io_utils.asm - reusable file-loading PROC, assembled to its own .obj and
; linked into whatever module needs it (main.asm, unit-test harnesses, ...).
; No main here -- this module has no entry point, just PUBLIC procedures.

INCLUDE Irvine32.inc
INCLUDE common.inc

.code

ReadFloatBuffer PROC USES ebx esi edi,
    pFileName:PTR BYTE,
    pBuffer:PTR BYTE,
    expectedBytes:DWORD,
    pActualBytes:PTR DWORD

    LOCAL fileHandle:DWORD

    ; default: report 0 bytes read until we know otherwise
    mov     eax, pActualBytes
    mov     DWORD PTR [eax], 0

    INVOKE  CreateFileA, pFileName, GENERIC_READ, FILE_SHARE_READ, NULL, \
            OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL
    cmp     eax, INVALID_HANDLE_VALUE
    je      rfb_fail
    mov     fileHandle, eax

    INVOKE  ReadFile, fileHandle, pBuffer, expectedBytes, pActualBytes, NULL
    push    eax                     ; save ReadFile's BOOL result across CloseHandle
    INVOKE  CloseHandle, fileHandle
    pop     eax
    cmp     eax, 0
    je      rfb_fail

    ; success only if we got exactly the number of bytes the caller expected
    mov     eax, pActualBytes
    mov     eax, [eax]
    cmp     eax, expectedBytes
    jne     rfb_fail

    mov     eax, 1
    ret

rfb_fail:
    mov     eax, 0
    ret

ReadFloatBuffer ENDP

END
