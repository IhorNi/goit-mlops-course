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

### Видалення інфраструктури

```bash
cd eks-vpc-cluster/eks
terraform destroy

cd ../vpc
terraform destroy

cd ../storage
aws s3 rm s3://bucket-name --recursive
aws s3api delete-object --bucket bucket-name --key "eks/terraform.tfstate" --version-id "null"
aws s3api delete-object --bucket bucket-name --key "vpc/terraform.tfstate" --version-id "null"
terraform destroy
```
