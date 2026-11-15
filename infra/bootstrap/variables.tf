variable "project" {
  type    = string
  default = "fraud-api"
}

variable "region" {
  type        = string
  description = "AWS Asia Pacific (Malaysia). Change to ap-southeast-1 if a service is missing."
  default     = "ap-southeast-5"
}

variable "budget_usd" {
  type    = string
  default = "1"
}

variable "alert_email" {
  type        = string
  description = "Where budget alerts go. Set in terraform.tfvars (gitignored)."
}
