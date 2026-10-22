# Cellarum Azure Terraform wiki

This repository is the Azure deployment foundation for Cellarum. The current root configures the AzureRM provider and a tagged product resource group. Additional hosting, database and identity services remain planned until their resources are added to source.

## Source map

- [Setup and intended deployment scope](../README.md)
- [Provider requirements and current resources](../main.tf)
- [Deployment inputs](../variables.tf)
- [Outputs](../outputs.tf)
- [Backend configuration example](../backend.tf.example)

## Architecture and ownership

The root requires Terraform 1.9 or newer and AzureRM 4.x. The product name, location and tags are inputs. The source files determine the implemented deployment surface; a list of planned services does not mean those services have been provisioned.

A consuming deployment owns its backend, Azure identity, configuration and operational procedures. Keep state, credentials and environment-specific identifiers outside product documentation. Configure authentication through the deployment's established identity process.

## Development and verification

Follow the README to initialize an explicitly selected backend. Format and validate Terraform changes, then review the exact plan against the intended environment before applying. Preserve an existing backend and retained resources when resuming a deployment.

The [AWS components](https://github.com/cellarum/terraform-aws-cellarum) and [Docker stack](https://github.com/cellarum/selfhosted-docker-cellarum) are related deployment targets. Their implementation status is independent of this root.

## Documentation ownership

Add architecture and operational pages as Azure components land. Link resource interfaces and verified behavior; keep deployment-specific runbooks with the deployment owner.
