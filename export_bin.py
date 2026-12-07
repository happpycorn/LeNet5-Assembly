"""
export_bin.py - LeNet-5 模型定義、二進制權重與 Golden Output 匯出工具

所有二進制格式與記憶體排列皆嚴格對應：
- FinalProject/TEAMMATE_HANDOFF.md
- FinalProject/src/main.asm
- FinalProject/src_c/lenet_bench.c

Byte Offsets in weights.bin (Little-Endian IEEE-754 float32, total 51,902 floats = 207,608 bytes):
    C1W_OFS  =      0  (6 x 1 x 5 x 5   =    150 floats =     600 bytes)
    C1B_OFS  =    600  (6               =      6 floats =      24 bytes)
    C3W_OFS  =    624  (16 x 6 x 5 x 5  =  2,400 floats =   9,600 bytes)
    C3B_OFS  =  10224  (16              =     16 floats =      64 bytes)
    FC5W_OFS =  10288  (120 x 400       = 48,000 floats = 192,000 bytes)
    FC5B_OFS = 202288  (120             =    120 floats =     480 bytes)
    FC6W_OFS = 202768  (10 x 120        =  1,200 floats =   4,800 bytes)
    FC6B_OFS = 207568  (10              =     10 floats =      40 bytes)
    TOTAL    = 207608 bytes

Golden Output Format (golden_i.bin, Little-Endian float32, total 8,010 floats = 32,040 bytes):
    c1  : 6 x 28 x 28  = 4,704 floats
    s2  : 6 x 14 x 14  = 1,176 floats
    c3  : 16 x 10 x 10 = 1,600 floats
    s4  : 16 x 5 x 5   =   400 floats
    fc5 : 120          =   120 floats
    fc6 : 10           =    10 floats (raw logits, no softmax)
"""

from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
from torchvision import datasets, transforms

# ---- 常數定義（對應 src/main.asm） ----
TOTAL_WEIGHT_FLOATS = 51902
TOTAL_WEIGHT_BYTES = TOTAL_WEIGHT_FLOATS * 4

C1W_OFS = 0
C1B_OFS = 150
C3W_OFS = 156
C3B_OFS = 2556
FC5W_OFS = 2572
FC5B_OFS = 50572
FC6W_OFS = 50692
FC6B_OFS = 51892

GOLDEN_SIZES = {
    "c1": 6 * 28 * 28,    # 4704
    "s2": 6 * 14 * 14,    # 1176
    "c3": 16 * 10 * 10,   # 1600
    "s4": 16 * 5 * 5,     # 400
    "fc5": 120,           # 120
    "fc6": 10,            # 10
}
TOTAL_GOLDEN_FLOATS = sum(GOLDEN_SIZES.values())  # 8010


class LeNet5(nn.Module):
    """簡化版 LeNet-5（C3 採用密集連接 6->16，FC6 輸出 raw logits）。"""

    def __init__(self) -> None:
        super().__init__()
        self.c1 = nn.Conv2d(1, 6, 5)          # 1->6 channels, 5x5, valid (no padding)
        self.c3 = nn.Conv2d(6, 16, 5)         # 6->16 channels, 5x5, valid, dense
        self.pool = nn.MaxPool2d(2, 2)
        self.fc5 = nn.Linear(16 * 5 * 5, 120)
        self.fc6 = nn.Linear(120, 10)

    def forward(self, x: torch.Tensor):
        c1 = torch.relu(self.c1(x))           # 1x32x32  -> 6x28x28
        s2 = self.pool(c1)                    #          -> 6x14x14
        c3 = torch.relu(self.c3(s2))          #          -> 16x10x10
        s4 = self.pool(c3)                    #          -> 16x5x5
        flat = s4.reshape(s4.size(0), -1)     #          -> 400
        fc5 = torch.relu(self.fc5(flat))      #          -> 120
        fc6 = self.fc6(fc5)                   #          -> 10 (raw logits, 無 softmax)
        return c1, s2, c3, s4, fc5, fc6


def get_mnist_transform() -> transforms.Compose:
    """MNIST 前處理：28x28 補零成 32x32，像素值維持 [0, 1]（不加 Normalize）。"""
    return transforms.Compose([
        transforms.Pad(2),      # 28x28 -> 32x32，周圍補 0
        transforms.ToTensor(),  # -> float32, 範圍 [0, 1]
    ])


def export_weights(model: LeNet5, path: str | Path = "data/weights.bin") -> None:
    """將模型所有權重與偏置依固定順序攤平為 Little-Endian float32 並寫入檔案。"""
    model_cpu = model.eval().to("cpu")
    parts = [
        model_cpu.c1.weight.detach().numpy(),   # (6, 1, 5, 5)  = 150
        model_cpu.c1.bias.detach().numpy(),     # (6,)          = 6
        model_cpu.c3.weight.detach().numpy(),   # (16, 6, 5, 5) = 2400
        model_cpu.c3.bias.detach().numpy(),     # (16,)         = 16
        model_cpu.fc5.weight.detach().numpy(),  # (120, 400)    = 48000
        model_cpu.fc5.bias.detach().numpy(),    # (120,)        = 120
        model_cpu.fc6.weight.detach().numpy(),  # (10, 120)     = 1200
        model_cpu.fc6.bias.detach().numpy(),    # (10,)         = 10
    ]
    blob = np.concatenate([p.astype("<f4").reshape(-1) for p in parts])
    assert blob.size == TOTAL_WEIGHT_FLOATS, f"got {blob.size}, expected {TOTAL_WEIGHT_FLOATS}"

    out_path = Path(path)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    blob.tofile(out_path)
    print(f"wrote {out_path}: {blob.size * 4} bytes ({blob.size} floats)")


def export_test_set(
    model: LeNet5,
    images: np.ndarray,
    labels: np.ndarray,
    n: int = 10,
    out_dir: str | Path = "data",
) -> None:
    """匯出 n 張 32x32 測試圖、標籤與每張圖逐層中間輸出 golden_i.bin。"""
    model_cpu = model.eval().to("cpu")
    out_path = Path(out_dir)
    out_path.mkdir(parents=True, exist_ok=True)

    imgs = np.asarray(images[:n], dtype="<f4").reshape(n, 32, 32)
    lbls = np.asarray(labels[:n], dtype="<i4").reshape(n)

    assert imgs.min() >= 0.0 and imgs.max() <= 1.0, (
        f"Pixel values out of [0, 1]: min={imgs.min()}, max={imgs.max()}"
    )

    imgs.reshape(-1).tofile(out_path / "test_images.bin")
    lbls.tofile(out_path / "test_labels.bin")

    correct = 0
    with torch.no_grad():
        for i in range(n):
            x = torch.from_numpy(imgs[i]).reshape(1, 1, 32, 32)
            c1, s2, c3, s4, fc5, fc6 = model_cpu(x)
            pred = int(fc6.argmax(dim=1).item())
            if pred == int(lbls[i]):
                correct += 1
            golden = np.concatenate([
                c1.numpy().reshape(-1),
                s2.numpy().reshape(-1),
                c3.numpy().reshape(-1),
                s4.numpy().reshape(-1),
                fc5.numpy().reshape(-1),
                fc6.numpy().reshape(-1),
            ]).astype("<f4")
            assert golden.size == TOTAL_GOLDEN_FLOATS, (
                f"got {golden.size}, expected {TOTAL_GOLDEN_FLOATS}"
            )
            golden.tofile(out_path / f"golden_{i}.bin")
            print(
                f"  sample {i}: label={lbls[i]}, pred={pred}, "
                f"max_logit={fc6[0, pred].item():.4f}"
            )

    print(
        f"wrote test_images.bin, test_labels.bin, golden_0..{n - 1}.bin to {out_path} "
        f"(accuracy on exported samples: {correct}/{n})"
    )


# ---- 獨立驗證：以與 src/main.asm / lenet_bench.c 完全相同的索引方式讀檔重算 ----

def _conv2d_bias_relu_ref(
    inp: np.ndarray,
    in_c: int,
    in_h: int,
    in_w: int,
    weights: np.ndarray,
    bias: np.ndarray,
    k_size: int,
    out_c: int,
) -> np.ndarray:
    """與 src/layer_conv.asm 及 lenet_bench.c 索引公式一致的參考實作。"""
    out_h = in_h - k_size + 1
    out_w = in_w - k_size + 1
    x = inp.reshape(in_c, in_h, in_w)
    w = weights.reshape(out_c, in_c, k_size, k_size)
    out = np.zeros((out_c, out_h, out_w), dtype=np.float32)
    for oy in range(out_h):
        for ox in range(out_w):
            patch = x[:, oy:oy + k_size, ox:ox + k_size]  # (in_c, k, k)
            out[:, oy, ox] = np.tensordot(w, patch, axes=([1, 2, 3], [0, 1, 2])) + bias
    np.maximum(out, 0.0, out=out)
    return out.reshape(-1)


def _maxpool2x2_ref(inp: np.ndarray, channels: int, in_h: int, in_w: int) -> np.ndarray:
    """與 src/layer_pool.asm 一致的 2x2 stride-2 max pooling。"""
    x = inp.reshape(channels, in_h // 2, 2, in_w // 2, 2)
    return x.max(axis=(2, 4)).astype(np.float32).reshape(-1)


def _gemv_ref(
    weights: np.ndarray,
    inp: np.ndarray,
    bias: np.ndarray,
    in_dim: int,
    out_dim: int,
) -> np.ndarray:
    """與 src/layer_gemv.asm 一致的 y = W * x + b。"""
    w = weights.reshape(out_dim, in_dim)
    return (w @ inp + bias).astype(np.float32)


def verify_exports(data_dir: str | Path = "data", n: int = 10, tol: float = 1e-4) -> None:
    """讀回匯出的二進制檔，驗證檔案大小、offset 對應與逐層誤差 <= tol。"""
    d = Path(data_dir)
    weights_path = d / "weights.bin"
    images_path = d / "test_images.bin"
    labels_path = d / "test_labels.bin"

    assert weights_path.stat().st_size == TOTAL_WEIGHT_BYTES, (
        f"weights.bin size mismatch: {weights_path.stat().st_size} != {TOTAL_WEIGHT_BYTES}"
    )
    assert images_path.stat().st_size == n * 32 * 32 * 4, (
        f"test_images.bin size mismatch: {images_path.stat().st_size}"
    )
    assert labels_path.stat().st_size == n * 4, (
        f"test_labels.bin size mismatch: {labels_path.stat().st_size}"
    )

    blob = np.fromfile(weights_path, dtype="<f4")
    images = np.fromfile(images_path, dtype="<f4").reshape(n, 1024)
    labels = np.fromfile(labels_path, dtype="<i4")

    c1w = blob[C1W_OFS:C1B_OFS]
    c1b = blob[C1B_OFS:C3W_OFS]
    c3w = blob[C3W_OFS:C3B_OFS]
    c3b = blob[C3B_OFS:FC5W_OFS]
    fc5w = blob[FC5W_OFS:FC5B_OFS]
    fc5b = blob[FC5B_OFS:FC6W_OFS]
    fc6w = blob[FC6W_OFS:FC6B_OFS]
    fc6b = blob[FC6B_OFS:TOTAL_WEIGHT_FLOATS]

    layer_max_err = {name: 0.0 for name in GOLDEN_SIZES}

    for i in range(n):
        g_path = d / f"golden_{i}.bin"
        assert g_path.stat().st_size == TOTAL_GOLDEN_FLOATS * 4, (
            f"{g_path.name} size mismatch: {g_path.stat().st_size}"
        )
        golden = np.fromfile(g_path, dtype="<f4")

        c1 = _conv2d_bias_relu_ref(images[i], 1, 32, 32, c1w, c1b, 5, 6)
        s2 = _maxpool2x2_ref(c1, 6, 28, 28)
        c3 = _conv2d_bias_relu_ref(s2, 6, 14, 14, c3w, c3b, 5, 16)
        s4 = _maxpool2x2_ref(c3, 16, 10, 10)
        fc5 = np.maximum(_gemv_ref(fc5w, s4, fc5b, 400, 120), 0.0)
        fc6 = _gemv_ref(fc6w, fc5, fc6b, 120, 10)

        outputs = {"c1": c1, "s2": s2, "c3": c3, "s4": s4, "fc5": fc5, "fc6": fc6}
        ofs = 0
        for name, size in GOLDEN_SIZES.items():
            ref_slice = golden[ofs:ofs + size]
            err = float(np.max(np.abs(outputs[name] - ref_slice)))
            layer_max_err[name] = max(layer_max_err[name], err)
            assert err <= tol, f"sample {i} layer {name} error {err} > {tol}"
            ofs += size

        pred = int(np.argmax(fc6))
        g_pred = int(np.argmax(golden[-10:]))
        assert pred == g_pred, f"sample {i} argmax mismatch: {pred} != {g_pred}"

    print("\n[Verify] All binary sizes, offsets, and layer outputs match!")
    for name, err in layer_max_err.items():
        print(f"  max |y_ref - y_golden| [{name:3s}] = {err:.3e} (tol={tol:.0e})")
    print(f"  labels[0..{n - 1}] = {labels.tolist()}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Export LeNet-5 weights and golden outputs.")
    parser.add_argument("--checkpoint", type=str, required=True, help="Path to trained .pt state_dict")
    parser.add_argument("--mnist-dir", type=str, default="./mnist_data", help="MNIST dataset directory")
    parser.add_argument("--out-dir", type=str, default="data", help="Output directory for .bin files")
    parser.add_argument("--num-test", type=int, default=10, help="Number of test samples to export")
    args = parser.parse_args()

    model = LeNet5()
    state = torch.load(args.checkpoint, map_location="cpu", weights_only=True)
    model.load_state_dict(state)

    out_dir = Path(args.out_dir)
    export_weights(model, out_dir / "weights.bin")

    test_set = datasets.MNIST(
        root=args.mnist_dir,
        train=False,
        download=True,
        transform=get_mnist_transform(),
    )
    test_images = np.stack([test_set[i][0].numpy() for i in range(args.num_test)])
    test_labels = np.array([test_set[i][1] for i in range(args.num_test)], dtype=np.int32)
    export_test_set(model, test_images, test_labels, n=args.num_test, out_dir=out_dir)
    verify_exports(out_dir, n=args.num_test)


if __name__ == "__main__":
    main()
