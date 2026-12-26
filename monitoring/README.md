# monitoring

**Charts and logs: what is my server doing?** Open Grafana when you want to know why something is
slow, or what happened last night. It doesn't send alerts; that is the job of [`gatus/`](../gatus).

| Container | Its job |
|---|---|
| `grafana` | The web page with the charts. The only part you open. |
| `prometheus` | Stores the numbers for 30 days |
| `node-exporter` | Measures the server: CPU, memory, disk, temperature |
| `telegraf` | Measures each container |
| `loki` | Stores the logs for 14 days |
| `alloy` | Collects the logs and sends them to Loki |
| `socket-proxy` | Lets the others read from Docker, but not control it |

## Start

1. Pick a small free network. The comment in the file explains it:
   ```bash
   cp .env.example .env && nano .env
   ```
2. Create the login with `new_secret` from the [main README](../README.md#secrets), and the folders:
   ```bash
   new_secret grafana_admin_password 10010
   sudo install -d -o 10010 -g 10010 grafana/data
   sudo install -d -o 10011 -g 10011 prometheus/data
   sudo install -d -o 10012 -g 10012 loki/data
   sudo install -d -o 10013 -g 10013 alloy/data
   docker compose up -d
   ```
3. Add `grafana.example.internal` in the reverse proxy ([how to](../gateway#add-an-app)). Log in as
   `admin`.

## Good to know

- **No server numbers?** If the server has a firewall, allow TCP port `9100` from
  `MONITORING_HOST_SUBNET`. Keep it closed for everyone else.
- **No system logs?** `group_add` in `compose.yaml` must be the number from
  `getent group systemd-journal`.
- **Some tiles stay empty:** the "Trivy" ones show results of a security scan that is not part of
  this repo. Delete them if you like.
- **More detail:** import the dashboard "Node Exporter Full" (ID `1860`) from grafana.com.
- Change the dashboards in `grafana/dashboards/`, not in the web page.
