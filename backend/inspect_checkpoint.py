import torch
import os

path = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', 'resnet50_baseline_best_ep19_f10.6702.pth'))
print(path)
try:
    ckpt = torch.load(path, map_location='cpu', weights_only=False)
    print(type(ckpt))
    if isinstance(ckpt, dict) and 'state_dict' in ckpt:
        ckpt = ckpt['state_dict']
    if isinstance(ckpt, dict):
        print('keys count', len(ckpt))
        for k in list(ckpt.keys())[:50]:
            print(k)
    else:
        print('not dict', type(ckpt))
except Exception as e:
    print('ERROR', repr(e))
