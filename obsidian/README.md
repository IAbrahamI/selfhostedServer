# obsidian

**Syncs your Obsidian notes between all your devices.** This is a small database (CouchDB) that the
free Obsidian plugin [Self-hosted LiveSync](https://github.com/vrtmrz/obsidian-livesync) talks to.

## Start

1. Create the folders and the admin login. Pick your own password:
   ```bash
   mkdir -p data etc
   printf '[admins]\nadmin = <your-password>\n' > etc/docker.ini
   sudo chown -R 5984:5984 data etc && sudo chmod 700 etc
   docker compose up -d
   ```
   CouchDB replaces the password in that file with a scrambled version (a hash) when it starts.
2. Add `obsidian.example.internal` in the reverse proxy ([how to](../gateway#add-an-app)).
3. Prepare the database and connect the plugin by following the
   [LiveSync guide](https://github.com/vrtmrz/obsidian-livesync/blob/main/docs/setup_own_server.md)
   from step 2 on. Use `https://obsidian.example.internal` as the hostname.

## Good to know

- Turn on end-to-end encryption in the plugin. The server then only stores unreadable data.
- Sync is not a backup: a note you delete is deleted everywhere. Back up `data`.
