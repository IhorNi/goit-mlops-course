import json
import sys

import torch
from torchvision import transforms
from PIL import Image

model = torch.jit.load("model/traced_model.pt")
model.eval()

with open("model/imagenet_classes.json") as f:
    labels = json.load(f)

preprocess = transforms.Compose([
    transforms.Resize(256),
    transforms.CenterCrop(224),
    transforms.ToTensor(),
    transforms.Normalize(mean=[0.485, 0.456, 0.406], std=[0.229, 0.224, 0.225]),
])


def predict(image_path):
    image = Image.open(image_path).convert("RGB")
    input_tensor = preprocess(image).unsqueeze(0)
    with torch.no_grad():
        output = model(input_tensor)
    probabilities = torch.nn.functional.softmax(output[0], dim=0)
    top3_prob, top3_idx = torch.topk(probabilities, 3)
    print(f"Top-3 predictions for {image_path}:")
    for i in range(3):
        idx = top3_idx[i].item()
        prob = top3_prob[i].item()
        print(f"  {i+1}. {labels[idx]}: {prob:.4f}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(f"Usage: python {sys.argv[0]} <image_path>")
        sys.exit(1)
    predict(sys.argv[1])