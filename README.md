# AIOps Quality Project

End-to-end MLOps система: FastAPI inference-сервіс з детектором дрейфу, автоматичним retrain через GitLab CI, GitOps-деплоєм через ArgoCD + Helm, та моніторингом через Prometheus + Grafana + Loki.

## Архітектура

```
┌─────────────┐    drift     ┌──────────────┐    new image    ┌────────────┐
│  FastAPI     │──────────►  │  GitLab CI   │──────────────► │  ECR       │
│  /predict    │             │  retrain →   │                │            │
│  + drift     │             │  build →     │                └─────┬──────┘
│  detector    │             │  push        │                      │
└──────────────┘             └──────────────┘                      │
       ▲                                                           │
       │                     ┌──────────────┐    auto-sync         │
       └─────────────────────│  ArgoCD      │◄─────────────────────┘
                             │  (Helm)      │
                             └──────────────┘
```

| Компонент | Опис |
|-----------|------|
| **FastAPI** | Inference-сервіс (Iris LogisticRegression, ONNX) |
| **Alibi Detect** | KSTest детектор дрейфу вхідних даних |
| **MLflow** | Трекінг експериментів тренування |
| **Helm** | Чарт для деплою FastAPI-сервісу |
| **ArgoCD** | GitOps-деплой з автоматичною синхронізацією |
| **Prometheus + Grafana** | Метрики: запити, latency, drift events |
| **Loki + Promtail** | Збір логів з stdout подів |
| **GitLab CI** | Retrain моделі → збірка Docker-образу → push в ECR |

## Структура проєкту

```
goit-mlops-course/
├── terraform/
│   ├── storage/          # S3 bucket для Terraform state
│   ├── vpc/              # VPC з public/private subnets
│   ├── eks/              # EKS кластер (Kubernetes 1.31)
│   ├── argocd/           # ArgoCD встановлення через Helm
│   └── ecr/              # ECR реєстр для Docker-образів
├── app/
│   └── main.py           # FastAPI inference + drift detection
├── model/
│   └── train.py          # Тренування LogisticRegression → ONNX → MLflow
├── helm/
│   ├── Chart.yaml
│   ├── values.yaml
│   └── templates/
│       ├── deployment.yaml
│       └── service.yaml
├── .gitlab-ci.yml        # CI: retrain → build → push → update helm
├── Dockerfile
├── requirements.txt      # Залежності FastAPI-сервісу
├── scripts/
│   └── install_dev_tools.sh
└── README.md
```

**Пов'язані репозиторії:**
- [goit-mlops-argo](https://github.com/IhorNi/goit-mlops-argo) — ArgoCD Application маніфести (MLflow, MinIO, Prometheus, Grafana, Loki, FastAPI-сервіс)
- [goit-mlops-course на GitLab](https://gitlab.com/ihor-nikolskyi-group/goit-mlops-course) — дзеркало для GitLab CI

**Пов'язаний репозиторій:** [goit-mlops-argo](https://github.com/IhorNi/goit-mlops-argo) — маніфести ArgoCD Applications (MLflow, MinIO, Prometheus, Grafana).

---

## Встановлення інструментів

```bash
chmod +x scripts/install_dev_tools.sh
./scripts/install_dev_tools.sh
```

**Налаштування AWS CLI:**
```bash
aws configure
# AWS Access Key ID: <ваш ключ>
# AWS Secret Access Key: <ваш секретний ключ>
# Default region: us-east-1
# Default output format: json
```

---

## Розгортання інфраструктури

### 1. S3 bucket для стану Terraform

```bash
cd terraform/storage
terraform init
terraform apply
```

### 2. VPC

```bash
cd ../vpc
terraform init
terraform apply
```

### 3. EKS кластер

```bash
cd ../eks
terraform init
terraform apply
```

### 4. Підключення до кластера

```bash
aws eks --region us-east-1 update-kubeconfig --name goit --alias goit-eks
kubectl config use-context goit-eks
kubectl get nodes
```

Очікуваний результат:
```
NAME                         STATUS   ROLES    AGE     VERSION
ip-10-0-2-105.ec2.internal   Ready    <none>   3m28s   v1.31.13-eks-ecaa3a6
ip-10-0-4-158.ec2.internal   Ready    <none>   3m10s   v1.31.13-eks-ecaa3a6
```

### 5. ECR реєстр

```bash
cd ../ecr
terraform init
terraform apply
```

Збережіть `repository_url` з output — він потрібен для Helm values та GitLab CI:
```bash
terraform output repository_url
```

### 6. ArgoCD

```bash
cd ../argocd
terraform init
terraform apply
```

**Перевірка:**
```bash
kubectl get pods -n infra-tools
```

**Отримання паролю:**
```bash
kubectl -n infra-tools get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo
```

**Доступ через port-forward:**
```bash
kubectl port-forward svc/argocd-server -n infra-tools 8080:80
```

Відкрийте http://localhost:8080, логін: `admin` / пароль з кроку вище.

---

## Тренування моделі (перший раз)

Перед збіркою Docker-образу потрібно натренувати модель локально.

```bash
# Port-forward до MLflow та PushGateway
kubectl port-forward svc/mlflow-tracking -n application 5000:5000 &
kubectl port-forward svc/pushgateway -n monitoring 9091:9091 &

# Встановити залежності тренування
cd model
pip install -r requirements.txt

# Запустити тренування
python train.py
```

Результат — 3 файли в `model/`:
- `model.onnx` — натренована модель (LogisticRegression на Iris)
- `reference_data.json` — референсні дані для drift detection
- `model.sha256` — контрольна сума моделі

Все автоматично логується в MLflow (http://localhost:5000).

---

## Збірка та запуск Docker-образу

```bash
# Отримати ECR URL
ECR_URL=$(cd terraform/ecr && terraform output -raw repository_url)

# Логін в ECR
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin $ECR_URL

# Збірка (model.onnx, reference_data.json, model.sha256 мають існувати в model/)
docker build -t $ECR_URL:v1 .
docker push $ECR_URL:v1
```

Оновіть `helm/values.yaml`:
```yaml
image:
  repository: <ECR_URL>
  tag: "v1"
```

---

## Налаштування GitLab CI

### Змінні CI/CD

В GitLab → Settings → CI/CD → Variables додайте:

| Змінна | Тип | Значення | Protected | Masked |
|--------|-----|----------|-----------|--------|
| `AWS_ACCESS_KEY_ID` | Variable | AWS ключ доступу | Yes | Yes |
| `AWS_SECRET_ACCESS_KEY` | Variable | AWS секретний ключ | Yes | Yes |
| `AWS_DEFAULT_REGION` | Variable | `us-east-1` | No | No |
| `ECR_REGISTRY` | Variable | `<account-id>.dkr.ecr.us-east-1.amazonaws.com` | No | No |

### Pipeline trigger token (для автоматичного retrain при drift)

В GitLab → Settings → CI/CD → Pipeline trigger tokens:
1. Створіть новий trigger token
2. Збережіть token та project ID

Ці значення потрібні в Helm values для FastAPI-сервісу:
```yaml
env:
  GITLAB_TRIGGER_TOKEN: "<trigger-token>"
  GITLAB_PROJECT_ID: "<project-id>"
```

**Увага:** для production `GITLAB_TRIGGER_TOKEN` краще зберігати в Kubernetes Secret, а не у відкритому вигляді в `values.yaml`. Для навчального проєкту допустимо в values.

### Як працює pipeline

Pipeline запускається **вручну** або **автоматично** через webhook від FastAPI при виявленні drift:

1. **`retrain-model`** — запускає `python model/train.py`, генерує `model.onnx`, `reference_data.json`, `model.sha256`
2. **`build-and-push`** — збирає Docker-образ з новою моделлю, пушить в ECR
3. **`update-helm`** — оновлює `image.tag` в `helm/values.yaml`, пушить зміну в Git

ArgoCD auto-sync підхоплює оновлений Helm-чарт → перезапускає под з новим образом.

---

## Деплой через ArgoCD

ArgoCD Application для FastAPI-сервісу визначається в [goit-mlops-argo](https://github.com/IhorNi/goit-mlops-argo) (`namespace/application/aiops-quality-project.yaml`) і вказує на `helm/` директорію цього репозиторію.

Після push в Git, ArgoCD автоматично синхронізує:
```bash
kubectl -n infra-tools get applications | grep aiops
```

### Port-forward до сервісу

```bash
kubectl port-forward svc/aiops-quality-project -n application 8000:8000
```

### Тестування inference

```bash
curl -X POST http://localhost:8000/predict \
  -H "Content-Type: application/json" \
  -d '{"features": [5.1, 3.5, 1.4, 0.2]}'
```

Очікувана відповідь:
```json
{"prediction": 0, "drift_detected": false}
```

### Health check

```bash
curl http://localhost:8000/health
```

---

## Перевірка детектора дрейфу

Надішліть запити з аномальними даними:

```bash
for i in $(seq 1 60); do
  curl -s -X POST http://localhost:8000/predict \
    -H "Content-Type: application/json" \
    -d '{"features": [50.0, 35.0, 14.0, 2.0]}'
done
```

Після 50 запитів (налаштовується `DRIFT_SAMPLE_SIZE`) детектор спрацює.

**Перевірка в логах:**
```bash
kubectl logs -l app=aiops-quality-project -n application | grep "Drift detected"
```

**Перевірка метрики:**
```bash
curl http://localhost:8000/metrics | grep drift_detected_total
```

---

## Видалення інфраструктури

```bash
cd terraform/argocd
terraform destroy

cd ../eks
terraform destroy

cd ../vpc
terraform destroy

cd ../ecr
terraform destroy

cd ../storage
aws s3 rm s3://mlops-tfstate-iniko --recursive
terraform destroy
```