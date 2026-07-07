# Backend FastAPI for Forensic Image Scanner

Backend ini menerima file gambar melalui endpoint `/predict` dan mengembalikan JSON:

- `status`: `Authentic` atau `Tampered`
- `confidence`: nilai keyakinan dari model

## Cara menjalankan

1. Pasang dependensi:
   ```bash
   python -m pip install -r requirements.txt
   ```

2. Jalankan server:
   ```bash
   uvicorn app:app --host 127.0.0.1 --port 8000
   ```

3. Pastikan semua file model ada di direktori workspace:
   - `D:\TABaru\resnet50_baseline_best_ep19_f10.6702.pth`
   - `D:\TABaru\resnet50_gan_best_f10.7361.pth`
   - `D:\TABaru\resnet50_gan_best_f10.7560.pth`
   - `D:\TABaru\resnet50_gan_best_f10.7727.pth`

4. Jalankan aplikasi Flutter di `d:\TABaru\flutter_web_site`.
