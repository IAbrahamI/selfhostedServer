# vaultwarden

**Your own password manager.** It works with all the normal Bitwarden apps and browser extensions,
but the passwords are stored on your server.

## Start

```bash
sudo install -d -o 10002 -g 10002 -m 700 vw-data
docker compose up -d
```

Add `vaultwarden.example.internal` in the reverse proxy ([how to](../gateway#add-an-app)).

## Create your account

New accounts are switched off, so nobody can sign up by surprise. For your own account:

1. Set `SIGNUPS_ALLOWED: 'true'` in `docker-compose.yml` and run `docker compose up -d`.
2. Open the web page and create your account.
3. Set it back to `'false'` and run `docker compose up -d` again.

In the Bitwarden app, choose "self-hosted" and enter `https://vaultwarden.example.internal`.

## Good to know

- Your master password can't be reset. Keep it somewhere safe on paper.
- `vw-data` holds all your passwords (encrypted). Back it up.
