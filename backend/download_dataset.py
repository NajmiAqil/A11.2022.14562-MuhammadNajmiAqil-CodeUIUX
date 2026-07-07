import os
import kagglehub

BASE_DIR = os.path.abspath(os.path.dirname(__file__))
OUTPUT_DIR = os.path.abspath(os.path.join(BASE_DIR, '..', 'kaggle_dataset'))
os.makedirs(OUTPUT_DIR, exist_ok=True)

# Download latest version of the dataset into the local project folder
path = kagglehub.dataset_download(
    "rupakroy/cyclone-wildfire-flood-earthquake-database",
    output_dir=OUTPUT_DIR,
    force_download=True,
)
print("Path to dataset files:", path)
print("Downloaded dataset into:", OUTPUT_DIR)
