# gatus

**The alarm system.** Every few minutes it opens each app the way you would. If something doesn't
answer, a certificate is about to expire or the disk is filling up, your phone gets a message.

**Start it last:** it needs [`gateway/`](../gateway), [`ntfy/`](../ntfy) and
[`monitoring/`](../monitoring).

## Start

1. Fill in the settings:
   ```bash
   cp .env.example .env && nano .env
   ```
2. Create the file with the tokens. It needs the ntfy token of the user `gatus`
   ([how to get it](../ntfy#create-the-users)), and one push token for the [host checks](../host):
   ```bash
   new_secret gatus-push-token 0            # from the main README
   sudo cat /opt/secrets/gatus-push-token   # goes in every <push token>

   sudo install -o 10007 -g 10007 -m 400 secrets.yaml.example /opt/secrets/gatus.yaml
   sudo nano /opt/secrets/gatus.yaml
   ```
3. In `etc/config.yaml`, replace every `<...>` and delete the checks for things you don't have.
4. Start it:
   ```bash
   sudo install -d -o 10007 -g 10007 data
   docker compose up -d
   ```
5. Add `gatus.example.internal` in the reverse proxy ([how to](../gateway#add-an-app)).

## Good to know

- **Three checks expect `403`** (WireGuard, Gatus and Grafana pages). That is right if you locked
  those pages with device certificates (see [`gateway/`](../gateway)). If not, change `403` to `200`.
- **Host checks not set up?** Delete their lines in `/opt/secrets/gatus.yaml`, or you get alerts
  about missing results.
- **Test it:** stop an app with `docker compose stop` and wait for the message.
- After changing the config, run `docker compose restart`.
