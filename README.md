# AIOps Quality Project

End-to-end MLOps система: FastAPI inference-сервіс з детектором дрейфу, автоматичним retrain через GitLab CI, GitOps-деплоєм через ArgoCD + Helm, та моніторингом через Prometheus + Grafana + Loki.

## Архітектура

```
┌──────────────┐    drift    ┌──────────────┐    new image   ┌────────────┐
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
ip-10-0-2-23.ec2.internal    Ready    <none>   2m7s   v1.34.4-eks-f69f56f
ip-10-0-4-242.ec2.internal   Ready    <none>   2m2s   v1.34.4-eks-f69f56f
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

Оновіть repository в `helm/values.yaml`

### 6. ArgoCD

```bash
cd ../argocd
terraform init
terraform apply -target=kubernetes_namespace.argo -target=helm_release.argo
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

### 7. Додати GitLab репозиторій до ArgoCD

ArgoCD потребує доступу до приватного GitLab-репозиторію. Спочатку створіть [Personal Access Token](https://gitlab.com/-/user_settings/personal_access_tokens) з правами `read_repository`.

![argo_0.png](assets/argo_0.png)

---

## Перший запуск сервісу (bootstrap)

Після розгортання ArgoCD, ApplicationSet автоматично створює Application для FastAPI-сервісу, але pod не запуститься поки немає Docker-образу в ECR. Перший раз потрібно зібрати і запушити образ вручну, тому що:

- CI `retrain-model` job генерує артефакти моделі
- CI `build-and-push` job збирає Docker-образ
- Але CI запускається вручну або через drift — а образу в ECR ще немає для запуску поду

Виконайте наступні кроки для першого запуску (bootstrap).

![argo_1.png](assets/argo_1.png)

### 8. Тренування моделі

```bash
# Port-forward до MLflow, MinIO та PushGateway (ArgoCD вже задеплоїв їх)
kubectl port-forward svc/mlflow -n application 5000:5000 &
kubectl port-forward svc/minio -n application 9000:9000 &
kubectl port-forward svc/pushgateway-prometheus-pushgateway -n monitoring 9091:9091 &

# Налаштування доступу до MinIO (S3-сумісне сховище для артефактів MLflow)
export MLFLOW_S3_ENDPOINT_URL=http://localhost:9000
export AWS_ACCESS_KEY_ID=minio
export AWS_SECRET_ACCESS_KEY=minio123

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
![mlflow_1.png](assets/mlflow_1.png)

![mlflow2.png](assets/mlflow2.png)

### 9. Збірка та push Docker-образу

```bash
cd ..

# Логін в ECR
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin 552148615075.dkr.ecr.us-east-1.amazonaws.com

# Збірка (model.onnx, reference_data.json, model.sha256 мають існувати в model/)
docker build --platform linux/amd64 -t 552148615075.dkr.ecr.us-east-1.amazonaws.com/aiops-quality-project:v1 .
docker push 552148615075.dkr.ecr.us-east-1.amazonaws.com/aiops-quality-project:v1
```

### 10. Оновити tag та push в Git

Оновіть `helm/values.yaml`:
```yaml
image:
  tag: "v1"
```

```bash
git add .
git commit -m "fp: set image tag v1"
git push gitlab final-project
```

ArgoCD auto-sync підхопить зміну і запустить под з новим образом.

### 11. Перевірка

```bash
kubectl get pods -n application | grep aiops
kubectl -n infra-tools get applications aiops-quality-project
```

```
kubectl port-forward svc/aiops-quality-project -n application 8000:8000

curl http://localhost:8000/health
{"status":"ok"}

curl -X POST http://localhost:8000/predict -H "Content-Type: application/json" -d '{"features": [5.1, 3.5, 1.4, 0.2]}'
{"prediction":0,"drift_detected":false}
```

---

## Налаштування GitLab CI

CI pipeline виконується **всередині EKS кластера** через self-hosted GitLab Runner. Це дозволяє CI-джобам звертатися до внутрішніх сервісів (MLflow, MinIO, PushGateway) без необхідності їх експонування назовні.

### 12. GitLab Runner в EKS

#### Створення раннера в GitLab

1. Перейдіть в GitLab → Settings → CI/CD → Runners
2. Натисніть **New project runner**
3. Вкажіть tag: `eks`
4. Натисніть **Create runner**
5. Скопіюйте authentication token (починається з `glrt-`)

#### Створення Kubernetes Secret

```bash
kubectl create secret generic gitlab-runner-secret \
  --namespace infra-tools \
  --from-literal=runner-token="glrt-xxxxxxxxxxxxxxxxxxxx" \
  --from-literal=runner-registration-token=""
```

Замініть `glrt-xxxxxxxxxxxxxxxxxxxx` на ваш токен. Ключ `runner-registration-token` має бути присутній (навіть порожній) — Helm-чарт монтує обидва ключі.

#### Деплой через ArgoCD

GitLab Runner деплоїться автоматично через ArgoCD. Маніфест знаходиться в [goit-mlops-argo](https://github.com/IhorNi/goit-mlops-argo) (`namespace/infra-tools/gitlab-runner.yaml`).

Після push маніфесту в goit-mlops-argo, ArgoCD auto-sync розгорне раннер:

```bash
kubectl get pods -n infra-tools | grep gitlab-runner
```

Очікуваний результат — под у статусі `Running`. Раннер з'явиться як online в GitLab → Settings → CI/CD → Runners.

![argo_3.png](assets/argo_3.png)

**Чому self-hosted runner?** CI-джоби потребують доступу до MLflow, MinIO та PushGateway для повного трекінгу тренування. Runner всередині кластера звертається до сервісів через внутрішні DNS-імена (наприклад, `mlflow.application.svc.cluster.local:5000`), тому нічого не потрібно експонувати назовні.

![gitlab_runner.png](assets/gitlab_runner.png)

### 13. Змінні CI/CD

В GitLab → Settings → CI/CD → Variables додайте:

| Змінна | Тип | Значення | Protected | Masked |
|--------|-----|----------|-----------|--------|
| `AWS_ACCESS_KEY_ID` | Variable | AWS ключ доступу (для ECR) | No* | Yes |
| `AWS_SECRET_ACCESS_KEY` | Variable | AWS секретний ключ (для ECR) | No* | Yes |
| `AWS_DEFAULT_REGION` | Variable | `us-east-1` | No | No |
| `ECR_REGISTRY` | Variable | `552148615075.dkr.ecr.us-east-1.amazonaws.com` | No | No |
| `MINIO_ACCESS_KEY_ID` | Variable | MinIO access key (для MLflow artifacts) | No* | Yes |
| `MINIO_SECRET_ACCESS_KEY` | Variable | MinIO secret key (для MLflow artifacts) | No* | Yes |

\* Protected = Yes працює лише для protected branches. Якщо `final-project` не protected — встановіть No, інакше runner не побачить змінні.

**Дозвіл на push з CI:** `update-helm` job пушить оновлений `helm/values.yaml` в репозиторій. Для цього потрібно дозволити CI job token робити push: GitLab → Settings → CI/CD → Token permissions → увімкніть **"Allow CI job token to push to this repository"**.

**Примітка:** `retrain-model` job використовує `MINIO_*` credentials для доступу до MLflow artifact storage. `build-and-push` job використовує `AWS_*` credentials для push в ECR.

### 14. Pipeline trigger token (для автоматичного retrain при drift)

В GitLab → Settings → CI/CD → Pipeline trigger tokens:
1. Створіть новий trigger token
2. Збережіть token та project ID (видно в Settings → General)

Створіть Kubernetes Secret з токеном та project ID:
```bash
kubectl create secret generic gitlab-trigger-secret \
  --namespace application \
  --from-literal=GITLAB_TRIGGER_TOKEN="<trigger-token>" \
  --from-literal=GITLAB_PROJECT_ID="<project-id>"
```

Helm-чарт автоматично підключить ці значення з секрету (налаштовано через `gitlabSecret` в `values.yaml`). ArgoCD auto-sync оновить pod, і FastAPI зможе тригерити CI pipeline при виявленні drift.


### Як працює pipeline

Pipeline запускається **вручну** (з GitLab UI) або **автоматично** через webhook від FastAPI при виявленні drift.

**Стадії:**

1. **`retrain-model`** — тренує модель з повним MLflow-трекінгом (в кластері):
   - Підключається до MLflow (`mlflow.application.svc.cluster.local:5000`)
   - Зберігає артефакти в MinIO (`minio.application.svc.cluster.local:9000`)
   - Пушить метрики в PushGateway (`pushgateway-prometheus-pushgateway.monitoring.svc.cluster.local:9091`)
   - Генерує `model.onnx`, `reference_data.json`, `model.sha256`
   - При trigger від drift — запускається автоматично; інакше — вручну

2. **`build-and-push`** — збирає Docker-образ через [Kaniko](https://github.com/GoogleContainerTools/kaniko) (без Docker daemon, без privileged pods):
   - Використовує артефакти з попередньої стадії
   - Пушить образ в ECR з тегом `$CI_COMMIT_SHORT_SHA`
   - Kaniko має вбудовану підтримку ECR аутентифікації через AWS env vars

3. **`update-helm`** — оновлює `image.tag` в `helm/values.yaml`, пушить зміну в Git

ArgoCD auto-sync підхоплює оновлений Helm-чарт → перезапускає под з новим образом.

### **Ручний** запуск пайплайну

![gitlab_1.png](assets/gitlab_1.png)

В результаті `retrain-model` отримуємо нову модель, яка використається для нового образу, з відповідним тегом

![ecr_1.png](assets/ecr_1.png)

Після чого оновлюється helm FastAPI сервісу

![gitlab_2.png](assets/gitlab_2.png)

### Автоматичний запуск пайплайну

```
Drift detected → FastAPI POST → GitLab trigger API → Pipeline starts
```


Надішліть запити з аномальними даними:

```bash
kubectl port-forward svc/aiops-quality-project -n application 8000:8000
```

```bash
for i in $(seq 1 60); do
  curl -s -X POST http://localhost:8000/predict \
    -H "Content-Type: application/json" \
    -d '{"features": [50.0, 35.0, 14.0, 2.0]}'
done
```

Після 50 запитів (налаштовується `DRIFT_SAMPLE_SIZE`) детектор спрацює.

**Перевірка метрики:**
```bash
curl http://localhost:8000/metrics | grep drift_detected_total
drift_detected_total 1.0
```

**Перевірка ci pipeline** - містить `trigger token` комміт `ad39db7f`

![gitlab_3.png](assets/gitlab_3.png)

![ecr_2.png](assets/ecr_2.png)

![gitlab_4.png](assets/gitlab_4.png)

![argo_4.png](assets/argo_4.png)
---

## Моніторинг: Grafana + Loki

### Доступ до Grafana

```bash
kubectl port-forward svc/prometheus-operator-grafana -n monitoring 3000:80
```

Відкрийте http://localhost:3000, логін: `admin` / `prom-operator`

### Логи (Loki)

1. Перейдіть в Explore (іконка компаса в sidebar)
2. Оберіть **Loki** datasource
3. Запит: `{app="aiops-quality-project"}`

![loki.png](assets/loki.png)

![loki_2.png](assets/loki_2.png)

### Метрики (Prometheus)

В Explore оберіть **Prometheus** datasource:

| Метрика | Запит |
|---------|-------|
| Request rate | `rate(inference_requests_total[5m])` |
| Latency p95 | `histogram_quantile(0.95, rate(inference_latency_seconds_bucket[5m]))` |
| Drift events | `drift_detected_total` |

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