# Конвергентная Production-инфраструктура (PaaS + IaaS) в VK Cloud

Проект автоматизированного развёртывания отказоустойчивой Production-инфраструктуры в облачной платформе **VK Cloud** с использованием инструментов Infrastructure as Code (**Terraform** и **Ansible**).

Выполнила: **Леонтьева Ангелина**, группа **4ИБ2**, АНО ПО «ИТ ХАБ».

---

## Архитектура инфраструктуры

| Компонент | Тип / Конфигурация | Зона доступности | Внутренний IP | Группа безопасности (Ingress) |
|---|---|---|---|---|
| `haproxy-leonteva` | IaaS (ВМ `STD3-1-2`) | Москва (`MS1`) | `192.168.160.177` | `haproxy_sg`: TCP `80`, `443`, `22` |
| `app1-leonteva` | IaaS (ВМ `STD3-1-2`) | Москва (`PA2`) | `192.168.160.161` | `app_sg`: TCP `5000`, `22` строго от `haproxy_sg` |
| `app2-leonteva` | IaaS (ВМ `STD3-1-2`) | Москва (`ME1`) | `192.168.160.145` | `app_sg`: TCP `5000`, `22` строго от `haproxy_sg` |
| `mysql-leonteva` | СУБД MySQL 8.0 (`STD3-1-2`, 10 ГБ `ceph-ssd`) | Москва (`MS1`) | `192.168.160.129` | `db_sg`: TCP `3306` строго от `app_sg` |

Приватная сеть: `prod-net` (SDN `sprut`), подсеть `prod-subnet` (`192.168.160.0/24`), маршрутизатор `prod-router` с выходом в `internet`.

---

## Структура репозитория

```text
.
├── .gitignore
├── README.md
├── terraform/
│   ├── main.tf                      # Сеть, Security Groups, 3 ВМ в зонах MS1/PA2/ME1 и MySQL 8.0
│   ├── variables.tf                 # Входные переменные Terraform
│   ├── provider.tf.example          # Шаблон провайдера VK Cloud (без секретов)
│   └── database_paas.tf.example     # Альтернативный манифест PaaS vkcs_db_instance (MySQL 8.0)
└── ansible/
    ├── ansible.cfg                  # Конфигурация Ansible
    ├── inventory.ini                # Инвентарь узлов haproxy и app
    ├── site.yml                     # Главный плейбук развёртывания
    ├── group_vars/
    │   ├── all/vars.yml             # Общие переменные (IP HAProxy, порт Flask, домен)
    │   └── app/
    │       ├── vars.yml             # Переменные бэкенд-серверов
    │       └── vault.yml            # Зашифрованные реквизиты MySQL (Ansible Vault AES256)
    └── roles/
        ├── hardening/               # Базовый харденинг ОС: UFW, SSH только по ключам, Fail2ban
        ├── backend/                 # Установка Flask (simple-webapp-flask), Gunicorn/systemd, БД
        └── haproxy/                 # Балансировка roundrobin, health check, SSL/TLS (Let's Encrypt)
```

---

## Быстрый старт

### 1. Развёртывание инфраструктуры (Terraform)
```bash
# Подключите OpenStack RC-файл сервисной учётной записи VK Cloud
source ~/tf-user-openrc.sh

cd terraform
cp provider.tf.example provider.tf
terraform init
terraform validate
terraform apply
terraform output
```

### 2. Просмотр зашифрованных секретов (Ansible Vault)
Все реквизиты подключения к MySQL (`vault_db_host`, `vault_db_port`, `vault_db_name`, `vault_db_user`, `vault_db_password`) зашифрованы в `ansible/group_vars/app/vault.yml` с использованием алгоритма **AES-256** (`$ANSIBLE_VAULT;1.1;AES256`).

Для просмотра содержимого выполните:
```bash
cd ansible
ansible-vault view group_vars/app/vault.yml
```
*(Пароль Ansible Vault передаётся преподавателю отдельно в комментарии к сдаче работы.)*

### 3. Конфигурация серверов (Ansible)
```bash
cd ansible
ansible-galaxy collection install community.general
ansible all -m ping
ansible-playbook site.yml --ask-vault-pass
```

---

## Список использованных источников

1. Документация Terraform Provider для VK Cloud (`vk-cs/vkcs`): https://registry.terraform.io/providers/vk-cs/vkcs/latest/docs
2. Руководство VK Cloud по работе с Terraform и сетями SDN Sprut: https://cloud.vk.com/docs/tools-for-using-services/terraform
3. Репозиторий приложения Simple WebApp Flask: https://github.com/mmumshad/simple-webapp-flask
4. Официальная документация Ansible и Ansible Vault: https://docs.ansible.com/ansible/latest/vault_guide/index.html
5. Документация HAProxy Configuration Manual: https://docs.haproxy.org/
6. Документация Certbot и Let's Encrypt (выпуск SSL/TLS-сертификатов): https://eff-certbot.readthedocs.io/
7. Руководство по базовому харденингу Ubuntu (UFW, OpenSSH, Fail2ban): https://ubuntu.com/server/docs/security-introduction
