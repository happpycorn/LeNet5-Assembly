# 效能比較與測試

| 路徑 | 內容 |
| --- | --- |
| [ComparePerformance.ps1](ComparePerformance.ps1) | 重跑 MASM x87、C `-O0`、C `-O3 -mavx2 -mfma` 的逐層效能比較。 |
| [lenet_bench.c](lenet_bench.c) | 兩組 C 對照共用的原始碼。 |
| [benchmark_results.csv](benchmark_results.csv) | 這次三組重測的逐層中位數。 |
| [fixtures](fixtures) | 原來的 10 張 MNIST 輸入及標籤、PyTorch 每層參考輸出、讀檔測試資料和歷史 C 對照所用的測試權重。 |
| [tests](tests) | 從 Git 備份找回的 8 個 MASM 單元測試及其 ASCII 顯示模組。 |
| [archive](archive) | 整理前保留的組語逐層輸出、單元測試輸出和舊計時檔。 |

## 重跑三組效能比較

在儲存庫根目錄用 PowerShell 執行。需要 MinGW-w64 的 `i686-w64-mingw32-gcc`，可在 Windows 或 WSL 安裝。

```powershell
.\FinalProject\Benchmark\ComparePerformance.ps1
```

三組使用同一份 [模型權重](../data/weights.bin) 和 [10 張測試影像](fixtures/test_images.bin)。每組預熱 3 輪，再量測 25 輪。各層取 250 筆的中位數。Windows `QueryPerformanceCounter` 只量測各層運算，腳本另行比對三組的 FC6 原始分數。需要儲存重跑結果時，以 `-CsvPath` 指定輸出路徑。

已保存的結果來自 AMD Ryzen 7 5800X 和 MinGW-w64 GCC 13。C3 中位數為 MASM 554.90 µs、C `-O0` 1079.60 µs、C `-O3` 291.60 µs。

## 查看原有數值驗證

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\FinalProject\Benchmark\compare_golden.ps1
```

這個腳本用 `fixtures/golden_*.bin` 檢查 `archive/asm_layers.bin`，也就是當時組語跑完 10 張圖留下的各層輸出。

10 張圖的六層輸出都在容許誤差 `1e-4` 內。最大絕對誤差出現在 FC6，約為 `4.05e-6`。

## 報告圖與重測紀錄

[報告比較圖](../Presentation/lenet-correctness-and-performance.png)包含單執行緒 PyTorch，共四組。原圖的完整量測條件仍待核對。`archive` 收錄 Git 備份 `before-cleanup-2026-12-13` 中保有的舊輸出。[三組重測 CSV](benchmark_results.csv) 對應本頁的重跑流程，無法直接重建原圖。
