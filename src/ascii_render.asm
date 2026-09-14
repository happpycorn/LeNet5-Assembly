; ascii_render.asm - render a grayscale REAL4 image as ASCII art (demo
; feature from FinalProject_Plan.md section 7). Palette: @ # * . from
; brightest to darkest, matching the plan's own example characters.
;
; Needs real float range comparisons (not just a sign-bit check like
; activation.asm's ReLU), so this uses fcomp -- the auto-popping cousin of
; the fcom+fnstsw+sahf idiom already proven against this MASM 6.11 (fcomi
; does not assemble; fcom/fcomp do).
;
; NOTE: a local variable was originally named `c` here -- MASM 6.11 is
; case-insensitive and treats C as a reserved calling-language keyword
; (as in `PROTO C`), so `LOCAL c:DWORD` broke with "syntax error : c" at
; every use. Renamed to `col`.

INCLUDE Irvine32.inc
INCLUDE common.inc

.data
ra_thresh075 REAL4 0.75
ra_thresh050 REAL4 0.50
ra_thresh025 REAL4 0.25

.code

; Writes rows*(cols+1)+1 bytes to pOutBuf: each row of `cols` palette
; characters followed by a newline (0ah), then a final null terminator.
; Caller must size pOutBuf accordingly.
RenderAscii PROC USES eax ebx ecx edx esi edi,
    pImage:PTR REAL4,
    rows:DWORD,
    cols:DWORD,
    pOutBuf:PTR BYTE

    LOCAL r:DWORD
    LOCAL col:DWORD
    LOCAL pixIdx:DWORD
    LOCAL outIdx:DWORD

    mov outIdx, 0
    mov r, 0
ra_row:
    mov eax, r
    cmp eax, rows
    jge ra_done_rows

    mov col, 0
ra_col:
    mov eax, col
    cmp eax, cols
    jge ra_row_end

    mov eax, r
    imul eax, cols
    add eax, col
    mov pixIdx, eax

    mov esi, pImage
    mov eax, pixIdx
    fld REAL4 PTR [esi + eax*4]
    fcomp ra_thresh075
    fnstsw ax
    sahf
    jb  ra_check050
    mov al, '@'
    jmp ra_store
ra_check050:
    mov eax, pixIdx
    fld REAL4 PTR [esi + eax*4]
    fcomp ra_thresh050
    fnstsw ax
    sahf
    jb  ra_check025
    mov al, '#'
    jmp ra_store
ra_check025:
    mov eax, pixIdx
    fld REAL4 PTR [esi + eax*4]
    fcomp ra_thresh025
    fnstsw ax
    sahf
    jb  ra_blank
    mov al, '*'
    jmp ra_store
ra_blank:
    mov al, '.'
ra_store:
    mov edi, pOutBuf
    mov ebx, outIdx
    mov [edi + ebx], al
    inc ebx
    mov outIdx, ebx

    mov eax, col
    inc eax
    mov col, eax
    jmp ra_col

ra_row_end:
    mov edi, pOutBuf
    mov ebx, outIdx
    mov BYTE PTR [edi + ebx], 0ah
    inc ebx
    mov outIdx, ebx

    mov eax, r
    inc eax
    mov r, eax
    jmp ra_row

ra_done_rows:
    mov edi, pOutBuf
    mov ebx, outIdx
    mov BYTE PTR [edi + ebx], 0
    ret
RenderAscii ENDP

END
