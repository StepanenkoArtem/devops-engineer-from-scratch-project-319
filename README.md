# Bulletin board on Kubernetes

[![hexlet-check](https://github.com/StepanenkoArtem/devops-engineer-from-scratch-project-319/actions/workflows/hexlet-check.yml/badge.svg)](https://github.com/StepanenkoArtem/devops-engineer-from-scratch-project-319/actions)

Infrastructure for the "Bulletin board" application in managed Kubernetes. Terraform describes the cluster and the
services around it. Later steps add the Helm chart, metrics, logs and secret delivery.

The application lives in a separate repository,
[project-devops-deploy](https://github.com/StepanenkoArtem/project-devops-deploy).

## Cloud

The project runs on DigitalOcean:

| Need            | Service                                                               |
| --------------- | --------------------------------------------------------------------- |
| Kubernetes      | DigitalOcean Kubernetes, one node                                     |
| Network         | A dedicated VPC; a database firewall that admits only the cluster     |
| Database        | DigitalOcean Managed PostgreSQL 18, reached over the VPC              |
| Object storage  | A private Spaces bucket; the application hands out presigned URLs     |
| Secrets         | A [Doppler](https://www.doppler.com/) config with the app secrets     |
| Terraform state | A Spaces bucket through the `s3` backend, with lockfile-based locking |

Secrets live outside DigitalOcean. It has a secrets manager, but neither a Terraform resource nor an External Secrets
provider for it. Doppler has both.

## What Terraform creates

- A VPC in `lon1`.
- A Kubernetes cluster with one `s-2vcpu-4gb` node.
- A PostgreSQL cluster, the `bulletins` database and the `bulletins` user. Only the Kubernetes cluster may connect.
- The private bucket `bulletins-app-prod` and a Spaces key with read and write access to that bucket alone.
- A Doppler project with a `prod` config that holds the database password and the Spaces secret.

## Requirements

Tools, at the versions pinned in `mise.toml`:

| Tool      | Version | Used for                   |
| --------- | ------- | -------------------------- |
| Terraform | 1.16.7  | Infrastructure             |
| tflint    | 0.53.0  | Linting the Terraform code |
| doctl     | 2.1.0   | Access to the cluster      |
| kubectl   | 1.37    | Working with the cluster   |
| helm      | 3.16.4  | Later steps                |

You also need GNU Make and [pre-commit](https://pre-commit.com/). With [mise](https://mise.jdx.dev/), `mise install`
sets up the pinned tools.

Accounts:

- DigitalOcean, with billing enabled.
- Doppler. The free plan is enough.

## One-time setup

Terraform cannot create the credentials it runs with, so these steps are manual.

### 1. State bucket and its key

1. Create a Spaces bucket for the state. Bucket names are unique per region across all DigitalOcean accounts, so pick
   your own name and put it, with its region, into `terraform/backend.tf`.
2. Create a Spaces access key with limited access: **Read/Write/Delete** on that bucket only.
3. Put the key into `.env` in the repository root. mise loads this file:

   ```bash
   AWS_ACCESS_KEY_ID=<state key ID>
   AWS_SECRET_ACCESS_KEY=<state key secret>
   ```

### 2. Provider credentials

Create three credentials and put them into `terraform/variables.auto.tfvars`:

```hcl
do_token          = "<DigitalOcean API token>"
spaces_access_id  = "<full access Spaces key ID>"
spaces_secret_key = "<full access Spaces key secret>"
doppler_token     = "<Doppler personal token>"
```

- **DigitalOcean API token.** It must be able to manage VPCs, Kubernetes clusters, databases and Spaces keys.
- **Spaces key with full access.** Creating a bucket needs it. It is a second key, separate from the state key, so each
  secret lives in one place.
- **Doppler personal token.** Service accounts need a paid plan, so the provider runs with a personal token.

Both `.env` and `*.tfvars` are ignored by git, and a pre-commit hook rejects them. Run `pre-commit install` once after
cloning.

### 3. Bucket name

`bulletins-app-prod` is taken while this project is deployed. To deploy your own copy, change the bucket name in
`terraform/spaces.tf`.

## Commands

Run `make` to list the targets.

| Command                  | What it does                                                    |
| ------------------------ | --------------------------------------------------------------- |
| `make terraform`         | Runs init, plan and apply in one go, with no review of the plan |
| `make init-terraform`    | Installs the providers and connects to the remote state         |
| `make plan-terraform`    | Saves a plan of the pending changes to `terraform/tfplan`       |
| `make apply-terraform`   | Applies the saved plan                                          |
| `make destroy-terraform` | Destroys the infrastructure after a typed confirmation          |
| `make list-terraform`    | Lists the resources in the state                                |
| `make output-terraform`  | Shows the outputs, with sensitive values masked                 |
| `make lint-terraform`    | Checks formatting, validates the configuration and runs tflint  |

To review a change before it lands, run the steps separately:

```bash
make plan-terraform
make apply-terraform
```

## Outputs

| Output                                                       | Meaning                                                       |
| ------------------------------------------------------------ | ------------------------------------------------------------- |
| `cluster_id`, `node_pool_id`                                 | IDs of the cluster and its node pool                          |
| `kubeconfig` (sensitive)                                     | Admin kubeconfig for automation; its token lives seven days   |
| `database_host`, `database_port`                             | Private address of the database cluster; clients require TLS  |
| `app_database_name`, `app_database_user`                     | The application's database and the user it connects as        |
| `app_database_password` (sensitive)                          | Password of the application's database user                   |
| `admin_database_user`, `admin_database_password` (sensitive) | Admin user; only the schema grant Job connects as it          |
| `app_spaces_bucket`, `app_spaces_region`                     | The application bucket                                        |
| `app_spaces_endpoint`                                        | Regional endpoint as a bare host name; clients add `https://` |
| `app_spaces_access_id`, `app_spaces_secret_key` (secret)     | The application's Spaces key                                  |
| `doppler_config_id`                                          | `<project>.<config>` that holds the app secrets               |

Read one sensitive value with `terraform -chdir=terraform output -raw <name>`. That prints it in plain text.

## Access to the cluster

For personal access, let doctl write a kubeconfig entry. The doctl token needs the `kubernetes:access_cluster` scope:

```bash
doctl kubernetes cluster kubeconfig save "$(terraform -chdir=terraform output -raw cluster_id)"
kubectl get nodes
```

## Things to know

- **The state holds secrets in plain text**: the kubeconfig, the database password and the application's Spaces secret.
  Access to the state bucket is access to all of them.
- **`make destroy-terraform` stops on a non-empty bucket.** That is deliberate. Deletes through the API are immediate,
  so empty or delete the bucket by hand in the control panel, where deletion can still be cancelled for two weeks.
- **Destroying the database also destroys its backups.**
- **The application's database user cannot create tables yet.** DigitalOcean gives a new user no rights on the `public`
  schema, and its API cannot grant them. The application deploy will grant them with a job inside the cluster.
