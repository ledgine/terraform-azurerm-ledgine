# Cellarum on Azure

Terraform (azurerm) for the Cellarum platform, mirroring the terraform-azurerm-reportmate shape. One repo, one resource group. The default and production install target; AWS and self-hosted Docker live in `terraform-aws-cellarum` and `selfhosted-docker-cellarum`.

Planned resources, added as the platform needs them: PostgreSQL Flexible Server, container hosting for the API and MCP server (Container Apps or App Service), Key Vault with app settings as Key Vault references, Log Analytics, Front Door if the web app needs it. Deploy identity: managed identity, never service-principal secrets.

Initialize with a real backend config first:

```
cp backend.tf.example backend.tf
terraform init
```

For an isolated fictional demonstration with HTTPS hosting, a private API and PostgreSQL, use the separate [demo environment](demo/README.md). Its state and resources are independent of this scaffold.
