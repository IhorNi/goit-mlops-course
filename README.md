### Встановлення інструментів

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

### Розгортання інфраструктури

**1. Створення S3 bucket для стану Terraform:**
```bash
cd eks-vpc-cluster/storage
terraform init
terraform apply
```

**2. Розгортання VPC:**
```bash
cd ../vpc
terraform init
terraform apply
```

**3. Розгортання EKS:**
```bash
cd ../eks
terraform init
terraform apply
```

**4. Розгортання ArgoCD:**
```bash
cd ../../argocd
terraform init
terraform apply -target=kubernetes_namespace.argo -target=helm_release.argo
terraform apply
```

### Підключення до EKS кластера

```bash
aws eks --region us-east-1 update-kubeconfig --name goit --alias goit-eks
kubectl config use-context goit-eks
kubectl get nodes
```

Приклад результату `kubectl get nodes`
```
NAME                         STATUS   ROLES    AGE     VERSION
ip-10-0-2-105.ec2.internal   Ready    <none>   3m28s   v1.31.13-eks-ecaa3a6
ip-10-0-4-158.ec2.internal   Ready    <none>   3m10s   v1.31.13-eks-ecaa3a6
```

### Доступ до ArgoCD

Після успішного `terraform apply`:

1. Перевірте, що pod'и працюють:
```bash
kubectl get pods -n infra-tools
```

```
NAME                                                READY   STATUS    RESTARTS   AGE
argocd-application-controller-0                     1/1     Running   0          3m13s
argocd-applicationset-controller-5cb8fdf696-kxmc6   1/1     Running   0          3m14s
argocd-dex-server-54c8479757-tlhq7                  1/1     Running   0          3m14s
argocd-notifications-controller-84b6b6bd94-z8926    1/1     Running   0          3m14s
argocd-redis-5df666d7dd-l2vtl                       1/1     Running   0          3m15s
argocd-repo-server-564b5c559f-rmj9z                 1/1     Running   0          3m14s
argocd-server-7cbd748975-jpg8p                      1/1     Running   0          3m14s
```

2. Отримайте пароль для входу:
```bash
kubectl -n infra-tools get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d
```

3. Відкрийте доступ через port-forward:
```bash
kubectl port-forward svc/argocd-server -n infra-tools 8080:80
```

4. У браузері відкрийте: http://localhost:8080 ![argo_landing.png](assets/argo.png)
5. Увійдіть:
   - **username:** `admin`
   - **password:** те, що отримали на кроці 2

### Перевірка деплою MLflow через ArgoCD

Після того як ArgoCD працює, ApplicationSet автоматично підхоплює маніфести з Git-репозиторію:

**Git-репозиторій з маніфестами:** https://github.com/IhorNi/goit-mlops-argo

1. Перевірте, що ApplicationSet створений:
```bash
kubectl -n infra-tools get applicationsets
```

2. Перевірте, що Applications створені:
```bash
kubectl -n infra-tools get applications
```

```
NAME             SYNC STATUS   HEALTH STATUS
mlflow           Synced        Healthy
ns-application   Synced        Healthy
ns-infra-tools   Synced        Healthy
```

3. Перевірте, що pod'и MLflow запущені:
```bash
kubectl get pods -n application
```

```
NAME                               READY   STATUS    RESTARTS   AGE
mlflow-minio-8665d48665-wrlxb      1/1     Running   0          2m
mlflow-postgresql-0                1/1     Running   0          2m
mlflow-run-59ccc9bdd4-qc6gq        1/1     Running   0          2m
mlflow-tracking-85fcd75bd4-spjnb   1/1     Running   0          2m
```

4. Отримайте облікові дані MLflow:
```bash
kubectl -n application get secret mlflow-tracking -o jsonpath='{.data.admin-user}' | base64 -d; echo
kubectl -n application get secret mlflow-tracking -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

5. Відкрийте доступ через port-forward:
```bash
kubectl port-forward svc/mlflow-tracking -n application 5000:5000
```

6. У браузері відкрийте: http://localhost:5000
7. Увійдіть з обліковими даними, отриманими на кроці 4
![mlflow.png](assets/mlflow.png)
![argo-2.png](assets/argo-2.png)


### Видалення інфраструктури

```bash
cd argocd
terraform destroy

cd ../eks-vpc-cluster/eks
terraform destroy

cd ../vpc
terraform destroy

cd ../storage
aws s3 rm s3://mlops-tfstate-iniko --recursive
aws s3api delete-object --bucket mlops-tfstate-iniko --key "eks/terraform.tfstate" --version-id "null"
aws s3api delete-object --bucket mlops-tfstate-iniko --key "vpc/terraform.tfstate" --version-id "null"
aws s3api delete-object --bucket mlops-tfstate-iniko --key "argocd/terraform.tfstate" --version-id "null"
terraform destroy
```
