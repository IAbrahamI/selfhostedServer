# ntfy

**Messages from your server to your phone.** Other stacks use it to tell you that something is
broken or that an update is available.

## Start

```bash
sudo install -d -o 10006 -g 10006 data
docker compose up -d
```

Add `ntfy.example.internal` in the reverse proxy ([how to](../gateway#add-an-app)) and turn on
Websockets there.

## Create the users

Nobody can read or send anything until you allow it. Your phone may only read; each sender may only
write to its own topic (a topic is like a channel):

```bash
docker compose exec ntfy ntfy user add phone                       # asks for a password
docker compose exec ntfy ntfy access phone 'server-*' read-only

docker compose exec ntfy ntfy user add wud
docker compose exec ntfy ntfy access wud server-updates write-only

docker compose exec ntfy ntfy user add gatus
docker compose exec ntfy ntfy access gatus server-alerts write-only
```

A sender logs in with a token instead of a password. You need one each for [`wud/`](../wud) and
[`gatus/`](../gatus):

```bash
docker compose exec ntfy ntfy token add wud
docker compose exec ntfy ntfy token add gatus
```

## On your phone

Install the ntfy app, set `https://ntfy.example.internal` as the server, log in as `phone`, and
subscribe to `server-alerts` and `server-updates`.

## Good to know

Your phone needs the VPN to receive messages. The server keeps them for 7 days, so you get them the
next time you connect.
