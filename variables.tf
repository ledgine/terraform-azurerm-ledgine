variable "product_name" {
  description = "Lowercase product name"
  type        = string
  default     = "cellarum"
}

variable "location" {
  type    = string
  default = "canadacentral"
}

variable "tags" {
  type    = map(string)
  default = {}
}
