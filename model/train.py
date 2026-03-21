import hashlib
import json
import logging
import os
from dataclasses import dataclass
from pathlib import Path

from dotenv import load_dotenv

load_dotenv()

import mlflow
import mlflow.onnx
import mlflow.sklearn
from prometheus_client import CollectorRegistry, Gauge, push_to_gateway
from sklearn.datasets import load_iris
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score, log_loss
from sklearn.model_selection import train_test_split
from skl2onnx import convert_sklearn
from skl2onnx.common.data_types import FloatTensorType

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
)
logger = logging.getLogger(__name__)

MODEL_DIR = Path(__file__).parent
MODEL_PATH = MODEL_DIR / "model.onnx"
REFERENCE_DATA_PATH = MODEL_DIR / "reference_data.json"
CHECKSUM_PATH = MODEL_DIR / "model.sha256"


@dataclass
class RunResult:
    run_id: str
    accuracy: float
    loss: float
    params: dict


class MetricsPublisher:
    def __init__(self, pushgateway_url: str):
        self.pushgateway_url = pushgateway_url
        self.registry = CollectorRegistry()
        self.accuracy_gauge = Gauge(
            "ml_training_accuracy",
            "Accuracy of ML training run",
            ["run_id", "experiment_name", "C", "max_iter"],
            registry=self.registry,
        )
        self.loss_gauge = Gauge(
            "ml_training_loss",
            "Log loss of ML training run",
            ["run_id", "experiment_name", "C", "max_iter"],
            registry=self.registry,
        )

    def push(self, result: RunResult, experiment_name: str):
        labels = [
            result.run_id,
            experiment_name,
            str(result.params["C"]),
            str(result.params["max_iter"]),
        ]
        self.accuracy_gauge.labels(*labels).set(result.accuracy)
        self.loss_gauge.labels(*labels).set(result.loss)

        try:
            push_to_gateway(
                self.pushgateway_url,
                job="ml_training",
                grouping_key={"run_id": result.run_id},
                registry=self.registry,
            )
            logger.info("Метрики надіслано до PushGateway для run_id=%s", result.run_id)
        except Exception as e:
            logger.error("Помилка надсилання до PushGateway: %s", e)


class Trainer:
    HYPERPARAMS = [
        {"C": 0.01, "max_iter": 50},
        {"C": 0.1, "max_iter": 100},
        {"C": 1.0, "max_iter": 100},
        {"C": 10.0, "max_iter": 200},
        {"C": 0.1, "max_iter": 200},
        {"C": 1.0, "max_iter": 50},
    ]

    def __init__(
        self,
        tracking_uri: str,
        pushgateway_url: str,
        experiment_name: str = "Iris Classification",
    ):
        self.experiment_name = experiment_name
        self.publisher = MetricsPublisher(pushgateway_url)

        mlflow.set_tracking_uri(tracking_uri)
        experiment = mlflow.get_experiment_by_name(self.experiment_name)
        if experiment is None:
            self.experiment_id = mlflow.create_experiment(self.experiment_name)
            logger.info("Створено експеримент '%s'", self.experiment_name)
        else:
            self.experiment_id = experiment.experiment_id
            logger.info("Використовується існуючий експеримент '%s'", self.experiment_name)

    def _train_single_run(self, params: dict, X_train, X_test, y_train, y_test) -> RunResult:
        with mlflow.start_run(experiment_id=self.experiment_id) as run:
            run_id = run.info.run_id
            logger.info("Запуск %s | C=%s, max_iter=%s", run_id, params["C"], params["max_iter"])

            mlflow.log_params(params)

            model = LogisticRegression(C=params["C"], max_iter=params["max_iter"], random_state=42)
            model.fit(X_train, y_train)

            y_pred = model.predict(X_test)
            y_proba = model.predict_proba(X_test)
            acc = accuracy_score(y_test, y_pred)
            loss = log_loss(y_test, y_proba)

            mlflow.log_metric("accuracy", acc)
            mlflow.log_metric("loss", loss)

            logger.info("accuracy=%.4f, loss=%.4f", acc, loss)

            return RunResult(run_id=run_id, accuracy=acc, loss=loss, params=params)

    def train(self):
        X, y = load_iris(return_X_y=True)
        X_train, X_test, y_train, y_test = train_test_split(X, y, test_size=0.2, random_state=42)

        results: list[RunResult] = []
        best_model = None
        best_result = None

        for params in self.HYPERPARAMS:
            result = self._train_single_run(params, X_train, X_test, y_train, y_test)
            self.publisher.push(result, self.experiment_name)
            results.append(result)

            model = LogisticRegression(C=params["C"], max_iter=params["max_iter"], random_state=42)
            model.fit(X_train, y_train)

            if best_result is None or result.accuracy > best_result.accuracy:
                best_result = result
                best_model = model

        logger.info("Найкращий запуск: %s (accuracy=%.4f)", best_result.run_id, best_result.accuracy)

        onnx_model = convert_sklearn(
            best_model,
            "iris_classifier",
            [("input", FloatTensorType([None, X_train.shape[1]]))],
        )
        model_bytes = onnx_model.SerializeToString()
        with open(MODEL_PATH, "wb") as f:
            f.write(model_bytes)

        checksum = hashlib.sha256(model_bytes).hexdigest()
        with open(CHECKSUM_PATH, "w") as f:
            f.write(checksum)
        logger.info("Модель збережено: %s (sha256: %s)", MODEL_PATH, checksum)

        reference_data = X_train.tolist()
        with open(REFERENCE_DATA_PATH, "w") as f:
            json.dump(reference_data, f)
        logger.info("Референсні дані збережено: %s", REFERENCE_DATA_PATH)

        with mlflow.start_run(experiment_id=self.experiment_id, run_id=best_result.run_id):
            import onnx
            onnx_model_proto = onnx.load(str(MODEL_PATH))
            mlflow.onnx.log_model(onnx_model_proto, artifact_path="model")
            mlflow.log_artifact(str(REFERENCE_DATA_PATH))
            mlflow.log_artifact(str(CHECKSUM_PATH))

            model_uri = f"runs:/{best_result.run_id}/model"
            mv = mlflow.register_model(model_uri, "iris-classifier")
            client = mlflow.MlflowClient()
            client.set_registered_model_alias("iris-classifier", "best_model", mv.version)
            logger.info("Модель зареєстровано: iris-classifier v%s (alias: best_model)", mv.version)

        logger.info("Готово! Виконано %d запусків.", len(results))


def main():
    trainer = Trainer(
        tracking_uri=os.environ.get("MLFLOW_TRACKING_URI", "http://localhost:5000"),
        pushgateway_url=os.environ.get("PUSHGATEWAY_URL", "http://localhost:9091"),
    )
    trainer.train()


if __name__ == "__main__":
    main()