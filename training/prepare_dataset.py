import os
import shutil
import random
from PIL import Image, ImageOps

# -------------------------------------------------------------
# Configuration
# -------------------------------------------------------------
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
SOURCE_DIR = os.path.join(BASE_DIR, "palmsense_fungal_master")
TARGET_DIR = os.path.join(BASE_DIR, "dataset")

# Canonical class names mapping from current source folders (4 classes, excluding Rachis Blight)
CLASS_MAPPING = {
    "Black Scorch": "Black_Scorch",
    "Fusarium Wilt": "Fusarium_Wilt",
    "healty": "Healthy",
    "Leaf spots+brown spots": "Leaf_Spots",
}

SPLIT_RATIOS = {"train": 0.70, "val": 0.15, "test": 0.15}
RANDOM_SEED = 42
VALID_EXTS = (".jpg", ".jpeg", ".png", ".bmp", ".webp")

def prepare_dataset():
    random.seed(RANDOM_SEED)
    print("=" * 60)
    print(" PalmSense: Dataset Preparation & Stratified Splitting")
    print("=" * 60)
    print(f"Source Directory: {SOURCE_DIR}")
    print(f"Target Directory: {TARGET_DIR}")
    print(f"Split Ratios: {SPLIT_RATIOS}\n")

    if not os.path.exists(SOURCE_DIR):
        print(f"ERROR: Source directory not found: {SOURCE_DIR}")
        return

    # Clean previous target if exists
    if os.path.exists(TARGET_DIR):
        print(f"Removing existing target directory: {TARGET_DIR} ...")
        shutil.rmtree(TARGET_DIR)

    for split in ["train", "val", "test"]:
        for canonical_name in CLASS_MAPPING.values():
            os.makedirs(os.path.join(TARGET_DIR, split, canonical_name), exist_ok=True)

    summary = {}

    for src_folder, canonical_name in CLASS_MAPPING.items():
        src_path = os.path.join(SOURCE_DIR, src_folder)
        if not os.path.exists(src_path):
            print(f"WARNING: Source class directory missing: {src_path}")
            continue

        # Collect all image files recursively from any nested subfolders
        images = []
        for root, _, files in os.walk(src_path):
            for file in files:
                if file.lower().endswith(VALID_EXTS):
                    images.append(os.path.join(root, file))

        random.shuffle(images)
        total_imgs = len(images)

        n_train = int(total_imgs * SPLIT_RATIOS["train"])
        n_val = int(total_imgs * SPLIT_RATIOS["val"])
        # Remaining goes to test to ensure total count matches exactly
        train_imgs = images[:n_train]
        val_imgs = images[n_train:n_train + n_val]
        test_imgs = images[n_train + n_val:]

        splits_data = {
            "train": train_imgs,
            "val": val_imgs,
            "test": test_imgs
        }

        summary[canonical_name] = {
            "total": total_imgs,
            "train": len(train_imgs),
            "val": len(val_imgs),
            "test": len(test_imgs),
        }

        # Process and write images as clean RGB JPEGs
        for split, file_list in splits_data.items():
            out_dir = os.path.join(TARGET_DIR, split, canonical_name)
            for idx, img_path in enumerate(file_list):
                try:
                    with Image.open(img_path) as img:
                        # Correct orientation from EXIF if present
                        img = ImageOps.exif_transpose(img)
                        # Ensure standard RGB mode (converts RGBA, P, Grayscale)
                        img_rgb = img.convert("RGB")
                        
                        dest_filename = f"{canonical_name}_{split}_{idx:04d}.jpg"
                        dest_path = os.path.join(out_dir, dest_filename)
                        img_rgb.save(dest_path, "JPEG", quality=95)
                except Exception as e:
                    print(f"Error processing image {img_path}: {e}")

    # Print summary table
    print(f"\n{'Class Name':<18} | {'Total':>6} | {'Train (70%)':>12} | {'Val (15%)':>10} | {'Test (15%)':>10}")
    print("-" * 65)
    totals = {"total": 0, "train": 0, "val": 0, "test": 0}
    for cls_name, counts in summary.items():
        print(f"{cls_name:<18} | {counts['total']:>6} | {counts['train']:>12} | {counts['val']:>10} | {counts['test']:>10}")
        for k in totals:
            totals[k] += counts[k]
    print("-" * 65)
    print(f"{'TOTAL':<18} | {totals['total']:>6} | {totals['train']:>12} | {totals['val']:>10} | {totals['test']:>10}\n")
    print(f"Dataset successfully prepared in: {TARGET_DIR}")

if __name__ == "__main__":
    prepare_dataset()
