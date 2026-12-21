# 第 39 組｜用組合語言辨識手寫數字

我們用 PyTorch 訓練 LeNet-5，再用 32 位元 MASM 和 x87 浮點指令實作推論。照片和手寫畫布共用同一支辨識程式與同一份[模型權重](data/weights.bin)。

## 期末報告

- [英文講稿定稿](Presentation/PresentationScript.md)涵蓋開場、照片展示、數值與效能比較、分工及 AI 使用說明。
- 比較圖可直接[查看 PNG](Presentation/lenet-correctness-and-performance.png) 或下載 [SVG 向量檔](Presentation/lenet-correctness-and-performance.svg)。
- 報告圖比較四種實作，包含單執行緒 PyTorch。[重測 CSV](Benchmark/benchmark_results.csv) 只收錄 MASM、C `-O0` 和 C `-O3`。兩次量測的條件與數值請分開引用。

![左圖比較 MASM 與 PyTorch 的逐層數值誤差，右圖比較四種實作的逐層耗時](Presentation/lenet-correctness-and-performance.png)

## 在 Windows 重跑

在儲存庫根目錄開啟 PowerShell。第一次使用時先組譯辨識程式，這一步也會建立空的 `Demo\input`。已有權重，可以直接推論。

```powershell
.\FinalProject\src\BuildEngine.cmd
```

### 照片辨識

1. 從[範例照片](Demo/sample-photos)複製一張到 `FinalProject\Demo\input`。一次只放一張 PNG、JPEG 或 BMP。
2. 雙擊 [1-Preprocess.cmd](Demo/1-Preprocess.cmd)。看到 `Wrote Demo\digit.bin (4096 bytes)` 後按任意鍵關閉。
3. 在同一個資料夾雙擊 `2-Recognize.exe`，查看預測數字及 0–9 的 softmax 機率。按 Enter 關閉。換圖後要重新跑前處理。

報告當天留下的輸入是 [digit-7-dark.jpg](Demo/sample-photos/digit-7-dark.jpg)。用這張圖重跑，預測為 **7**，機率 **99.9977%**。

### 手寫畫布

```powershell
.\FinalProject\GUI\BuildGUI.cmd
.\FinalProject\GUI\DigitPad.exe
```

在左側用滑鼠寫一個數字，右側會即時更新機率。畫布直接把像素送給辨識程式，不需要先準備照片。

## 程式與驗證

| 位置 | 內容 |
| --- | --- |
| [src/main.asm](src/main.asm) | 載入權重，執行卷積、池化及全連接層，輸出預測。 |
| [src/Preprocess.ps1](src/Preprocess.ps1) | 裁切並置中筆跡，輸出 32 × 32 的灰階浮點數陣列。 |
| [src/train.py](src/train.py) 與 [src/export_bin.py](src/export_bin.py) | 訓練模型、匯出權重和逐層參考值。 |
| [GUI](GUI) | C# 與 WPF 手寫畫布。 |
| [Benchmark](Benchmark/README.md) | 10 張 MNIST 影像的逐層驗證、單元測試、效能比較與歷史量測。 |
