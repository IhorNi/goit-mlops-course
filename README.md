# AIOps Quality Project

End-to-end MLOps система: FastAPI inference-сервіс з детектором дрейфу, автоматичним retrain через GitLab CI, GitOps-деплоєм через ArgoCD + Helm, та моніторингом через Prometheus + Grafana + Loki.

## Структура проєкту

```
goit-mlops-course/
├── terraform/
│   ├── storage/          # S3 bucket для Terraform state
│   ├── vpc/              # VPC з public/private subnets
│   ├── eks/              # EKS кластер (Kubernetes 1.31)
│   ├── argocd/           # ArgoCD встановлення через Helm
│   └── ecr/              # ECR реєстр для Docker-образів
├── scripts/
│   └── install_dev_tools.sh
└── README.md
```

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