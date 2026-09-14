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

; Clamps every element of a REAL4 vector to max(v, 0) in place.
ReluInPlace PROTO,
    pVec:PTR REAL4,
    count:DWORD

; y = W*x + b. W is outDim x inDim, row-major (row i = weights for output
; neuron i). pOutput must not alias pInput.
GemvForward PROTO,
    pWeights:PTR REAL4,
    pInput:PTR REAL4,
    pBias:PTR REAL4,
    pOutput:PTR REAL4,
    inDim:DWORD,
    outDim:DWORD

; 2x2 max pooling, stride 2, single channel. pIn is inH x inW (inH is
; implied: outH*2), row-major; pOut is outH x outW.
MaxPool2x2 PROTO,
    pIn:PTR REAL4,
    inW:DWORD,
    pOut:PTR REAL4,
    outH:DWORD,
    outW:DWORD

; "Valid" 2D convolution (no padding, stride 1) + bias + ReLU, fused.
; pInput: inChannels x inH x inW, channel-major.
; pWeights: outChannels x inChannels x kSize x kSize.
; pBias: outChannels. pOutput: outChannels x outH x outW, where
; outH = inH-kSize+1, outW = inW-kSize+1. Dense channel connections
; (every output channel sees every input channel).
Conv2DBiasRelu PROTO,
    pInput:PTR REAL4,
    inChannels:DWORD,
    inH:DWORD,
    inW:DWORD,
    pWeights:PTR REAL4,
    pBias:PTR REAL4,
    kSize:DWORD,
    pOutput:PTR REAL4,
    outChannels:DWORD

; Renders a rows x cols REAL4 grayscale image as ASCII art into pOutBuf
; (must be sized rows*(cols+1)+1 bytes). Palette: @ # * . bright to dark.
RenderAscii PROTO,
    pImage:PTR REAL4,
    rows:DWORD,
    cols:DWORD,
    pOutBuf:PTR BYTE
