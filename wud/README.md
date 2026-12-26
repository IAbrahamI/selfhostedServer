# wud

**Tells you when an app has an update.** What's Up Docker compares the versions you run with the
newest ones and sends a message to your phone. It never updates anything by itself.

## Start

1. Create the login password with `new_secret` from the [main README](../README.md#secrets):
   ```bash
   new_secret wud_password 10003
   ```
2. Store the ntfy token of the user `wud` ([how to get it](../ntfy#create-the-users)). Paste the
   token, press Enter, then Ctrl+D:
   ```bash
   sudo tee /opt/secrets/ntfy-wud-token >/dev/null
   sudo chown 10003:10003 /opt/secrets/ntfy-wud-token && sudo chmod 400 /opt/secrets/ntfy-wud-token
   ```
3. Start it:
   ```bash
   sudo install -d -o 10003 -g 10003 store
   docker compose up -d
   ```
4. Add `wud.example.internal` in the reverse proxy ([how to](../gateway#add-an-app)). Log in as
   `admin`.

## Install an update

Read the app's release notes, change the version number in its compose file, then:

```bash
docker compose pull && docker compose up -d
```

## Good to know

- The `wud.tag.include` label in each compose file says which version numbers count as an update.
- wud can only look at Docker, not control it: `socket-proxy` sits in between and lets only reading
  through.
