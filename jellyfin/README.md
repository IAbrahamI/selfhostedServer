# jellyfin

**Your own streaming service.** It plays the movies and series you own, on your TV, phone or in the
browser.

## Start

1. In `docker-compose.yml`, change the two `source:` paths to your movies and series. Jellyfin can
   only read them, never change them.
2. Video conversion uses the Intel graphics chip. Look up its group number:
   ```bash
   cp .env.example .env
   getent group render      # the number in the middle goes into .env as RENDER_GID
   ```
   **No Intel graphics?** Delete the `devices:` and `group_add:` parts instead.
3. Start it:
   ```bash
   sudo install -d -o 10001 -g 10001 config cache
   docker compose up -d
   ```
4. Add `jellyfin.example.internal` in the reverse proxy ([how to](../gateway#add-an-app)), open it
   and follow the setup. Your files are under `/media/movies` and `/media/tv`.

## Good to know

- Turn on hardware conversion under Dashboard → Playback → Transcoding (Intel QuickSync).
- The files on your disk need to be readable for the user ID the container runs as.
