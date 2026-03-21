import hashlib
import json
import logging
import os
import time
from pathlib import Path

import numpy as np
import onnxruntime as ort
import requests as http_requests
from alibi_detect.cd import KSDrift
from fastapi import FastAPI
from prometheus_client import Counter, Histogram, generate_latest
from pydantic import BaseModel
from starlette.responses import Response

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
)
logger = logging.getLogger(__name__)

MODEL_DIR = Path(__file__).parent.parent / "model"
MODEL_PATH = MODEL_DIR / "model.onnx"
REFERENCE_DATA_PATH = MODEL_DIR / "reference_data.json"
CHECKSUM_PATH = MODEL_DIR / "model.sha256"

DRIFT_SAMPLE_SIZE = int(os.environ.get("DRIFT_SAMPLE_SIZE", "50"))
GITLAB_TRIGGER_TOKEN = os.environ.get("GITLAB_TRIGGER_TOKEN", "")
GITLAB_PROJECT_ID = os.environ.get("GITLAB_PROJECT_ID", "")
GITLAB_REF = os.environ.get("GITLAB_REF", "final-project")

REQUEST_COUNT = Counter("inference_requests_total", "Total inference requests")
REQUEST_LATENCY = Histogram("inference_latency_seconds", "Inference latency")
DRIFT_COUNT = Counter("drift_detected_total", "Total drift detections")

app = FastAPI(title="AIOps Quality Project")

session: ort.InferenceSession = None
drift_detector: KSDrift = None
feature_buffer: list[list[float]] = []


def _verify_checksum():
    with open(MODEL_PATH, "rb") as f:
        actual = hashlib.sha256(f.read()).hexdigest()
    with open(CHECKSUM_PATH) as f:
        expected = f.read().strip()
    if actual != expected:
        raise RuntimeError(f"Model checksum mismatch: expected {expected}, got {actual}")
    logger.info("Model checksum verified: %s", actual)


@app.on_event("startup")
def startup():
    global session, drift_detector

    _verify_checksum()
    session = ort.InferenceSession(str(MODEL_PATH))
    logger.info("Модель завантажено: %s", MODEL_PATH)

    with open(REFERENCE_DATA_PATH) as f:
        reference_data = np.array(json.load(f), dtype=np.float32)

    drift_detector = KSDrift(x_ref=reference_data, p_val=0.05)
    logger.info("Drift detector ініціалізовано (reference samples=%d)", len(reference_data))


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/metrics")
def metrics():
    return Response(content=generate_latest(), media_type="text/plain")


class PredictRequest(BaseModel):
    features: list[float]


class PredictResponse(BaseModel):
    prediction: int
    drift_detected: bool


@app.post("/predict", response_model=PredictResponse)
def predict(req: PredictRequest):
    REQUEST_COUNT.inc()
    start = time.time()

    logger.info("Input: %s", req.features)

    input_array = np.array([req.features], dtype=np.float32)
    input_name = session.get_inputs()[0].name
    result = session.run(None, {input_name: input_array})
    prediction = int(result[0][0])

    feature_buffer.append(req.features)
    drift_detected = False

    if len(feature_buffer) >= DRIFT_SAMPLE_SIZE:
        drift_detected = _check_drift()

    latency = time.time() - start
    REQUEST_LATENCY.observe(latency)

    logger.info("Prediction: %d, drift: %s, latency: %.4fs", prediction, drift_detected, latency)

    return PredictResponse(prediction=prediction, drift_detected=drift_detected)


def _check_drift() -> bool:
    global feature_buffer

    sample = np.array(feature_buffer, dtype=np.float32)
    result = drift_detector.predict(sample)
    is_drift = bool(result["data"]["is_drift"])

    if is_drift:
        DRIFT_COUNT.inc()
        logger.warning("Drift detected!")
        _trigger_retrain()

    feature_buffer = []
    return is_drift


def _trigger_retrain():
    if not GITLAB_TRIGGER_TOKEN or not GITLAB_PROJECT_ID:
        logger.info(
            "GitLab trigger not configured — skipping. "
            "Set GITLAB_TRIGGER_TOKEN and GITLAB_PROJECT_ID to enable."
        )
        return

    url = f"https://gitlab.com/api/v4/projects/{GITLAB_PROJECT_ID}/trigger/pipeline"
    try:
        resp = http_requests.post(
            url,
            data={"token": GITLAB_TRIGGER_TOKEN, "ref": GITLAB_REF},
            timeout=10,
        )
        logger.info("GitLab CI trigger response: %d", resp.status_code)
    except Exception as e:
        logger.error("Failed to trigger GitLab CI: %s", e)