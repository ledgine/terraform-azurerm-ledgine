variable "product_name" {
  description = "Lowercase product name. It builds the resource group name (<name>-rg), so existing deployments keep cellarum, because changing it replaces the resource group. New installs can set ledgine."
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
