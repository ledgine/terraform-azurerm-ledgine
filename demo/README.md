# Isolated demonstration and development environments

This separate Terraform root hosts a single-tenant Entra application over HTTPS, with an environment-internal API and private PostgreSQL16. Each environment has its own backend key, resource group, database, registry, application registrations, API audience, client credential and browser-session secret. The existing repository root remains independent.

Use `environment=demo` for fictional showcase data and `environment=dev` for separately authorized institutional preparation. Give each environment a distinct `name` and backend key. Production is deliberately excluded from the environment validation. Do not provision a shared future production database or import institutional records without the agreed data and cutover plan.

## Identity and access

Set `application_display_name_prefix` to give the API, web and optional migration client registrations a display label independent of the deployment's Terraform `name`. The setting defaults to `name`. Changing it updates only the application registration display names.

Supply `tenant_id`, `access_group_object_id`, `access_group_display_name` and `oidc_client_secret_expiry` privately. The pinned group must match its expected name and be security enabled. Only that group is assigned the web User role and the API administrator role. Both enterprise applications require assignment. Each web app has exactly one callback for its own environment; wildcard and cross-environment callbacks are absent.

The API requires its own v2 audience, delegated `access_as_user` scope, assigned administrator role and exact authorized web client. Administrator access comes from the current validated token, not a saved email allowlist. Consent covers web-to-API access and the four basic OpenID Connect scopes (`openid`, `profile`, `email`, `offline_access`) used for sign-in and session renewal. No Microsoft Graph data permissions, such as User.Read or group access, are granted to the application. The web client credential has an explicit private expiry. Image pulls use an existing shared user-assigned identity named by `registry_pull_identity_name` and `registry_pull_identity_resource_group`, granted AcrPull on the environment's registry; registry administrator credentials are disabled.

API-key authentication and the manual key sign-in form are disabled by default. Generated legacy keys and their seed/retirement jobs are absent after cutover. Terraform state contains secrets and requires an access-controlled remote backend. Never publish state, plans, secret outputs or authenticated links.

## Deploy

Use the established deployment identity and an Azure AD authenticated storage backend. Supply subscription, identity and backend values in private files outside the repository.

```sh
terraform init -backend-config=backend.hcl
terraform validate
terraform plan -var-file=environment.tfvars -out=environment.tfplan
```

Bootstrap hosting and identity before application delivery as required by the deployment plan. When a reviewed targeted identity bootstrap is necessary, follow it with a complete saved application plan and a final full no-change plan; targeted plans are not the normal steady-state workflow.

Build the reviewed API and web revisions as Linux amd64 images. For private repositories, upload an archive of committed source through the authenticated build-source upload operation. Do not make a repository public for a build, place a Git credential in build arguments, or upload a local environment file. An authenticated Azure CLI can upload a clean source directory:

```sh
az acr build --registry <registry> --image api:<revision> <clean-api-source-directory>
az acr build --registry <registry> --image web:<revision> <clean-web-source-directory>
```

Set `deploy_apps=true`, `api_image=api@sha256:<digest>` and `web_image=web@sha256:<digest>` in the private variables. Review and apply the saved full plan. Retain these values for later plans; omitting `deploy_apps=true` plans application removal.

```sh
terraform plan -var-file=environment.tfvars -out=applications.tfplan
terraform apply applications.tfplan
```

Verify an assigned user's real SSO sign-in, effective API administrator access, rejection of unassigned identities and old key sessions, dashboard data, Network relationships, Systems, Consumables and mobile layout before sharing the URL.

## Retire an existing bootstrap key

`allow_legacy_api_keys_during_cutover` defaults to false. Its temporary true value is only for a reviewed migration of an existing keyed demonstration. Even during that interval the web key form is disabled and its browser-session secret rotates; only the internal API temporarily accepts the retained credential until SSO administrator access is proven.

The temporary retirement job identifies the exact configured bootstrap prefix, requires its expected name/platform-admin scope and no domain limits, revokes only that key through the existing API, then verifies that it receives401. Invoke it only after actual SSO administrator verification. Its replica retry limit is zero. Inspect a failed execution before any retry; it deliberately refuses an already unusable credential because it cannot independently prove the persisted record's state.

After successful revocation, set the cutover flag to false and temporarily set `retain_revoked_bootstrap_secret=true`. Review and apply that plan: it disables API-key authentication, removes the bootstrap environment reference and deletes both temporary jobs. Verify the new API revision is healthy and all older revisions referencing the secret are inactive. Then set the retention flag to false and review/apply the separate secret and legacy random-key removal plan. This order follows Azure Container Apps secret lifecycle requirements. Verify the old persisted key is revoked, old browser cookies cannot authorize, and the final complete plan reports no changes. The seed job is restricted to the fictional demo environment; it cannot run for real-data Dev.

## Operation and retirement

The API and database have no public application ingress. PostgreSQL retains seven-day backups. One web/API replica stays warm; the web can scale to two. Hosting, PostgreSQL, registry and logging remain metered until explicitly retired, with no automatic expiry.

Use pinned image digests for a reviewed web rollback. API migrations and credential rotation need their own assessment; reverting an image does not undo data changes or restore revoked credentials. Retire the isolated environment through a reviewed destroy plan only after preserving wanted records. Keep its backend until resource deletion is complete.

## Private development migration client

An explicitly enabled Dev-only migration client is a single-tenant public native application with no client secret. Only the pinned security group is assigned access. Consent is limited to this Dev API and the four basic OpenID Connect scopes; its client ID is added only to the Dev API's allowed-client list. Demo cannot enable this client or legacy bootstrap cutover for development.

The API keeps environment-internal ingress. The CLI registration does not make it reachable from an operator laptop or even an arbitrary peered subnet. Actual imports require a reviewed, bounded runner inside the same Container Apps environment, with private source access and an agreed device-authentication and source-volume workflow. Tokens remain in memory, source connections are read only, and logs contain counts rather than records or credentials. Provisioning the empty Dev stack is not an import or a production cutover.
