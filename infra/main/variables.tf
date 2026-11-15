variable "project" {
  type    = string
  default = "fraud-api"
}

variable "region" {
  type    = string
  default = "ap-southeast-5"
}

variable "github_repo" {
  type        = string
  description = "owner/name of the repo allowed to deploy via OIDC"
  default     = "zeeqy/cicd-cloud-deploy"
}

variable "image_tag" {
  type        = string
  description = "Image the function is created with. Only used on first apply; CI deploys after that."
  default     = "bootstrap"
}

variable "alert_email" {
  type        = string
  description = "Email for CloudWatch alarms (confirm the SNS subscription email). Set in terraform.tfvars."
}

variable "memory_mb" {
  type    = number
  default = 1024 # more memory = more CPU on Lambda; SHAP + pandas cold start needs it
}
