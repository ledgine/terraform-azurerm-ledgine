# Ledgine on Azure

[Repository wiki](wiki/README.md)

**Part of [Ledgine](https://github.com/ledgine): one ledger for what you hold, one engine for what you run.** Terraform to run Ledgine on Azure.

**Quick start.** Copy `backend.tf.example` to `backend.tf`, then `terraform init`. [First install](#first-install) has the details.

**Related repositories.** [API](https://github.com/ledgine/ledgine-api) · [Web app](https://github.com/ledgine/ledgine-app-web) · [MCP server](https://github.com/ledgine/ledgine-mcp) · [CLI](https://github.com/ledgine/ledgine-cli) · [Mac app](https://github.com/ledgine/ledgine-app-swift) · [Windows app](https://github.com/ledgine/ledgine-app-csharp) · [Self-hosted Docker](https://github.com/ledgine/selfhosted-docker-ledgine) · [AWS Terraform](https://github.com/ledgine/terraform-aws-ledgine) · [Organization profile and architecture](https://github.com/ledgine/.github)

Terraform (azurerm) for the Ledgine platform. One repo, one resource group. A supported install target. AWS (`terraform-aws-ledgine`) is the first production target, and self-hosted Docker lives in `selfhosted-docker-ledgine`.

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
