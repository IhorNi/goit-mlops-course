# MLOps: Автоматизоване тренування моделей

## Архітектура

```
GitLab CI (push)
     │
     ▼
Step Function: mlops-train-automation-pipeline
     │
     ├── ValidateData  → Lambda: mlops-train-automation-validate
     │
     └── LogMetrics    → Lambda: mlops-train-automation-log-metrics
```

## Структура проєкту

```
├── terraform/
│   ├── main.tf          # IAM ролі, Lambda, Step Function
│   ├── variables.tf     # Змінні
│   └── lambda/
│       ├── validate.py
│       ├── log_metrics.py
│       ├── validate.zip
│       └── log_metrics.zip
├── .gitlab-ci.yml
└── README.md
```

---

## Налаштування AWS CLI

```bash
aws configure
# AWS Access Key ID: <ваш ключ>
# AWS Secret Access Key: <ваш секретний ключ>
# Default region: us-east-1
# Default output format: json
```

---

## 1. Збірка Lambda-архівів

```bash
cd terraform/lambda
zip validate.zip validate.py
zip log_metrics.zip log_metrics.py
```

---

## 2. Розгортання інфраструктури через Terraform

```bash
cd terraform
terraform init
terraform apply
```

Після успішного `apply` скопіюйте значення `state_machine_arn` з виводу — воно знадобиться для GitLab CI.

### Видалення інфраструктури

```bash
cd terraform
terraform destroy
```

---

## 3. Перевірка Step Function через AWS Console

1. Відкрийте **AWS Console → Step Functions → State machines**

![step_function_1.png](assets/step_function_1.png)

2. Знайдіть `mlops-train-automation-pipeline` та натисніть на нього

![step_function_2.png](assets/step_function_2.png)
3. Натисніть **Start execution**
4. Введіть JSON вхідних даних (приклад нижче) та натисніть **Start execution**

```json
{
  "source": "manual",
  "commit": "abc1234"
}
```
5. Після запуску відкриється сторінка виконання — перевірте:

![step_function_3.png](assets/step_function_3.png)

---

## 4. GitLab CI

### Як працює job `train-model`

При кожному `push` у репозиторій GitLab CI:
1. Запускає контейнер `amazon/aws-cli:2.15.0`
2. Автентифікується в AWS через змінні `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY`
3. Викликає `aws stepfunctions start-execution` з унікальним ім'ям `train-<timestamp>`
4. Передає JSON з джерелом запуску та хешем коміту
5. Перевірити результат можна в **AWS Console → Step Functions → mlops-train-automation-pipeline → Executions**

![gitlab.png](assets/gitlab.png)

![step_function_4.png](assets/step_function_4.png)

### Необхідні змінні (GitLab → Settings → CI/CD → Variables)

| Змінна                  | Опис                                           |
|-------------------------|------------------------------------------------|
| `AWS_ACCESS_KEY_ID`     | AWS Access Key ID                              |
| `AWS_SECRET_ACCESS_KEY` | AWS Secret Access Key                          |
| `AWS_DEFAULT_REGION`    | AWS регіон (наприклад, `us-east-1`)            |
| `STATE_MACHINE_ARN`     | ARN Step Function (з виводу `terraform apply`) |

### Приклад JSON, що передається через CI

```json
{
  "source": "gitlab-ci",
  "commit": "a1b2c3d4"
}
```
