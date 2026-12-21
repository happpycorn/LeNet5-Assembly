# 第 39 組｜用組合語言辨識手寫數字

我們用 PyTorch 訓練 LeNet-5，再用 32 位元 MASM 和 x87 浮點指令實作推論。照片和手寫畫布共用同一支辨識程式與同一份[模型權重](data/weights.bin)。

## 作者與分工

| Git 作者 | 貢獻 |
| --- | --- |
| wesley | 用 PyTorch 訓練 LeNet-5，匯出模型權重、MNIST 測試資料和各層參考輸出。 |
| happpycorn | 實作 MASM 推論、照片處理和手寫畫布，執行逐層數值驗證與效能比較。 |

## 期末報告

- [英文講稿定稿](Presentation/PresentationScript.md)涵蓋開場、照片展示、數值與效能比較、分工及 AI 使用說明。
- 比較圖可直接[查看 PNG](Presentation/lenet-correctness-and-performance.png) 或下載 [SVG 向量檔](Presentation/lenet-correctness-and-performance.svg)。
- 報告圖比較四種實作，包含單執行緒 PyTorch。[重測 CSV](Benchmark/benchmark_results.csv) 只收錄 MASM、C `-O0` 和 C `-O3`。兩次量測的條件與數值請分開引用。

![左圖比較 MASM 與 PyTorch 的逐層數值誤差，右圖比較四種實作的逐層耗時](Presentation/lenet-correctness-and-performance.png)

## 在 Windows 重跑

本專題已附訓練好的權重。執行照片辨識或手寫畫布時不需要安裝 Python。編譯需要 32 位元 MASM、連結器和 Irvine32，工具組需自行準備。

將課程工具組放在專案根目錄的 `tools\`，或在 PowerShell 設定 `LENET_MASM_TOOLS` 指向現有工具組的絕對路徑。該資料夾應直接包含 `ML.EXE`、`LINK.EXE`、Irvine32 的標頭和函式庫、`Kernel32.Lib`、`User32.Lib` 及工具附帶的 DLL。

從專案根目錄執行以下指令。若已使用 `tools\`，可省略第一行。編譯腳本會建立 `Demo\input`。

```powershell
$env:LENET_MASM_TOOLS = "C:\path\to\windbg\tools"
.\src\BuildEngine.cmd
```

### 照片辨識

1. 從[範例照片](Demo/sample-photos)複製一張到 `Demo\input`。一次只放一張 PNG、JPEG 或 BMP。
2. 雙擊 [1-Preprocess.cmd](Demo/1-Preprocess.cmd)。看到 `Wrote Demo\digit.bin (4096 bytes)` 後按任意鍵關閉。
3. 在同一個資料夾雙擊 `2-Recognize.exe`，查看預測數字及 0–9 的 softmax 機率。按 Enter 關閉。換圖後要重新跑前處理。

報告當天留下的輸入是 [digit-7-dark.jpg](Demo/sample-photos/digit-7-dark.jpg)。用這張圖重跑，預測為 **7**，機率 **99.9977%**。

### 手寫畫布

```powershell
.\GUI\BuildGUI.cmd
.\GUI\DigitPad.exe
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
