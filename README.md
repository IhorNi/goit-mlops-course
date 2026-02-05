# goit-mlops-course

## Структура проєкту

```
.
├── inference.py            # Інференс: top-3 класи з ймовірностями
├── model/
│   ├── traced_model.pt        # TorchScript модель
│   └── imagenet_classes.json  # 1000 класів ImageNet
├── requirements.txt        # Залежності Python
├── Dockerfile.fat          # Docker-образ (повний)
├── Dockerfile.slim         # Docker-образ (оптимізований, multi-stage)
├── .dockerignore
├── scripts/
│   ├── save_model.py         # Збереження MobileNetV2 та ImageNet-міток
│   └── install_dev_tools.sh  # Скрипт налаштування середовища
├── pyproject.toml
└── example.jpg             # Тестове зображення
```

## install_dev_tools.sh

Bash-скрипт для автоматичного налаштування середовища DevOps та ML-розробки на Ubuntu/Debian.

### Що встановлює

- Docker та Docker Compose
- Python >= 3.12
- uv
- Python-бібліотеки: `django`, `torch`, `torchvision`, `pillow`

### Запуск

```bash
chmod +x scripts/install_dev_tools.sh
./scripts/install_dev_tools.sh
```

### Особливості

- **Ідемпотентний** — повторне виконання не встановлює вже наявні інструменти
- **Логування** — весь вивід зберігається у `install.log`
- **Перевірка версій** — після встановлення виводить підсумкову таблицю всіх версій

## Збереження моделі та інференс

```bash
python scripts/save_model.py
python inference.py example.jpg
```

## Docker

### Збірка образів

```bash
docker build -f Dockerfile.fat -t goit-mlops-fat .
docker build -f Dockerfile.slim -t goit-mlops-slim .
```

### Запуск контейнерів

```bash
docker run --rm -v $(pwd)/example.jpg:/app/example.jpg goit-mlops-fat example.jpg
docker run --rm -v $(pwd)/example.jpg:/app/example.jpg goit-mlops-slim example.jpg
```
