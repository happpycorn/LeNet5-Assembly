/* lenet_bench.c - C reference implementation of the exact same pipeline as
 * src/main.asm (C1->S2->C3->S4->FC5->FC6->argmax), reading the SAME
 * data/dummy_weights.bin, so this is a genuine apples-to-apples control
 * group: same algorithm, same data, only the implementation language (and
 * compiler optimization level) differs. See FinalProject_Plan.md and
 * HAP-96.
 *
 * Compile the SAME source twice, only the flags differ:
 *   i686-w64-mingw32-gcc -O0                 -o build/naive.exe     lenet_bench.c
 *   i686-w64-mingw32-gcc -O3 -mavx2 -mfma    -o build/optimized.exe lenet_bench.c
 *
 * Both are genuine 32-bit Windows PE .exe files (cross-compiled from WSL
 * with gcc-mingw-w64-i686) -- run them directly on Windows, no WSL runtime
 * needed. Expected result matches the asm pipeline exactly: bestIdx=3,
 * bestVal=90, scores=[18,18,18,90,18,18,18,18,18,18].
 */

#include <stdio.h>
#include <x86intrin.h>

#define BLOB_FLOATS 51902
#define C1W_OFS  0
#define C1B_OFS  150
#define C3W_OFS  156
#define C3B_OFS  2556
#define FC5W_OFS 2572
#define FC5B_OFS 50572
#define FC6W_OFS 50692
#define FC6B_OFS 51892

static void conv2d_bias_relu(const float *input, int inChannels, int inH, int inW,
                              const float *weights, const float *bias, int kSize,
                              float *output, int outChannels)
{
    int outH = inH - kSize + 1;
    int outW = inW - kSize + 1;
    int wChanStride = kSize * kSize;
    int wFilterStride = inChannels * wChanStride;
    int inChanStride = inH * inW;
    int outChanStride = outH * outW;

    for (int oc = 0; oc < outChannels; oc++) {
        for (int oy = 0; oy < outH; oy++) {
            for (int ox = 0; ox < outW; ox++) {
                float sum = 0.0f;
                for (int ic = 0; ic < inChannels; ic++) {
                    for (int ky = 0; ky < kSize; ky++) {
                        for (int kx = 0; kx < kSize; kx++) {
                            int inIdx = ic * inChanStride + (oy + ky) * inW + (ox + kx);
                            int wIdx = oc * wFilterStride + ic * wChanStride + ky * kSize + kx;
                            sum += input[inIdx] * weights[wIdx];
                        }
                    }
                }
                sum += bias[oc];
                if (sum < 0.0f) sum = 0.0f;
                output[oc * outChanStride + oy * outW + ox] = sum;
            }
        }
    }
}

static void maxpool2x2(const float *in, int inW, float *out, int outH, int outW)
{
    for (int oy = 0; oy < outH; oy++) {
        for (int ox = 0; ox < outW; ox++) {
            int base = (2 * oy) * inW + 2 * ox;
            float a = in[base];
            float b = in[base + 1];
            float c = in[base + inW];
            float d = in[base + inW + 1];
            float m = a;
            if (b > m) m = b;
            if (c > m) m = c;
            if (d > m) m = d;
            out[oy * outW + ox] = m;
        }
    }
}

static void gemv_forward(const float *weights, const float *input, const float *bias,
                          float *output, int inDim, int outDim)
{
    for (int i = 0; i < outDim; i++) {
        float sum = 0.0f;
        const float *row = weights + (size_t)i * inDim;
        for (int j = 0; j < inDim; j++) sum += row[j] * input[j];
        sum += bias[i];
        output[i] = sum;
    }
}

static void relu_inplace(float *v, int n)
{
    for (int i = 0; i < n; i++) if (v[i] < 0.0f) v[i] = 0.0f;
}

int main(void)
{
    static float blob[BLOB_FLOATS];
    FILE *f = fopen("data\\dummy_weights.bin", "rb");
    if (!f) { fprintf(stderr, "cannot open data\\dummy_weights.bin\n"); return 1; }
    size_t n = fread(blob, sizeof(float), BLOB_FLOATS, f);
    fclose(f);
    if (n != BLOB_FLOATS) { fprintf(stderr, "short read: %zu floats\n", n); return 1; }

    static float image[1024];
    for (int i = 0; i < 1024; i++) image[i] = 1.0f;

    static float c1out[4704], s2out[1176], c3out[1600], s4out[400], fc5out[120], fc6out[10];

    unsigned long long t0, t1;
    unsigned long long cycC1, cycS2, cycC3, cycS4, cycFC5, cycFC6;

    t0 = __rdtsc();
    conv2d_bias_relu(image, 1, 32, 32, blob + C1W_OFS, blob + C1B_OFS, 5, c1out, 6);
    t1 = __rdtsc(); cycC1 = t1 - t0;

    t0 = __rdtsc();
    for (int ch = 0; ch < 6; ch++)
        maxpool2x2(c1out + ch * 784, 28, s2out + ch * 196, 14, 14);
    t1 = __rdtsc(); cycS2 = t1 - t0;

    t0 = __rdtsc();
    conv2d_bias_relu(s2out, 6, 14, 14, blob + C3W_OFS, blob + C3B_OFS, 5, c3out, 16);
    t1 = __rdtsc(); cycC3 = t1 - t0;

    t0 = __rdtsc();
    for (int ch = 0; ch < 16; ch++)
        maxpool2x2(c3out + ch * 100, 10, s4out + ch * 25, 5, 5);
    t1 = __rdtsc(); cycS4 = t1 - t0;

    t0 = __rdtsc();
    gemv_forward(blob + FC5W_OFS, s4out, blob + FC5B_OFS, fc5out, 400, 120);
    relu_inplace(fc5out, 120);
    t1 = __rdtsc(); cycFC5 = t1 - t0;

    t0 = __rdtsc();
    gemv_forward(blob + FC6W_OFS, fc5out, blob + FC6B_OFS, fc6out, 120, 10);
    t1 = __rdtsc(); cycFC6 = t1 - t0;

    int bestIdx = 0;
    float bestVal = fc6out[0];
    for (int i = 1; i < 10; i++) {
        if (fc6out[i] > bestVal) { bestVal = fc6out[i]; bestIdx = i; }
    }

    printf("bestIdx=%d bestVal=%.1f\n", bestIdx, bestVal);
    printf("scores: ");
    for (int i = 0; i < 10; i++) printf("%.1f ", fc6out[i]);
    printf("\n");
    printf("C1  : %llu cycles\n", cycC1);
    printf("S2  : %llu cycles\n", cycS2);
    printf("C3  : %llu cycles\n", cycC3);
    printf("S4  : %llu cycles\n", cycS4);
    printf("FC5 : %llu cycles\n", cycFC5);
    printf("FC6 : %llu cycles\n", cycFC6);

    FILE *out = fopen("data\\c_benchmark_result.txt", "w");
    if (out) {
        fprintf(out, "%d %.6f %llu %llu %llu %llu %llu %llu\n",
                bestIdx, (double)bestVal, cycC1, cycS2, cycC3, cycS4, cycFC5, cycFC6);
        fclose(out);
    }
    return 0;
}
