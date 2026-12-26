# gateway

**The front desk of the server.** You open `https://vaultwarden.example.internal`, and this stack
makes sure the name is found, the connection is encrypted, and you land at the right app.

| Container | Its job |
|---|---|
| `npmplus` | **Reverse proxy:** takes every visit and passes it to the right app. Has a web page to manage this. |
| `dnsmasq` | **Address book (DNS):** answers every `*.example.internal` name with your server's IP. |
| `step-ca` | **Certificate authority:** makes the certificates for `https`, so you don't need a public domain. |
| `blocky` | **Ad blocker:** blocks ads and trackers for devices on the VPN. |

## Start

1. Fill in the settings. The comments in the file explain each one:
   ```bash
   cp .env.example .env && nano .env
   ```
2. In `dnsmasq/dnsmasq.conf`, replace `<blocky-ip>` with the `BLOCKY_IP` from your `.env`.
3. Start it, then set up the certificate authority once:
   ```bash
   sudo install -d -o 10004 -g 10004 step-ca-data
   docker compose up -d
   sudo ./pki-setup.sh example.internal
   sudo chmod 644 step-ca-data/certs/root_ca.crt   # public certificate, other stacks read it
   ```
4. Open the admin page. It only listens on the server itself, so go through SSH from your computer,
   then open `https://localhost:8181` and create your account (the certificate warning is normal
   here):
   ```bash
   ssh -L 8181:127.0.0.1:81 <user>@<server-lan-ip>
   ```

## Trust your certificates

Copy `step-ca-data/certs/root_ca.crt` to each of your devices and install it as a trusted root
certificate. You do this once per device, and it covers all apps. **Never share the rest of
`step-ca-data`:** it holds the private keys.

## Add an app

In the NPMplus admin page, create a new proxy host:

1. **Domain:** `<app>.example.internal`
2. **Forward to:** the address from this table
3. **Certificate:** request a new one with the HTTP challenge. It comes from your own `step-ca`.

| App | Domain | Forward to |
|---|---|---|
| NPMplus admin page | `npmplus` | `https://127.0.0.1:81` |
| wg-easy | `wireguard` | `http://wg-easy:51821` |
| Vaultwarden | `vaultwarden` | `http://vaultwarden:8080` |
| Nextcloud | `nextcloud` | `http://nextcloud:80` |
| OnlyOffice | `onlyoffice` | `http://onlyoffice:80` |
| Jellyfin | `jellyfin` | `http://jellyfin:8096` |
| Obsidian sync | `obsidian` | `http://obsidian-sync:5984` |
| ntfy | `ntfy` | `http://ntfy:8080` |
| wud | `wud` | `http://wud:3000` |
| Gatus | `gatus` | `http://gatus:8080` |
| Grafana | `grafana` | `http://grafana:3000` |

## Good to know

- **Only using some of the apps?** NPMplus joins the network of every app, so all networks from the
  main README must exist. Or remove the ones you don't need from `docker-compose.yml`.
- **No certificate?** `step-ca` checks each name by calling your server on ports 80 and 443. If the
  server has a firewall, allow both ports from `GATEWAY_SUBNET`.
- **Names not found?** Only devices that use this DNS know them. The VPN sets that up for you
  ([`wg-easy/`](../wg-easy)). Without the VPN, set your device's DNS server to the server's IP.
- **Extra lock (optional):** `./client-cert.sh new <device>` makes a certificate for one device. You
  can then let only devices with such a certificate open an admin page; `nginx/http.conf` shows how.
