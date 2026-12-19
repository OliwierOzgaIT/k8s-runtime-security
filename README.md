# Kubernetes Security Lab (RBAC, Secrets, NetworkPolicy)

A small nginx deployment on Minikube with the basic Kubernetes security settings applied by hand: its own namespace, nginx running as a normal user instead of root, a service account with minimal rights, a Secret and a ConfigMap passed in as environment variables, a default deny NetworkPolicy and a CPU-based autoscaler. Everything except the Secret is plain YAML in `manifests/`. The Secret is created by a command with random values, so no password is kept in git.

![Pods running](screenshots/screenshot-pods-running.png)

## What is in the manifests

| File | What it does |
|---|---|
| `namespace.yml` | Namespace `secure-app` for everything below |
| `rbac.yml` | `app-service-account` bound to a Role that can only `get` and `list` pods and configmaps; a separate `viewer-account` with a read only ClusterRole for nodes and namespaces |
| `secret.yml` | Only a comment. `app-secret` with `DB_PASSWORD` and `API_KEY` is created in "Run it" with random values |
| `configmap.yml` | `APP_ENV`, `LOG_LEVEL`, `MAX_CONNECTIONS` |
| `deployment.yml` | nginx 1.30.9 on Alpine 3.24 from the `nginx/nginx-unprivileged` image, runs as user 101 on port 8080, 3 replicas, CPU and memory limits, readiness and liveness probes, env from the Secret and ConfigMap |
| `service.yml` | NodePort service on port 80 that sends traffic to nginx on port 8080 |
| `networkpolicy.yml` | `deny-all-ingress` for the namespace plus `allow-nginx-ingress` for port 8080 on the nginx pods |
| `hpa.yml` | HorizontalPodAutoscaler, 2 to 5 replicas at 70% CPU |

## Run it

You need Minikube, kubectl and Docker. The bash commands also use `openssl` for the random Secret values. Git Bash comes with it.

```bash
git clone https://github.com/OliwierOzgaIT/k8s-runtime-security.git
cd k8s-runtime-security
minikube start --driver=docker
minikube addons enable metrics-server
# the namespace has to exist first, so apply in this order
kubectl apply -f manifests/namespace.yml
# the Secret gets random values that are not saved in a file or printed
kubectl create secret generic app-secret -n secure-app --from-literal=DB_PASSWORD="$(openssl rand -hex 16)" --from-literal=API_KEY="$(openssl rand -hex 16)"
for f in rbac configmap deployment service networkpolicy hpa; do kubectl apply -f manifests/$f.yml; done
kubectl get all -n secure-app
minikube service secure-nginx-service -n secure-app --url
```

On Windows, `apply-all.bat` does the same namespace, Secret and manifest steps in the same order. It makes the random values with PowerShell. If you run the steps a second time, `kubectl create secret` says the Secret already exists and the old values stay.

Note: NetworkPolicy is only enforced when the cluster network plugin supports it. To see the deny rule actually block traffic, start Minikube with `--cni=calico`.

Check that the settings work:

```bash
kubectl describe role app-role -n secure-app
kubectl auth can-i delete pods -n secure-app --as=system:serviceaccount:secure-app:app-service-account   # expect "no"
kubectl auth can-i get secrets -n secure-app --as=system:serviceaccount:secure-app:app-service-account   # expect "no"
kubectl exec -n secure-app deploy/secure-nginx -- id   # expect uid=101, not uid=0
kubectl get networkpolicy -n secure-app
kubectl exec -n secure-app deploy/secure-nginx -- env | grep -E "APP_ENV|LOG_LEVEL"
kubectl get hpa -n secure-app
```

## Security choices

This is a home lab, not a certified or audited system. I used CIS Controls v8.1, NIST CSF 2.0 and ISO/IEC 27001:2022 (Annex A) as a checklist, starting with basic cyber hygiene (CIS IG1). In NIST terms this lab is about Protect.

| What I did | Why this way | Based on |
|---|---|---|
| The Secret is created at deploy time with two random 32 character values. No password is kept in git | With fixed values in `secret.yml`, everyone who reads the repo knows the password of every lab built from it | CIS 5.2, NIST PR.AA-01, ISO A.5.17 |
| nginx runs as user 101 with `runAsNonRoot`, no privilege escalation, all Linux capabilities dropped and the default seccomp profile. These are the settings the "restricted" Pod Security Standard asks for | With nginx as root, a break in gives root inside the container and more ways to attack the node. With `runAsNonRoot`, Kubernetes refuses to start an image that wants to run as root | CIS 5.4, NIST PR.AA-05, ISO A.8.2 |
| The app service account can only `get` and `list` pods and configmaps, and the nginx pods do not get its token | nginx never talks to the Kubernetes API. With a mounted token, a break in could use it to read data from the cluster | CIS 3.3, NIST PR.AA-05, ISO A.8.3 |
| Default deny for incoming traffic in `secure-app`, only port 8080 on the nginx pods is open. This needs Calico, see the note above | Without it any pod in the cluster can reach any pod in `secure-app` on any port, also pods added here later | CIS 13.4, NIST PR.IR-01, ISO A.8.22 |
| A pinned, supported image from the NGINX publisher: nginx 1.30.9 on Alpine 3.24 | The old `nginx:1.25-alpine` was out of support since May 2024 and got no security fixes. A fixed number means every run uses the version I tested | CIS 2.2, NIST PR.PS-02, ISO A.8.8 |

**Not covered here:** Secrets are only base64 encoded in etcd, not encrypted at rest. The namespace has no Pod Security Admission label, so other pods there are not forced to follow the restricted profile. The container root filesystem is writable. There is no TLS in front of nginx.

## Problems I ran into

- **Pods stuck in `CreateContainerConfigError`.** The deployment asked for the key `DB_PASS`, but the Secret has `DB_PASSWORD`. `kubectl describe pod` showed the exact message.
- **Pods restarting every minute.** The probes checked `/healthz`, which nginx does not serve, so they got 404. Changing the path to `/` fixed it.
- **HPA showed `cpu: <unknown>/70%`.** Minikube does not run metrics-server by default. Enabling the addon fixed it.

## What I learned

- Reading `kubectl describe` and events first saves a lot of guessing.
- Secrets are only base64 encoded, so access to them has to be limited with RBAC.
- The difference between a Role and a ClusterRole, and how to test permissions with `kubectl auth can-i`.
