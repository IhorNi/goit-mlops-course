import json
import os

import torch
import torchvision.models as models

os.makedirs("model", exist_ok=True)

weights = models.MobileNet_V2_Weights.DEFAULT
model = models.mobilenet_v2(weights=weights)

model.eval()

# Extract ImageNet class labels from weights metadata
categories = weights.meta["categories"]
with open("model/imagenet_classes.json", "w") as f:
    json.dump(categories, f)
print(f"Labels saved to model/imagenet_classes.json ({len(categories)} classes)")

dummy_input = torch.rand(1, 3, 224, 224)
traced_model = torch.jit.trace(model, dummy_input)
traced_model.save("model/traced_model.pt")
print("Model saved to model/traced_model.pt")