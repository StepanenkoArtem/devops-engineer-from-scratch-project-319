# Bulletin board on Kubernetes

[![hexlet-check](https://github.com/StepanenkoArtem/devops-engineer-from-scratch-project-319/actions/workflows/hexlet-check.yml/badge.svg)](https://github.com/StepanenkoArtem/devops-engineer-from-scratch-project-319/actions)

Infrastructure for the "Bulletin board" application in managed Kubernetes. Terraform describes the cluster and the
services around it, and plain manifests in `k8s/` deploy the application. Metrics and logs go to Grafana Cloud. Later
steps replace the manifests with a Helm chart and move secret delivery into the cluster.

**Live application:** <http://129.212.203.72>

**Live dashboard:**
[Grafana, no login needed](https://indigofennec3390.grafana.net/public-dashboards/f2453efa60fb46bf8a6b80a6db8c6742)

The application lives in a separate repository,
[project-devops-deploy](https://github.com/StepanenkoArtem/project-devops-deploy).

## Cloud

The project runs on DigitalOcean:

| Need            | Service                                                                                |
| --------------- | -------------------------------------------------------------------------------------- |
| Kubernetes      | DigitalOcean Kubernetes, two nodes                                                     |
| Network         | A dedicated VPC; a database firewall that admits only the cluster                      |
| Public access   | A DigitalOcean load balancer, created by the application's Service                     |
| Database        | DigitalOcean Managed PostgreSQL 18, reached over the VPC                               |
| Object storage  | A private Spaces bucket; the application hands out presigned URLs                      |
| Secrets         | A [Doppler](https://www.doppler.com/) config with the app secrets                      |
| Monitoring      | [Grafana Cloud](https://grafana.com/products/cloud/): metrics, logs, dashboard, alerts |
| Terraform state | A Spaces bucket through the `s3` backend, with lockfile-based locking                  |

Two services live outside DigitalOcean:

- **Secrets.** DigitalOcean has a secrets manager, but neither a Terraform resource nor an External Secrets provider for
  it. Doppler has both.
- **Monitoring.** DigitalOcean Insights stores Kubernetes events but no pod output, and takes application metrics only
  in a private preview. Grafana Cloud also keeps working when both nodes are down.

## What Terraform creates

- A VPC in `lon1`.
- A Kubernetes cluster with two `s-2vcpu-4gb` nodes.
- A PostgreSQL cluster, the `bulletins` database and the `bulletins` user. Only the Kubernetes cluster may connect.
- The private bucket `bulletins-app-prod` and a Spaces key with read and write access to that bucket alone.
- A Doppler project with a `prod` config that holds the database password and the Spaces secret.
- A second Doppler project for the Grafana Cloud token. A Doppler service token opens a whole config, so the monitoring
  token stays apart from the application's secrets.

## Requirements

Tools, at the versions pinned in `mise.toml`:

| Tool        | Version | Used for                   |
| ----------- | ------- | -------------------------- |
| Terraform   | 1.16.7  | Infrastructure             |
| tflint      | 0.53.0  | Linting the Terraform code |
| doctl       | 2.1.0   | Access to the cluster      |
| kubectl     | 1.37    | Working with the cluster   |
| helm        | 3.16.4  | Installing the agents      |
| kubeconform | 0.8.0   | Checking the manifests     |

You also need GNU Make, [pre-commit](https://pre-commit.com/) and `envsubst`, which comes with GNU gettext
(`brew install gettext` on macOS). With [mise](https://mise.jdx.dev/), `mise install` sets up the pinned tools. The
pre-commit checks of Terraform and the manifests run their tools through mise.

Accounts:

- DigitalOcean, with billing enabled.
- Doppler. The free plan is enough.
- Grafana Cloud. The free plan is enough.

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

Create four credentials and put them into `terraform/variables.auto.tfvars`:

```hcl
do_token            = "<DigitalOcean API token>"
spaces_access_id    = "<full access Spaces key ID>"
spaces_secret_key   = "<full access Spaces key secret>"
doppler_token       = "<Doppler personal token>"
grafana_cloud_token = "<Grafana Cloud access policy token>"
```

- **DigitalOcean API token.** It must be able to manage VPCs, Kubernetes clusters, databases and Spaces keys.
- **Spaces key with full access.** Creating a bucket needs it. It is a second key, separate from the state key, so each
  secret lives in one place.
- **Doppler personal token.** Service accounts need a paid plan, so the provider runs with a personal token.
- **Grafana Cloud token.** Its access policy needs only the `metrics:write` and `logs:write` scopes. Whoever steals it
  can send data but not read any.

Both `.env` and `*.tfvars` are ignored by git, and a pre-commit hook rejects them. Run `pre-commit install` once after
cloning.

### 3. Bucket name

`bulletins-app-prod` is taken while this project is deployed. To deploy your own copy, change the bucket name in
`terraform/spaces.tf`.

## Commands

Run `make` to list the targets.

| Command                     | What it does                                                       |
| --------------------------- | ------------------------------------------------------------------ |
| `make terraform`            | Runs init, plan and apply in one go, with no review of the plan    |
| `make init-terraform`       | Installs the providers and connects to the remote state            |
| `make plan-terraform`       | Saves a plan of the pending changes to `terraform/tfplan`          |
| `make apply-terraform`      | Applies the saved plan                                             |
| `make destroy-terraform`    | Destroys the infrastructure after a typed confirmation             |
| `make list-terraform`       | Lists the resources in the state                                   |
| `make output-terraform`     | Shows the outputs, with sensitive values masked                    |
| `make lint`                 | Runs both checks below; neither needs a cluster                    |
| `make lint-terraform`       | Checks formatting, validates the configuration and runs tflint     |
| `make lint-k8s`             | Checks the manifests against the Kubernetes API schemas            |
| `make apply-k8s`            | Deploys metrics-server and the application, waits for the rollout  |
| `make apply-metrics-server` | Installs only metrics-server, at a pinned version                  |
| `make diff-k8s`             | Shows what `apply-k8s` would change, with Secret values masked     |
| `make status-k8s`           | Shows the Deployment, autoscaler, disruption budget, pods, Service |
| `make smoke-k8s`            | Calls the application through its Service from inside the cluster  |
| `make port-forward-k8s`     | Forwards `localhost:8080` to the application's Service             |
| `make apply-monitoring`     | Installs or upgrades the monitoring agents, waits for the rollout  |
| `make status-monitoring`    | Shows the Helm release and the pods of the agents                  |
| `make template-monitoring`  | Prints the manifests of the agents, without touching the cluster   |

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
| `grafana_cloud_token` (sensitive)                            | Write-only token of the monitoring agents                     |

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
| `deployment.yaml`      | The application: image, probes, resources, rolling update, shutdown delay     |
| `hpa.yaml`             | The autoscaler: three to four pods by CPU                                     |
| `pdb.yaml`             | The disruption budget: at least two pods stay up while a node drains          |
| `service.yaml`         | A `LoadBalancer` Service: public port 80 to the application's port 8080       |

The ConfigMap, both Secrets and the Job are templates. Their `${...}` placeholders are named after Terraform outputs,
and `make` fills them with `envsubst` at deploy time. No value reaches git, so `kubectl apply -f k8s/` does not work on
its own: deploy with make.

```bash
make diff-k8s
make apply-k8s
make smoke-k8s
```

`make apply-k8s` applies the objects in an order that works on an empty cluster:

1. metrics-server, since the autoscaler reads CPU usage from it.
2. The namespace, since every other object of the application lives in it.
3. The ConfigMap and both Secrets, since the pods read them at start.
4. The grant Job, and a wait until it completes. The application creates its tables at startup, so it needs the rights
   first. `kubectl apply` does not wait for a Job, and Kubernetes has no dependency field between objects, so the wait
   lives in the Makefile.
5. The disruption budget, the Deployment, the autoscaler and the Service, then a wait for the rollout.

`make smoke-k8s` starts a throwaway `curl` pod in the namespace and calls `http://bulletins-service/api/bulletins`. A
`200` means the Service finds the pod and the application reaches the database.

To open the application in a browser, take the public address of the load balancer from the `EXTERNAL-IP` column. It
stays `<pending>` for a few minutes after the first deploy:

```bash
kubectl -n bulletins get service bulletins-service
```

All `kubectl` calls in the Makefile pin the context to `do-lon1-bulletins-cluster`, whatever context is active. To
deploy elsewhere, pass `KUBE_CONTEXT=<name>`.

### Sizing

The numbers come from measurements on the running pod.

| Setting                | Value    | Reason                                                                       |
| ---------------------- | -------- | ---------------------------------------------------------------------------- |
| Memory request         | 768Mi    | Four pods fit next to the monitoring agents; a pod uses about 400 MiB        |
| Memory limit           | 1024Mi   | The JVM sizes its heap from the limit                                        |
| `-XX:MaxRAMPercentage` | 65       | A 644 MiB heap leaves about 100 MiB for metaspace, thread stacks and buffers |
| CPU request            | 400m     | Four pods fit next to the agents; the autoscaler counts its 75% from this    |
| CPU limit              | 600m     | The JVM starts in about 75 s                                                 |
| Startup probe          | 5 s × 30 | 150 s for a start that takes about 75 s                                      |
| Database pool          | 5        | The database plan allows 22 connections, and four pods with 5 each take 20   |

A pod may use more than it requests. When a node runs short of memory, such a pod is evicted first.

Liveness checks only the process, not the database, so a database outage does not restart the pods.

## Scaling and zero-downtime releases

| Mechanism             | Setting                | What it does                                                    |
| --------------------- | ---------------------- | --------------------------------------------------------------- |
| Rolling update        | surge 1, unavailable 1 | Replaces one pod at a time; the others keep serving             |
| `preStop` hook        | 6 s sleep              | The old pod serves until every node stops sending it requests   |
| Disruption budget     | `minAvailable: 2`      | A node drain evicts a pod only while two others stay available  |
| Horizontal autoscaler | 3 to 4 pods, 75% CPU   | Adds a pod above 300m on average, removes it after five minutes |

How the numbers depend on each other:

- **Four pods is the ceiling.** Both the memory of the two nodes and the database connections end there. More pods need
  bigger nodes and a bigger database plan.
- **Three pods is the floor because of the budget.** With two pods and `minAvailable: 2` no pod could be evicted. A node
  upgrade would wait 15 minutes and then
  [delete the pods anyway](https://docs.digitalocean.com/products/kubernetes/how-to/upgrade-cluster/#the-upgrade-process),
  past the budget.
- **`maxUnavailable` is 1 because a fifth pod does not fit.** With four pods running, the surge pod stays `Pending`.
  With 0 the rollout would wait for it forever.
- **The Deployment has no `replicas` field.** The autoscaler owns the count. A number in the manifest would reset it on
  every deploy.

### Releasing a new version

Put the new image tag into `k8s/deployment.yaml` and deploy. The target returns once every pod runs the new version, in
about five minutes with four pods:

```bash
make diff-k8s
make apply-k8s
```

Check a rollout, or undo it:

```bash
kubectl -n bulletins rollout status deployment/bulletins-app
kubectl -n bulletins rollout undo deployment/bulletins-app
```

If `make apply-k8s` stops with a timeout, the rollout itself goes on in the cluster. `rollout status` shows how it ends.

### What was tested

A loop sent requests to the public address, one after another, during whole releases with four pods:

| Release                       | `200` | 5xx | No response |
| ----------------------------- | ----- | --- | ----------- |
| Old pods without `preStop`    | 2390  | 0   | 4           |
| Old pods with a 6 s `preStop` | 2181  | 0   | 0           |

Without the hook each stopped pod lost one request: it closed its port before every node had heard that it was gone.

- **Traffic is even.** Of 400 requests, sent 8 at a time, the four pods served 87, 113, 104 and 96.
- **The autoscaler works both ways.** At 97% of the CPU request, 600m at the time, it asked for a fourth pod, which was
  ready 75 seconds later. After five quiet minutes it went back to three.
- **Under load nothing fails, but some answers are slow.** With 50 parallel clients for three minutes, four pods served
  24,677 requests, 137 per second, with no failures. The median was 124 ms and the 95th percentile 2 s.

## Monitoring

Agents in the `monitoring` namespace send metrics and pod logs to Grafana Cloud. It stores them, draws the dashboard and
evaluates the alerts, so nothing in the cluster has to survive for an alert to arrive.

| What    | Source                                | Details                                                          |
| ------- | ------------------------------------- | ---------------------------------------------------------------- |
| Cluster | kubelet, cAdvisor, kube-state-metrics | CPU and memory of nodes and pods, pod count, restarts            |
| App     | `/actuator/prometheus` of every pod   | Requests by status, latency histogram, JVM, database connections |
| Logs    | Output of every pod                   | `DEBUG` lines are dropped before sending: over 99% of the volume |

The free plan keeps metrics and logs for 14 days. `kubectl logs` still shows the `DEBUG` lines.

![Application logs in Grafana, filtered by namespace](monitoring/screenshots/logs.png)

### Installing the agents

1. In Grafana Cloud, create a stack and an access policy token, and add the token to `terraform/variables.auto.tfvars`
   as described in [Provider credentials](#2-provider-credentials).
2. Put the push URLs of your Prometheus and Loki into `monitoring/values.yaml`, and their user IDs into
   `k8s/monitoring-secret.yaml`.
3. Install the agents:

   ```bash
   make apply-monitoring
   ```

The target succeeds even with a wrong or expired token, because nothing in the cluster checks it. Look for fresh data in
Grafana after the first install.

### Dashboard and alerts

These files are imported into Grafana by hand. Edits made in Grafana do not come back to git.

| File                                   | Where it goes in Grafana                                         |
| -------------------------------------- | ---------------------------------------------------------------- |
| `monitoring/dashboards/bulletins.json` | Dashboards → New → Import                                        |
| `monitoring/alerts.yaml`               | Alert rules → Import to Grafana-managed rules, into a new folder |
| `monitoring/telegram.tmpl`             | Notification configuration → Templates                           |

Grafana Cloud does not import a dashboard over an existing one. Deleting the old one and importing the file again breaks
the public link, so share the dashboard again and replace the link in this README. For a small change, edit the panel in
Grafana and make the same edit in the file: the link survives.

The [dashboard](https://indigofennec3390.grafana.net/public-dashboards/f2453efa60fb46bf8a6b80a6db8c6742) is open to
anyone with the link. It shows latency, requests by status, CPU and memory of the application's pods and of the nodes,
the number of pods and restarts, all on one time axis.

| Alert               | Condition                                         | Severity |
| ------------------- | ------------------------------------------------- | -------- |
| `HighErrorRate`     | More than 5% of requests fail with 5xx for 5 min  | critical |
| `MetricsMissing`    | No application metrics for 5 min                  | critical |
| `HighLatency`       | The 95th percentile stays above 1 s for 10 min    | warning  |
| `ContainerRestarts` | A container restarts more than 3 times in an hour | warning  |
| `PodPending`        | A pod stays `Pending` for 15 min                  | warning  |

Alerts go to Telegram. Critical ones ring: users feel the problem, or nobody can tell whether they do. Warnings arrive
without a sound and can wait until morning. The default notification policy is the loud one, so an alert with a missing
`severity` label still rings.

`MetricsMissing` covers what the other rules cannot see. With both nodes down there are no requests to count, so the
error rate stays silent.

This alert was tested live by stopping the metrics agent while the application kept running. The message reached
Telegram about 11 minutes later: the last values stay visible for five minutes, the rule waits five more, and the rest
is evaluation and grouping. The other four rules showed `Normal` the whole time, although they had no data.

These two messages came before `telegram.tmpl` was in place, so they use Grafana's default text:

<img src="monitoring/screenshots/alerts.png" alt="MetricsMissing in Telegram: firing, then resolved" width="400">

### Under load

```bash
ab -t 300 -n 100000 -c 50 http://129.212.203.72/api/bulletins
```

| Measured by | Requests         | Failed | Median | 95th percentile |
| ----------- | ---------------- | ------ | ------ | --------------- |
| Client      | 49,607 (165 / s) | 0      | 137 ms | 1,982 ms        |
| Application |                  | 0      |        | 504 ms at most  |

![The dashboard during the load test](monitoring/screenshots/dashboard.png)

The load starts at 17:10. The gap before it is the alert test, when the metrics agent was stopped.

The autoscaler added the fourth pod within two minutes. The new pod ran close to its CPU limit and was the slowest: 547
ms on average. The other three, counted over this and two earlier runs, averaged 30 to 116 ms.

`HighLatency` stayed `Normal`, because it uses the application's own numbers. Time a request spends before the
application starts handling it is visible only to the client.

## Things to know

- **The state holds secrets in plain text**: the kubeconfig, the database password, the application's Spaces secret and
  the Grafana Cloud token. Access to the state bucket is access to all of them.
- **`make destroy-terraform` stops on a non-empty bucket.** That is deliberate. Deletes through the API are immediate,
  so empty or delete the bucket by hand in the control panel, where deletion can still be cancelled for two weeks.
- **Terraform does not know about the load balancer.** The cluster creates it for the Service. Run
  `kubectl -n bulletins delete service bulletins-service` before `make destroy-terraform`, or it may stay behind and
  keep costing money.
- **The public address belongs to the load balancer.** A recreated Service gets a new one. The application answers over
  plain HTTP.
- **Destroying the database also destroys its backups.**
- **The application's database user gets its rights from a Job.** DigitalOcean gives a new user no rights on the
  `public` schema, and its API cannot grant them. `make apply-k8s` deletes the grant Job and runs it again on every
  deploy. A Job's pod template cannot change, and a finished Job never reruns, so a recreated database would otherwise
  stay without rights. The `GRANT` is idempotent.
- **Deploying needs access to the Terraform state**, because the templates take their values from its outputs. A later
  step moves secret delivery into the cluster.
- **`kubectl apply` reports the Secrets as `configured` on every run**, even when nothing changed. `stringData` is
  write-only and never appears in the stored object. `make diff-k8s` shows the real difference.
