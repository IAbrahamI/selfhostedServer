# Self-hosted server

Docker Compose files for my home server, free to use as a starting point for your own.
Everything here is a template: no real domains, IPs or secrets. Values you must change are
in each stack's `.env.example`, or marked with `example.internal`.

## How it is built

- **Nothing is reachable from the internet except WireGuard.** The router forwards one UDP port
  to wg-easy. Every web UI is reached over the VPN.
- **Own domain and own certificates.** dnsmasq answers every `*.example.internal` name with the
  reverse proxy's IP, and step-ca (a private CA) issues the certificates through ACME, so no
  public DNS or Let's Encrypt is needed.
- **One network per app.** Each app sits in its own Docker network `proxy-<app>`, shared only
  with the reverse proxy. Apps cannot reach each other.
- **Hardened containers.** Where the app allows it: its own non-root UID, `read_only` root
  filesystem with `tmpfs`, `cap_drop: [ALL]`, `no-new-privileges`, and memory/PID/CPU limits.
- **Secrets stay out of the files.** They live in `/opt/secrets` (root only) and are passed in as
  Docker secrets or `*_FILE` variables.

## Stacks

| Folder | What |
|---|---|
| `gateway/` | NPMplus (reverse proxy), step-ca (private CA), dnsmasq (wildcard DNS). Optional mTLS with device certs (`client-cert.sh`, `nginx/http.conf`) |
| `wg-easy/` | WireGuard VPN with a web UI |
| `vaultwarden/` | Password manager (Bitwarden compatible) |
| `jellyfin/` | Media server with Intel GPU transcoding, media read-only from a NAS |
| `obsidian/` | CouchDB for Obsidian LiveSync |
| `ntfy/` | Push notifications to the phone, deny-all by default |
| `wud/` | What's Up Docker: image update checks, Docker access only through a read-only socket proxy |

## Setup in short

1. Create one network per app, and the VPN network with a fixed subnet (pick a free private /24):
   ```bash
   for app in vaultwarden jellyfin obsidian wud ntfy; do docker network create proxy-$app; done
   docker network create --subnet <free-private-subnet/24> proxy-wgeasy
   ```
2. `gateway/`: copy `.env.example` to `.env` and replace every `<...>` value, then `docker compose up -d`.
   Run `./pki-setup.sh example.internal` once to set up the CA.
3. `wg-easy/`: copy `.env.example` to `.env`, set `WG_EASY_IP`, start it, and set the DNS for VPN clients to the
   dnsmasq IP so `*.example.internal` resolves.
4. Start the other stacks. For each one, add a proxy host in NPMplus that points to
   `<container_name>:<port>` and request its certificate with the HTTP challenge.
5. Put the secrets the compose files expect into `/opt/secrets` (for example `wud_password`).

The UIDs (`1500`, `1501`, ...) and the render group `992` (Jellyfin) are from my machine.
Pick your own and `chown` the data folders to match.
