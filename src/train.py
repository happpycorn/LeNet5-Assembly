"""
train.py - 訓練簡化版 LeNet-5（MNIST）並匯出組語推論引擎所需之二進制檔

用法（於 FinalProject/ 目錄下執行）：
    python src/train.py --epochs 12 --out-dir data

產出檔案（寫入 FinalProject/data/）：
    - weights.bin              (207,608 bytes, 51,902 個 float32)
    - test_images.bin          ( 40,960 bytes, 10 張 32x32 float32, 範圍 [0, 1])
    - test_labels.bin          (     40 bytes, 10 個 int32)
    - golden_0.bin ~ golden_9.bin (各 32,040 bytes, 8,010 個 float32)
"""

from __future__ import annotations

import argparse
import random
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import DataLoader
from torchvision import datasets

from export_bin import (
    LeNet5,
    export_test_set,
    export_weights,
    get_mnist_transform,
    verify_exports,
)


def set_seed(seed: int) -> None:
    """固定隨機種子，確保訓練結果可重現。"""
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)


@torch.no_grad()
def evaluate(model: LeNet5, loader: DataLoader, device: torch.device) -> float:
    """計算模型在測試集上的準確率（回傳 0~100 百分比）。"""
    model.eval()
    correct = 0
    total = 0
    for x, y in loader:
        x, y = x.to(device), y.to(device)
        _, _, _, _, _, logits = model(x)
        preds = logits.argmax(dim=1)
        correct += int((preds == y).sum().item())
        total += y.size(0)
    return 100.0 * correct / total


def train(args: argparse.Namespace) -> None:
    set_seed(args.seed)
    device = torch.device("cuda" if torch.cuda.is_available() and not args.cpu else "cpu")
    print(f"Using device: {device}")

    transform = get_mnist_transform()
    train_set = datasets.MNIST(root=args.mnist_dir, train=True, download=True, transform=transform)
    test_set = datasets.MNIST(root=args.mnist_dir, train=False, download=True, transform=transform)

    train_loader = DataLoader(train_set, batch_size=args.batch_size, shuffle=True)
    test_loader = DataLoader(test_set, batch_size=256, shuffle=False)

    model = LeNet5().to(device)
    criterion = nn.CrossEntropyLoss()
    optimizer = torch.optim.Adam(model.parameters(), lr=args.lr)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=args.epochs)

    best_acc = 0.0
    best_state = None

    for epoch in range(1, args.epochs + 1):
        model.train()
        running_loss = 0.0
        for x, y in train_loader:
            x, y = x.to(device), y.to(device)
            optimizer.zero_grad()
            _, _, _, _, _, logits = model(x)
            loss = criterion(logits, y)
            loss.backward()
            optimizer.step()
            running_loss += loss.item() * x.size(0)

        scheduler.step()
        avg_loss = running_loss / len(train_set)
        test_acc = evaluate(model, test_loader, device)
        print(f"Epoch {epoch:2d}/{args.epochs} | train_loss={avg_loss:.4f} | test_acc={test_acc:.2f}%")

        if test_acc > best_acc:
            best_acc = test_acc
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}

    assert best_state is not None
    model.load_state_dict(best_state)
    model.to("cpu").eval()
    print(f"\nBest MNIST test accuracy: {best_acc:.2f}%")

    if args.save_checkpoint:
        ckpt_path = Path(args.save_checkpoint)
        ckpt_path.parent.mkdir(parents=True, exist_ok=True)
        torch.save(best_state, ckpt_path)
        print(f"Saved PyTorch checkpoint to {ckpt_path}")

    out_dir = Path(args.out_dir)
    export_weights(model, out_dir / "weights.bin")

    test_images = np.stack([test_set[i][0].numpy() for i in range(args.num_test)])  # (N, 1, 32, 32)
    test_labels = np.array([test_set[i][1] for i in range(args.num_test)], dtype=np.int32)
    export_test_set(model, test_images, test_labels, n=args.num_test, out_dir=out_dir)

    verify_exports(out_dir, n=args.num_test)


def main() -> None:
    parser = argparse.ArgumentParser(description="Train LeNet-5 on MNIST and export binary files.")
    parser.add_argument("--epochs", type=int, default=12, help="Number of training epochs")
    parser.add_argument("--batch-size", type=int, default=64, help="Training batch size")
    parser.add_argument("--lr", type=float, default=1e-3, help="Initial learning rate")
    parser.add_argument("--seed", type=int, default=42, help="Random seed")
    parser.add_argument("--mnist-dir", type=str, default="./mnist_data", help="MNIST download/cache dir")
    parser.add_argument("--out-dir", type=str, default="data", help="Output directory for .bin files")
    parser.add_argument("--num-test", type=int, default=10, help="Number of test samples to export")
    parser.add_argument("--save-checkpoint", type=str, default="", help="Optional path to save .pt checkpoint")
    parser.add_argument("--cpu", action="store_true", help="Force CPU training")
    args = parser.parse_args()
    train(args)


if __name__ == "__main__":
    main()
