# Ledgine on Azure

[Repository wiki](wiki/README.md)

Terraform (azurerm) for the Ledgine platform, mirroring the terraform-azurerm-reportmate shape. One repo, one resource group. A supported install target. AWS (`terraform-aws-ledgine`) is the first production target, and self-hosted Docker lives in `selfhosted-docker-ledgine`.

Planned resources, added as the platform needs them: PostgreSQL Flexible Server, container hosting for the API and MCP server (Container Apps or App Service), Key Vault with app settings as Key Vault references, Log Analytics, Front Door if the web app needs it. Deploy identity: managed identity, never service-principal secrets.

Initialize with a real backend config first:

```
cp backend.tf.example backend.tf
terraform init
```

## Names kept from before the rename

The product was called Cellarum before it became Ledgine. `product_name` still defaults to `cellarum`, because it builds the resource group name and changing it replaces the resource group. New installs can set `ledgine`. The example backend key is now `ledgine.tfstate`; an existing deployment keeps the state key it already uses.
