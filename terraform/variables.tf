variable "ssh_public_key_path" {
  description = "Путь к публичному SSH-ключу для доступа к ВМ"
  type        = string
  default     = "~/.ssh/prod_infra_ed25519.pub"
}

variable "vm_flavor" {
  description = "Конфигурация виртуальных машин VK Cloud"
  type        = string
  default     = "STD3-1-2"
}

variable "db_name" {
  description = "Имя создаваемой базы данных MySQL"
  type        = string
  default     = "flask_app_db"
}

variable "db_user" {
  description = "Пользователь базы данных приложения"
  type        = string
  default     = "flask_user"
}

variable "db_password" {
  description = "Пароль пользователя MySQL (передавать через TF_VAR_db_password)"
  type        = string
  sensitive   = true
}
