; ascii_render_test.asm - renders an 8x8 hand-drawn plus sign and writes
; the ASCII art to a .txt file (not console -- WriteConsoleA is invisible
; under redirection, see io_test.asm's notes) so it can be eyeballed.
;
; 1.0 pixels should render as '@' (>=0.75), 0.0 pixels as '.' (<0.25),
; so the output should visually show a plus/cross shape.

INCLUDE Irvine32.inc
INCLUDE common.inc

RenderAscii PROTO, pImage:PTR REAL4, rows:DWORD, cols:DWORD, pOutBuf:PTR BYTE

main EQU start@0

.data
img     REAL4 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 0.0
        REAL4 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 0.0
        REAL4 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 0.0
        REAL4 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0
        REAL4 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0
        REAL4 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 0.0
        REAL4 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 0.0
        REAL4 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 0.0

outBuf  BYTE 73 DUP(?)          ; 8*(8+1)+1

outName BYTE "data\ascii_render_result.txt", 0
outHandle DWORD ?
written   DWORD ?

.code
main PROC
    INVOKE RenderAscii, ADDR img, 8, 8, ADDR outBuf

    INVOKE CreateFileA, ADDR outName, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
    mov outHandle, eax
    INVOKE WriteFile, outHandle, ADDR outBuf, 72, ADDR written, NULL
    INVOKE CloseHandle, outHandle

    ; also print to console -- visible when run from a real terminal
    mov edx, OFFSET outBuf
    call WriteString

    exit
main ENDP
END main
