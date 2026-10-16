# Fictional demonstration environment

This separate Terraform root runs a token-protected web demonstration over HTTPS. Only the web app has public ingress. The API has environment-internal ingress; PostgreSQL 16 has private networking and seven-day backup retention. Container images are pulled through a dedicated managed identity. Registry administrator credentials are disabled.

The database starts empty. The manual seed job loads the fictional organisation through the API and its event log. Use an API image whose `importer/demo.py` contains the desired fixture revision. Never import an institutional database, reuse a local bootstrap key, or upload a local environment file.

This is a demonstration, not a production identity design. API-key sign-in is deliberately enabled, and the generated demonstration key grants platform access within this isolated database. Share it only with intended reviewers. Terraform state contains secrets and requires an access-controlled remote backend; never publish state, plans, secret outputs or authenticated links.

## Deploy

Use the established deployment identity and an Azure AD authenticated storage backend. Supply subscription and backend values privately; they do not belong in this repository.

```sh
terraform init -backend-config=backend.hcl
terraform validate
terraform plan -out=bootstrap.tfplan
terraform apply bootstrap.tfplan
```

Bootstrap creates hosting, networking, the registry and database. Build each reviewed source revision using the registry returned by `registry_name`; pin the resulting image digests in private variables. The registry supports standard Linux amd64 builds. For private repositories, upload an archive of the pinned committed source using the authenticated build-source upload operation; do not make the repository public or place a Git token in a build argument. An authenticated local Azure CLI can upload a clean source directory with the commands below. Exclude environment files, working changes, dependencies and local build output from its context.

```sh
az acr build --registry <registry> --image api:<revision> <clean-api-source-directory>
az acr build --registry <registry> --image web:<revision> <clean-web-source-directory>
```

Set `deploy_apps=true`, `api_image=api@sha256:<digest>` and `web_image=web@sha256:<digest>` in the private variable file, then review and apply the application plan. Keep these values for subsequent plans; changing `deploy_apps` back to false would remove the applications and seed job.

```sh
terraform plan -var-file=demo.tfvars -out=applications.tfplan
terraform apply applications.tfplan
```

Start the declared manual seed job once, then check its execution and application health before sharing the `web_url` output. The fixture loader matches existing records, but re-running it is not a reset or a repair for partly completed stock movements. Investigate a failed execution before restarting it.

```sh
az containerapp job start --resource-group <group> --name cellarum-demo-seed
az containerapp job execution list --resource-group <group> --name cellarum-demo-seed
```

Retrieve the sensitive `demo_key` output only into a private credential channel. Use the app's existing API-key sign-in form. The fragment sign-in helper is deliberately limited to localhost and refuses hosted demo links. Never put the key in query parameters. Verify dashboard counts, a Network workspace, a Systems relationship view, Consumables and an asset record in the deployed app.

## Operation and retirement

The web app and API keep one replica warm. PostgreSQL and the registry continue to incur costs while retained; this is not a free or automatically expiring stack. Review usage and explicitly retire the isolated root when the demonstration is no longer required. Retain the backend and private deployment variables until retirement is complete. Do not destroy an environment with wanted demonstration edits without first exporting them.

Changes to identity, ingress, database, credentials and runtime settings remain Terraform changes. Starting the already-declared seed job is an operational invocation, not a configuration change. Do not use portal edits or ad hoc application updates to bypass the saved plan.
