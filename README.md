# Self-hosted server

Run your own private cloud at home: passwords, files, calendar, notes, movies and more, on one
small Linux server. Nothing is open to the internet except a VPN, so only your own devices get in.

Each folder is one ready-made [Docker Compose](https://docs.docker.com/compose/) setup (a "stack")
with a short README. Take the whole thing or only the parts you like.

## How it works

```mermaid
flowchart LR
    you["📱 💻 <b>You</b><br/>at home or<br/>anywhere else"]
    stranger["🚫 <b>Everyone else</b><br/>on the internet"]

    subgraph server["🏠 Your server at home"]
        vpn["<b>1. VPN</b><br/>the only door<br/><i>wg-easy</i>"]
        proxy["<b>2. Reverse proxy</b><br/>finds the right app<br/><i>gateway</i>"]
        apps["<b>3. Your apps</b><br/>passwords, files,<br/>movies, notes"]
        watch["<b>4. Monitoring</b><br/>alerts you if<br/>something breaks<br/><i>gatus, ntfy</i>"]
    end

    you ==>|"encrypted<br/>tunnel"| vpn
    stranger -.-x|"no way in"| vpn
    vpn ==> proxy
    proxy ==> apps
    watch -->|"checks"| apps

    classDef ok fill:#dbeafe,stroke:#2563eb,color:#111827
    classDef no fill:#fee2e2,stroke:#dc2626,color:#111827
    classDef mon fill:#dcfce7,stroke:#16a34a,color:#111827
    class you,vpn,proxy,apps ok
    class stranger no
    class watch mon
    style server fill:transparent,stroke:#6b7280
    linkStyle default stroke:#6b7280
```

**Example:** you open `https://jellyfin.example.internal` on your phone.

1. **VPN:** your phone is connected to it, so it is as if you were at home.
2. **Reverse proxy:** the server's own address book (DNS) sends you here. The proxy shows a valid
   certificate, made by the server itself, and passes you on to the right app.
3. **Your app:** Jellyfin opens.
4. **Monitoring:** if Jellyfin ever stops answering, your phone gets a message.

For everyone outside your network, that address does not even exist.

## What is in here

**The base** (start with these two)

| Folder | What it does for you |
|---|---|
| [`gateway/`](gateway) | The front desk: addresses, certificates, and ad blocking for all your apps |
| [`wg-easy/`](wg-easy) | The VPN (WireGuard), managed in a simple web page |

**The apps** (pick what you want)

| Folder | What it does for you | Replaces for example |
|---|---|---|
| [`vaultwarden/`](vaultwarden) | Password manager | 1Password, LastPass |
| [`nextcloud/`](nextcloud) | Files, calendar and office documents | Google Drive, OneDrive |
| [`jellyfin/`](jellyfin) | Your own movies and series | Netflix, Plex |
| [`obsidian/`](obsidian) | Syncs your Obsidian notes between devices | Obsidian Sync |

**Keeping it healthy** (recommended once the apps run)

| Folder | What it does for you |
|---|---|
| [`ntfy/`](ntfy) | Sends messages from the server to your phone |
| [`wud/`](wud) | Tells you when an app has an update |
| [`monitoring/`](monitoring) | Charts and logs: how is the server doing? |
| [`gatus/`](gatus) | Checks everything all the time and raises the alarm |
| [`host/`](host) | A few settings and checks for the server itself, outside Docker |

**Extra**

| Folder | What it does for you |
|---|---|
| [`sandbox/`](sandbox) | A throwaway virtual machine for game servers and experiments |

## Install

**You need:** a Linux server with [Docker](https://docs.docker.com/engine/install/) and the Compose
plugin (the files are written for Debian), a router where you can forward one port, and some
comfort with the command line. A NAS is optional.

**1. Get the files.** Some files expect the folder `/opt/stacks`:

```bash
sudo git clone https://github.com/IAbrahamI/selfhostedServer.git /opt/stacks
sudo chown -R "$USER": /opt/stacks
cd /opt/stacks
```

**2. Choose your domain.** It only exists inside your network, so you don't have to buy one. Names
ending in `.internal` are reserved for this. Replace the example everywhere:

```bash
grep -rlZ 'example\.internal' . --exclude-dir=.git | xargs -0 sed -i 's/example\.internal/home.internal/g'
```

**3. Create the Docker networks.** Every app gets its own, so apps can't reach each other:

```bash
for app in vaultwarden jellyfin obsidian wud ntfy gatus grafana nextcloud onlyoffice; do
  docker network create proxy-$app
done
docker network create --subnet <free-private-subnet/24> proxy-wgeasy
```

**4. Start the stacks in this order:** `gateway`, `wg-easy`, then the apps you want, then `ntfy`,
`wud`, `monitoring` and `gatus`. It is always the same routine, and the README in each folder has
the details:

1. If there is a `.env.example`, copy it to `.env` and fill it in.
2. Create the secrets the stack needs (next section).
3. Create the data folders.
4. `docker compose up -d`
5. Add the app's address in the reverse proxy ([how to](gateway#add-an-app)).

**Placeholders:** everything in `<...>` is for you to fill in, for example `<server-lan-ip>`.
`${...}` in a compose file is filled in from the `.env` file.

**User IDs:** most containers run as their own user without special rights. The numbers in the
compose files (`10001`, `10002`, ...) are only examples: set up your own UIDs to fit your needs, and
give the data folders and secrets the same owner.

## Secrets

Passwords and tokens never go into the compose files. Each one is a small file in `/opt/secrets`
that only the container using it can read.

Paste this helper once per terminal. It creates a random secret:

```bash
sudo install -d -m 700 /opt/secrets
new_secret() {  # new_secret <file> <owner-uid>
  printf %s "$(openssl rand -hex 24)" | sudo tee "/opt/secrets/$1" >/dev/null
  sudo chown "$2:$2" "/opt/secrets/$1" && sudo chmod 400 "/opt/secrets/$1"
}
```

| File in `/opt/secrets` | Used by | What it is | How to create it |
|---|---|---|---|
| `nextcloud-db-password` | nextcloud | Database password | `new_secret nextcloud-db-password 10021` |
| `nextcloud-admin-password` | nextcloud | First login of the admin | `new_secret nextcloud-admin-password 0` |
| `onlyoffice-jwt` | nextcloud | Shared key between Nextcloud and OnlyOffice | `new_secret onlyoffice-jwt 0` |
| `wud_password` | wud | Login for the web page (user `admin`) | `new_secret wud_password 10003` |
| `ntfy-wud-token` | wud | Lets wud send messages to your phone | Made by ntfy, see [`wud/`](wud) |
| `grafana_admin_password` | monitoring | First login for Grafana (user `admin`) | `new_secret grafana_admin_password 10010` |
| `gatus.yaml` | gatus | Tokens for alerts and host checks | Copy the example, see [`gatus/`](gatus) |
| `gatus-push-token` | host | Lets the host checks report to Gatus | `new_secret gatus-push-token 0` |
| `sandbox_ssh_ed25519` | sandbox | Key to log in to the sandbox VM | Created for you by `sandbox.sh` |

To read one later: `sudo cat /opt/secrets/<file>`. Keep a copy in your password manager, and never
commit this folder.

## How it stays safe

- **One door.** The router forwards a single port, for the VPN. No app is reachable from outside.
- **Separated apps.** Each app has its own network. If one gets hacked, it can't reach the others.
- **Few rights.** Where the app allows it, containers run without root, with a read-only file
  system and with limits on memory and CPU.
- **Fixed versions.** Every image has a version number, so nothing updates by surprise.

**Not included: backups.** Set up your own for `/opt/stacks` and `/opt/secrets`, for example with
[restic](https://restic.net), and test the restore.

## License

[MIT](LICENSE): use it, change it, share it. It comes without warranty.
