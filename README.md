# Bulletin board on Kubernetes

[![hexlet-check](https://github.com/StepanenkoArtem/devops-engineer-from-scratch-project-319/actions/workflows/hexlet-check.yml/badge.svg)](https://github.com/StepanenkoArtem/devops-engineer-from-scratch-project-319/actions)

Infrastructure for the "Bulletin board" application in managed Kubernetes. Terraform describes the cluster and the
services around it, and plain manifests in `k8s/` deploy the application. Later steps replace the manifests with a Helm
chart and add metrics, logs and secret delivery.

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

You also need GNU Make, [pre-commit](https://pre-commit.com/) and `envsubst`, which comes with GNU gettext
(`brew install gettext` on macOS). With [mise](https://mise.jdx.dev/), `mise install` sets up the pinned tools.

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

| Command                  | What it does                                                      |
| ------------------------ | ----------------------------------------------------------------- |
| `make terraform`         | Runs init, plan and apply in one go, with no review of the plan   |
| `make init-terraform`    | Installs the providers and connects to the remote state           |
| `make plan-terraform`    | Saves a plan of the pending changes to `terraform/tfplan`         |
| `make apply-terraform`   | Applies the saved plan                                            |
| `make destroy-terraform` | Destroys the infrastructure after a typed confirmation            |
| `make list-terraform`    | Lists the resources in the state                                  |
| `make output-terraform`  | Shows the outputs, with sensitive values masked                   |
| `make lint-terraform`    | Checks formatting, validates the configuration and runs tflint    |
| `make apply-k8s`         | Deploys the application and waits for the rollout                 |
| `make diff-k8s`          | Shows what `apply-k8s` would change, with Secret values masked    |
| `make status-k8s`        | Shows the Deployment, pods, grant Job and Service endpoints       |
| `make smoke-k8s`         | Calls the application through its Service from inside the cluster |
| `make port-forward-k8s`  | Forwards `localhost:8080` to the application's Service            |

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

## Deploying the application

The manifests live in `k8s/`. Everything goes into the `bulletins` namespace.

| File                   | Object                                                                        |
| ---------------------- | ----------------------------------------------------------------------------- |
| `namespace.yaml`       | The `bulletins` namespace                                                     |
| `configmap.yaml`       | Settings: Spring profile, database address and user, bucket, region, endpoint |
| `secret.yaml`          | The database password and the Spaces key of the application                   |
| `db-admin-secret.yaml` | The database admin credentials, read only by the grant Job                    |
| `grant-job.yaml`       | A Job that runs `GRANT CREATE ON SCHEMA public TO bulletins` as the admin     |
| `deployment.yaml`      | The application: image, probes, resources, rolling update                     |
| `service.yaml`         | A `ClusterIP` Service on port 80 in front of the application's port 8080      |

The ConfigMap, both Secrets and the Job are templates. Their `${...}` placeholders are named after Terraform outputs,
and `make` fills them with `envsubst` at deploy time. No value reaches git, so `kubectl apply -f k8s/` does not work on
its own: deploy with make.

```bash
make diff-k8s
make apply-k8s
make smoke-k8s
```

`make apply-k8s` applies the objects in an order that works on an empty cluster:

1. The namespace, since every other object lives in it.
2. The ConfigMap and both Secrets, since the pods read them at start.
3. The grant Job, and a wait until it completes. The application creates its tables at startup, so it needs the rights
   first. `kubectl apply` does not wait for a Job, and Kubernetes has no dependency field between objects, so the wait
   lives in the Makefile.
4. The Deployment and the Service, then a wait for the rollout.

`make smoke-k8s` starts a throwaway `curl` pod in the namespace and calls `http://bulletins-service/api/bulletins`. A
`200` means the Service finds the pod and the application reaches the database. To open the application in a browser,
run `make port-forward-k8s` and go to <http://localhost:8080>.

All `kubectl` calls in the Makefile pin the context to `do-lon1-bulletins-cluster`, whatever context is active. To
deploy elsewhere, pass `KUBE_CONTEXT=<name>`.

### Sizing

The numbers come from measurements on the running pod.

| Setting                | Value                  | Reason                                                                            |
| ---------------------- | ---------------------- | --------------------------------------------------------------------------------- |
| Rolling update         | surge 1, unavailable 0 | With one replica, the old pod serves until the new one passes its readiness probe |
| Memory request = limit | 1024Mi                 | Two pods fit on the node during a rollout, and the pod never exceeds its request  |
| `-XX:MaxRAMPercentage` | 65                     | A 644 MiB heap leaves about 100 MiB for metaspace, thread stacks and buffers      |
| CPU request / limit    | 300m / 800m            | The JVM start is CPU-bound: about 60 s at 800m, 110 s at 400m                     |
| Startup probe          | 5 s × 30               | 150 s for a start that takes about 60 s                                           |

Liveness checks only the process, not the database, so a database outage does not restart the pods.

## Things to know

- **The state holds secrets in plain text**: the kubeconfig, the database password and the application's Spaces secret.
  Access to the state bucket is access to all of them.
- **`make destroy-terraform` stops on a non-empty bucket.** That is deliberate. Deletes through the API are immediate,
  so empty or delete the bucket by hand in the control panel, where deletion can still be cancelled for two weeks.
- **Destroying the database also destroys its backups.**
- **The application's database user gets its rights from a Job.** DigitalOcean gives a new user no rights on the
  `public` schema, and its API cannot grant them. `make apply-k8s` deletes the grant Job and runs it again on every
  deploy. A Job's pod template cannot change, and a finished Job never reruns, so a recreated database would otherwise
  stay without rights. The `GRANT` is idempotent.
- **Deploying needs access to the Terraform state**, because the templates take their values from its outputs. A later
  step moves secret delivery into the cluster.
- **`kubectl apply` reports the Secrets as `configured` on every run**, even when nothing changed. `stringData` is
  write-only and never appears in the stored object. `make diff-k8s` shows the real difference.
