# 給隊友：你要做的事（PyTorch 訓練 + 匯出）

> 這份文件的目標：讓你不用跟我對細節，照著做就能跟組語那邊接上。所有格式都是從 `src/main.asm` 已經寫死的記憶體佈局反推出來的——**格式錯一個位元組，組語那邊讀出來就是垃圾**，所以拜託照抄，不要自己改欄位順序。

## 你要做的三件事

1. 訓練一個 LeNet-5 形狀的模型（架構見下方，MNIST）
2. 匯出權重成一份 binary 檔（`weights.bin`）
3. 匯出 10 張測試圖 + 對應的「golden output」（每層的中間結果，讓組語那邊逐層比對數值有沒有算對）

不用一開始就追求高準確率——**先求格式對、能跑通**，我們拿低 epoch 訓練的權重先驗證整條 pipeline 接得上，你之後再訓練久一點、真正 demo 用的高準確率版本，到時候直接換掉 `weights.bin` 就好，格式不變。

## 模型架構（跟原始 LeNet-5 有一個刻意簡化）

```python
import torch
import torch.nn as nn

class LeNet5(nn.Module):
    def __init__(self):
        super().__init__()
        self.c1 = nn.Conv2d(1, 6, 5)      # 1->6 channels, 5x5, valid (no padding)
        self.c3 = nn.Conv2d(6, 16, 5)     # 6->16 channels, 5x5, valid, "dense"
        self.pool = nn.MaxPool2d(2, 2)
        self.fc5 = nn.Linear(16 * 5 * 5, 120)
        self.fc6 = nn.Linear(120, 10)

    def forward(self, x):
        c1 = torch.relu(self.c1(x))          # 1x32x32  -> 6x28x28
        s2 = self.pool(c1)                    #          -> 6x14x14
        c3 = torch.relu(self.c3(s2))          #          -> 16x10x10
        s4 = self.pool(c3)                    #          -> 16x5x5
        flat = s4.reshape(s4.size(0), -1)     #          -> 400
        fc5 = torch.relu(self.fc5(flat))      #          -> 120
        fc6 = self.fc6(fc5)                   #          -> 10 (raw logits, 不用 softmax)
        return c1, s2, c3, s4, fc5, fc6
```

**跟原始 LeNet-5 的差異**：原始 C3 層（6→16）是稀疏連接（每個輸出 channel 只看部分輸入 channel，有一張連接表），我們組語那邊為了不要把「多通道 index」搞得更複雜，寫死成**密集連接**（每個輸出 channel 看全部 6 個輸入 channel）。你用 `nn.Conv2d(6, 16, 5)` 標準寫法就是密集連接，**不用**額外做什麼特殊處理——這行程式碼本身已經是對的了，只是提醒你別去對照課本硬改成稀疏版。

**FC6 不用接 softmax**——我們組語那邊只需要 raw logits 去做 argmax（取最大值的 index），argmax 的結果跟先做 softmax 再 argmax 是一樣的（softmax 是單調函數），所以不用給我們機率值，省一步。

## 輸入圖片前處理：28x28 要 pad 成 32x32

```python
from torchvision import datasets, transforms

transform = transforms.Compose([
    transforms.Pad(2),        # 28x28 -> 32x32，補 0（黑色），這是原始 LeNet-5 的標準做法
    transforms.ToTensor(),    # -> float32, 範圍 [0, 1]
])

train_set = datasets.MNIST(root="./mnist_data", train=True, download=True, transform=transform)
test_set  = datasets.MNIST(root="./mnist_data", train=False, download=True, transform=transform)
```

**像素值範圍請維持在 `[0, 1]`**（就是 `ToTensor()` 的預設值，不要再疊加 `transforms.Normalize`）——組語那邊的 ASCII 顯示（`@ # * .` 四階）門檻值是設定在 `[0,1]` 假設下（0.25/0.5/0.75），如果你用了別的標準化區間，畫出來的 ASCII 圖案會整個不對。

## 匯出腳本（可以直接照抄跑）

```python
import numpy as np
import torch

# ---- 1. 匯出權重 blob ----
# 順序、形狀都跟 src/main.asm 裡寫死的 offset 對應，不要調換順序。
# PyTorch 的 Conv2d.weight 形狀是 (out_ch, in_ch, kH, kW)，
# Linear.weight 形狀是 (out_features, in_features) ——
# 這兩個剛好就是組語那邊「oc 在外層、ic 在裡層」「row i = 第 i 個輸出神經元的權重」
# 的記憶體排列，直接 .numpy().tobytes() 就是對的，不用 transpose。

def export_weights(model: "LeNet5", path: str = "weights.bin"):
    parts = [
        model.c1.weight.detach().numpy(),   # (6,1,5,5)  = 150
        model.c1.bias.detach().numpy(),     # (6,)       = 6
        model.c3.weight.detach().numpy(),   # (16,6,5,5) = 2400
        model.c3.bias.detach().numpy(),     # (16,)      = 16
        model.fc5.weight.detach().numpy(),  # (120,400)  = 48000
        model.fc5.bias.detach().numpy(),    # (120,)     = 120
        model.fc6.weight.detach().numpy(),  # (10,120)   = 1200
        model.fc6.bias.detach().numpy(),    # (10,)      = 10
    ]
    blob = np.concatenate([p.astype(np.float32).reshape(-1) for p in parts])
    assert blob.size == 51902, f"got {blob.size}, expected 51902"
    blob.tofile(path)
    print(f"wrote {path}: {blob.size * 4} bytes")


# ---- 2. 匯出測試圖 + golden output ----
# golden_i.bin 是「第 i 張測試圖，過完每一層之後」的中間結果，全部攤平串在一起，
# 順序固定：c1(4704) + s2(1176) + c3(1600) + s4(400) + fc5(120) + fc6(10) = 8010 個 float。
# 組語那邊會逐層比對這幾段數值，抓出是哪一層算錯，不是只看最終答案對不對。

def export_test_set(model: "LeNet5", images: np.ndarray, labels: np.ndarray,
                     n: int = 10, out_dir: str = "."):
    """images: shape (N, 1, 32, 32) or (N, 32, 32), float32, range [0,1]."""
    model.eval()
    imgs = images[:n].astype(np.float32).reshape(n, 32, 32)
    imgs.reshape(-1).tofile(f"{out_dir}/test_images.bin")
    np.asarray(labels[:n], dtype=np.int32).tofile(f"{out_dir}/test_labels.bin")

    with torch.no_grad():
        for i in range(n):
            x = torch.from_numpy(imgs[i]).reshape(1, 1, 32, 32)
            c1, s2, c3, s4, fc5, fc6 = model(x)
            golden = np.concatenate([
                c1.numpy().reshape(-1), s2.numpy().reshape(-1),
                c3.numpy().reshape(-1), s4.numpy().reshape(-1),
                fc5.numpy().reshape(-1), fc6.numpy().reshape(-1),
            ]).astype(np.float32)
            assert golden.size == 8010, f"got {golden.size}, expected 8010"
            golden.tofile(f"{out_dir}/golden_{i}.bin")
    print(f"wrote test_images.bin, test_labels.bin, golden_0..{n-1}.bin to {out_dir}")


# ---- 用法 ----
# model = LeNet5()
# ... 訓練 model ...
# export_weights(model, "weights.bin")
#
# test_images = np.stack([test_set[i][0].numpy() for i in range(10)])  # (10,1,32,32)
# test_labels = np.array([test_set[i][1] for i in range(10)])
# export_test_set(model, test_images, test_labels, n=10, out_dir=".")
```

## 檔案放哪裡

麻煩把匯出的檔案放進 repo 的這個位置（跟現有的 `dummy_weights.bin` 同一層）：

```
FinalProject/data/
  weights.bin
  test_images.bin
  test_labels.bin
  golden_0.bin ~ golden_9.bin
```

## 做完之後

跟我說一聲（或直接 commit + push），我這邊會：
1. 把 `main.asm` 裡讀 `dummy_weights.bin` 的那行換成讀 `weights.bin`、`test_images.bin`
2. 逐層比對 `golden_i.bin`，誤差容忍 `|y_asm - y_golden| <= 1e-4`
3. 如果哪一層對不上，回頭一起查是我這邊還是你那邊的問題

有任何一步卡住（例如 PyTorch 版本問題、匯出腳本報錯)，直接把錯誤訊息傳給我就好，不用自己硬解。
