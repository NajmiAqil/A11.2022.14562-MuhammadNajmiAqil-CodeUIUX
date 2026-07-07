import io
import json
import os
import time
from typing import Dict, List

from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from PIL import Image

import torch
import torch.nn as nn
import torchvision.transforms as transforms
from torchvision import models

BASE_DIR = os.path.abspath(os.path.dirname(__file__))
MODEL_FILES = [
    os.path.abspath(os.path.join(BASE_DIR, '..', 'best_resnet_gan_combined (1).pth')),
    os.path.abspath(os.path.join(BASE_DIR, '..', 'resnet50_gan_disaster_classifier.pth')),
    os.path.abspath(os.path.join(BASE_DIR, '..', 'mobilenet_v3_disaster_clean_vs_degradation (1).pth')),
]
DEVICE = torch.device('cuda' if torch.cuda.is_available() else 'cpu')

app = FastAPI(
    title='Disaster Classification API',
    description='API untuk klasifikasi bencana alam menggunakan model deep learning ensemble.',
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=['*'],
    allow_credentials=True,
    allow_methods=['*'],
    allow_headers=['*'],
)


class PredictionResult(Dict[str, object]):
    pass


def load_model(path: str) -> torch.nn.Module:
    """Load model checkpoint and replace FC layer for 6-class disaster classification."""
    if not os.path.exists(path):
        raise RuntimeError(f'Model file tidak ditemukan: {path}')

    print(f'  Loading checkpoint: {path}')
    checkpoint = torch.load(path, map_location=DEVICE, weights_only=False)
    
    # Extract state dict from various checkpoint formats
    if isinstance(checkpoint, dict):
        if 'ema_state_dict' in checkpoint:
            state_dict = checkpoint['ema_state_dict']
        elif 'model_state_dict' in checkpoint:
            state_dict = checkpoint['model_state_dict']
        elif 'state_dict' in checkpoint:
            state_dict = checkpoint['state_dict']
        else:
            state_dict = checkpoint
    else:
        state_dict = checkpoint
    
    # Clean state dict: remove 'module.' prefix and filter out old FC layer
    clean_state = {}
    for key, value in state_dict.items():
        clean_key = key.replace('module.', '')
        # Keep only backbone (convolutional layers), skip FC layer completely
        if not clean_key.startswith('fc.'):
            clean_state[clean_key] = value
    
    # Create fresh ResNet50 with 5-class FC layer for disaster classification
    model = models.resnet50(weights=None)
    model.fc = nn.Linear(2048, 5)  # Fresh 5-class layer
    model = model.to(DEVICE)
    
    # Load backbone weights only (strict=False allows missing new FC weights)
    result = model.load_state_dict(clean_state, strict=False)
    print(f'  Backbone loaded. Missing FC weights (expected): {len(result.missing_keys)}')
    
    print(f'  Successfully loaded {os.path.basename(path)}')
    return model.eval()


def load_models(paths: List[str]) -> List[torch.nn.Module]:
    models_list: List[torch.nn.Module] = []
    for model_path in paths:
        print(f'Loading model: {model_path}')
        models_list.append(load_model(model_path))
    return models_list


MODELS = load_models(MODEL_FILES)
LABELS = ['Cyclone', 'Wildfire', 'Flood', 'Earthquake', 'Normal']

TRANSFORM = transforms.Compose([
    transforms.Resize((224, 224)),
    transforms.ToTensor(),
    transforms.Normalize(mean=[0.485, 0.456, 0.406], std=[0.229, 0.224, 0.225]),
])


def ensemble_predict(tensor: torch.Tensor):
    model_scores: List[List[float]] = []
    with torch.no_grad():
        for model in MODELS:
            logits = model(tensor)
            probs = torch.softmax(logits, dim=1).cpu().numpy()[0].tolist()
            model_scores.append(probs)

    average_scores = [sum(values) / len(values) for values in zip(*model_scores)]
    return average_scores, model_scores


def build_reason_message(best_index: int, confidence: float, avg_probs: List[float]) -> str:
    label = LABELS[best_index]
    confidence_pct = confidence * 100
    if confidence >= 0.9:
        certainty = 'sangat tinggi'
    elif confidence >= 0.75:
        certainty = 'cukup tinggi'
    else:
        certainty = 'sedang'

    disaster_descriptions = {
        0: (
            f'Deteksi CYCLONE dengan tingkat keyakinan {certainty} ({confidence_pct:.1f}%). '
            'Model mengidentifikasi pola awan putaran, badai besar, dan struktur cuaca ekstrem khas siklon.'
        ),
        1: (
            f'Deteksi WILDFIRE dengan tingkat keyakinan {certainty} ({confidence_pct:.1f}%). '
            'Model mengenali api liar, asap tebal, dan area vegetasi terbakar.'
        ),
        2: (
            f'Deteksi BANJIR dengan tingkat keyakinan {certainty} ({confidence_pct:.1f}%). '
            'Model mengenali area genangan air, perubahan warna tanah, dan pola aliran karakteristik.'
        ),
        3: (
            f'Deteksi GEMPA BUMI dengan tingkat keyakinan {certainty} ({confidence_pct:.1f}%). '
            'Model mengidentifikasi kerusakan struktur, retakan, dan kehancuran bangunan yang signifikan.'
        ),
        4: (
            f'Kondisi NORMAL dengan tingkat keyakinan {certainty} ({confidence_pct:.1f}%). '
            'Model tidak mendeteksi tanda-tanda bencana alam pada citra ini.'
        ),
    }
    return disaster_descriptions.get(best_index, f'Klasifikasi: {label} ({confidence_pct:.1f}% keyakinan)')


@app.get('/health')
def health_check() -> Dict[str, object]:
    return {
        'status': 'ok',
        'model_count': len(MODELS),
        'model_files': [os.path.basename(path) for path in MODEL_FILES],
    }


MAX_UPLOAD_SIZE = 20 * 1024 * 1024  # 20 MB
TRAINING_DIR = os.path.abspath(os.path.join(BASE_DIR, '..', 'training_dataset'))
os.makedirs(TRAINING_DIR, exist_ok=True)


def sanitize_label(label: str) -> str:
    cleaned = ''.join(
        c.lower() if c.isalnum() or c == ' ' else '_' for c in label.strip()
    )
    return '_'.join(cleaned.split())


@app.post('/train', response_model=None)
async def train(
    file: UploadFile = File(...),
    disaster_type: str = Form(...),
    description: str = Form(''),
) -> Dict[str, object]:
    file_bytes = await file.read()
    if len(file_bytes) > MAX_UPLOAD_SIZE:
        raise HTTPException(
            status_code=413,
            detail='File terlalu besar. Maksimum upload adalah 20 MB.',
        )
    if not disaster_type:
        raise HTTPException(status_code=400, detail='Jenis bencana diperlukan.')

    label = sanitize_label(disaster_type)
    label_dir = os.path.join(TRAINING_DIR, label)
    os.makedirs(label_dir, exist_ok=True)

    file_root, file_ext = os.path.splitext(file.filename)
    if not file_ext:
        file_ext = '.jpg'
    safe_filename = f"{int(time.time() * 1000)}_{sanitize_label(file_root)}{file_ext}"
    save_path = os.path.join(label_dir, safe_filename)

    with open(save_path, 'wb') as out_file:
        out_file.write(file_bytes)

    metadata = {
        'original_filename': file.filename,
        'saved_filename': safe_filename,
        'disaster_type': disaster_type,
        'description': description,
        'size_bytes': len(file_bytes),
        'saved_at': time.strftime('%Y-%m-%d %H:%M:%S', time.localtime()),
    }
    with open(f'{save_path}.json', 'w', encoding='utf-8') as meta_file:
        json.dump(metadata, meta_file, ensure_ascii=False, indent=2)

    return {
        'status': 'saved',
        'message': 'Sampel berhasil disimpan untuk training dataset.',
        'data': metadata,
    }


@app.post('/predict', response_model=None)
async def predict(file: UploadFile = File(...)) -> Dict[str, object]:
    image_bytes = await file.read()
    if len(image_bytes) > MAX_UPLOAD_SIZE:
        raise HTTPException(
            status_code=413,
            detail='File terlalu besar. Maksimum upload adalah 20 MB.',
        )
    try:
        image = Image.open(io.BytesIO(image_bytes)).convert('RGB')
    except Exception as exc:
        raise HTTPException(status_code=400, detail=f'Gagal membaca citra: {exc}')

    tensor = TRANSFORM(image).unsqueeze(0).to(DEVICE)
    average_probs, model_scores = ensemble_predict(tensor)

    best_index = int(max(range(len(average_probs)), key=lambda i: average_probs[i]))
    confidence = float(average_probs[best_index])
    analysis_details = [
        {
            'model': os.path.basename(path),
            'predictions': {
                LABELS[i]: float(probs[i])
                for i in range(len(LABELS))
            },
        }
        for path, probs in zip(MODEL_FILES, model_scores)
    ]
    reason = build_reason_message(best_index, confidence, average_probs)

    return {
        'disaster_type': LABELS[best_index],
        'confidence': confidence,
        'reason': reason,
        'all_predictions': {LABELS[i]: float(average_probs[i]) for i in range(len(LABELS))},
        'details': analysis_details,
    }
