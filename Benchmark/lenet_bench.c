/* C control for the MASM benchmark. Build this source twice with different
 * compiler flags. Each frame produces ten FC6 scores and six QPC durations.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <fcntl.h>
#include <io.h>
#include <stdint.h>
#include <stdio.h>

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

static uint32_t elapsed_ticks(LARGE_INTEGER start)
{
    LARGE_INTEGER end;
    QueryPerformanceCounter(&end);
    return (uint32_t)(end.QuadPart - start.QuadPart);
}

int main(int argc, char **argv)
{
    static float weights[BLOB_FLOATS];
    static float image[1024];
    static float c1out[4704], s2out[1176], c3out[1600], s4out[400], fc5out[120], fc6out[10];
    uint32_t ticks[6];

    if (argc != 2) {
        fprintf(stderr, "Usage: lenet_bench.exe path-to-weights.bin\n");
        return 1;
    }
    FILE *file = fopen(argv[1], "rb");
    if (file == NULL) {
        perror(argv[1]);
        return 1;
    }
    size_t weight_count = fread(weights, sizeof(float), BLOB_FLOATS, file);
    int extra_byte = fgetc(file);
    int read_error = ferror(file);
    fclose(file);
    if (weight_count != BLOB_FLOATS || extra_byte != EOF || read_error) {
        fprintf(stderr, "Unexpected weights.bin size or read error.\n");
        return 1;
    }
    if (_setmode(_fileno(stdin), _O_BINARY) == -1 ||
        _setmode(_fileno(stdout), _O_BINARY) == -1)
        return 1;

    size_t image_bytes;
    while ((image_bytes = fread(image, 1, sizeof(image), stdin)) == sizeof(image)) {
        LARGE_INTEGER start;

        QueryPerformanceCounter(&start);
        conv2d_bias_relu(image, 1, 32, 32, weights + C1W_OFS, weights + C1B_OFS, 5, c1out, 6);
        ticks[0] = elapsed_ticks(start);

        QueryPerformanceCounter(&start);
        for (int ch = 0; ch < 6; ch++)
            maxpool2x2(c1out + ch * 784, 28, s2out + ch * 196, 14, 14);
        ticks[1] = elapsed_ticks(start);

        QueryPerformanceCounter(&start);
        conv2d_bias_relu(s2out, 6, 14, 14, weights + C3W_OFS, weights + C3B_OFS, 5, c3out, 16);
        ticks[2] = elapsed_ticks(start);

        QueryPerformanceCounter(&start);
        for (int ch = 0; ch < 16; ch++)
            maxpool2x2(c3out + ch * 100, 10, s4out + ch * 25, 5, 5);
        ticks[3] = elapsed_ticks(start);

        QueryPerformanceCounter(&start);
        gemv_forward(weights + FC5W_OFS, s4out, weights + FC5B_OFS, fc5out, 400, 120);
        relu_inplace(fc5out, 120);
        ticks[4] = elapsed_ticks(start);

        QueryPerformanceCounter(&start);
        gemv_forward(weights + FC6W_OFS, fc5out, weights + FC6B_OFS, fc6out, 120, 10);
        ticks[5] = elapsed_ticks(start);

        if (fwrite(fc6out, sizeof(fc6out), 1, stdout) != 1 ||
            fwrite(ticks, sizeof(ticks), 1, stdout) != 1 || fflush(stdout) != 0)
            return 1;
    }
    return image_bytes != 0 || ferror(stdin);
}
