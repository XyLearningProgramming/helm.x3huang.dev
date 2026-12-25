# Traefik (owned by k3s)

Traefik is installed and upgraded by **k3s itself** via the bundled `HelmChart`
(`traefik` + `traefik-crd`) and the `HelmChartConfig` in `kube-system`.
k3s's helm-controller is the single owner of the release. **helmfile does not
manage Traefik** — there is deliberately no `traefik` release in
`helmfile.yaml.gotmpl`, and the `traefik` chart repository is not declared.

## Steady state

- `HelmChartConfig.yaml` is the **canonical copy** of the values applied on the
  k3s **server** node. To change Traefik settings: edit that file, then
  `kubectl apply -f traefik/HelmChartConfig.yaml` (or copy it to
  `/var/lib/rancher/k3s/server/manifests/traefik-config.yaml` on the server).
- k3s version changes re-apply the bundled chart; these values are merged on
  top and survive k3s upgrades.

## Notes

- k3s 1.37.2 bundles chart 41.6.101 (`41.6.1`) / Traefik 3.7.15. To pin a different image,
  set `image.tag` (e.g. `"3.7.19"`) in the HelmChartConfig `valuesContent`.
- The Cloudflare `forwardedHeaders.trustedIPs` lists in the HelmChartConfig
  are static; refresh them periodically from
  <https://www.cloudflare.com/ips-v4> and <https://www.cloudflare.com/ips-v6>.
- The dead `traefik:` block that historically sat in
  `/etc/rancher/k3s/config.yaml` was removed during the 2026-11 cleanup — k3s
  never consumed it; live values come only from the HelmChartConfig.
- The pre-migration helmfile values (`traefik/values.yaml.gotmpl`) were removed
  after the migration completed; git history retains them if ever needed.
- `traefik-dashboard/` is an on-demand debug helper (Ingress + Service +
  apply script), intentionally not part of any chart.

## Client IP preservation

The Traefik Service uses `externalTrafficPolicy: Local` and the deployment runs
two replicas spread one-per-node (`topologySpreadConstraints`). Both nodes are
public entrypoints, so every node that receives traffic has a local endpoint.
With the default `Cluster` policy the k3s service LB source-NATs connections
and every request appeared to come from `10.42.x.0` (breaking Cloudflare
`forwardedHeaders` trust, access logs, and the client IP seen by the mail
server via PROXY v2). If you ever scale Traefik below one pod per node, switch
back to `Cluster` or traffic to the empty node is dropped.

## Routes that use a plugin

- The main site's route (`frontend-frontend-nuxt` in namespace `frontend`)
  uses the router setting `block-metrics`, which blocks `/metrics`. That setting
  is a plugin (`spec.plugin.blockpath`).
- The router loads plugins once, when its process starts, by downloading them
  from `plugins.traefik.io`. It does not try again later.
- When the download fails at start, the router logs
  `Plugins are disabled because an error has occurred`. Every route that uses
  a plugin is then left out: its paths answer `404 page not found` from the
  router, while all other routes keep working.
- The chart gives the router the folder for plugins (`/plugins-storage`)
  whenever `experimental.plugins` is set.

| Finding | Meaning | Action |
|---|---|---|
| One site answers `404 page not found` on every path, other routes work, and the site's pod is running | The route needs a plugin that the router could not load at its last start | Restart the router: `kubectl -n kube-system rollout restart deploy/traefik`. All routes are interrupted for a few seconds |
| The first lines of the router's log say `Plugins loaded` | The plugin is in use | Nothing to do |
| The main site is down after a node restart | The router started before name resolution was ready, so the download failed | Same restart as above |

Incident from 2026-11-30 to 2026-12-25: the main site answered 404 on every
path. On 2026-12-25 the plugin folder was present and the download worked from
the router's node. A restart of the router on that day restored the route with
no other change, and the plugin blocked `/metrics` again. So the plugin had not
been loaded when the router started on 2026-11-30. That start fell in a node
restart, fourteen seconds before the cluster's name service finished its own
restart. The router's start-up log lines had been rotated away, so the failed
download at that start is inferred from the timing.

Keep the log level at `INFO`. With `DEBUG` access logging, the router's log
fills and rotates within a day, and its start-up lines are lost.
