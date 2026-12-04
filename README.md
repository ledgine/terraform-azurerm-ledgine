# Ledgine on Azure

[Repository wiki](wiki/README.md)

Terraform (azurerm) for the Ledgine platform, mirroring the terraform-azurerm-reportmate shape. One repo, one resource group. A supported install target. AWS (`terraform-aws-ledgine`) is the first production target, and self-hosted Docker lives in `selfhosted-docker-ledgine`.

Planned resources, added as the platform needs them: PostgreSQL Flexible Server, container hosting for the API and MCP server (Container Apps or App Service), Key Vault with app settings as Key Vault references, Log Analytics, Front Door if the web app needs it. Deploy identity: managed identity, never service-principal secrets.

## First install

Copy the Ledgine inputs and the backend example. Set the real storage account in
`backend.tf` before initializing.

```
cp terraform.tfvars.example terraform.tfvars
cp backend.tf.example backend.tf
terraform init
```

The example inputs create `ledgine-rg` and the backend example uses `ledgine.tfstate`.

## Existing deployments

Keep the current inputs and backend when upgrading. Terraform derives the resource group name
from `product_name`. An existing deployment that relied on the implicit `cellarum` value can
set it explicitly to keep `cellarum-rg`. Changing that value would replace the resource group.
