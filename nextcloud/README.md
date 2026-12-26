# nextcloud

**Your own cloud: files, calendar and office documents.** Share folders with family or friends and
edit documents together in the browser. This is the largest stack; plan about 6 GB of memory for it.

| Container | Its job |
|---|---|
| `nextcloud` | The app itself |
| `nextcloud-db` | Database (PostgreSQL) |
| `nextcloud-redis` | Short-term memory that keeps it fast (Valkey) |
| `onlyoffice` | Edits Word, Excel and PowerPoint files in the browser |
| `clamav` | Scans uploads for viruses |

## Start

1. In `compose.yaml`, replace `<admin-username>` with a name you like.
2. Create the passwords with `new_secret` from the [main README](../README.md#secrets):
   ```bash
   new_secret nextcloud-db-password 10021
   new_secret nextcloud-admin-password 0
   new_secret onlyoffice-jwt 0
   ```
3. Create the folders. `/mnt/nas` is where your files go: a NAS share mounted there, or just a
   normal folder.
   ```bash
   sudo install -d -o 33 -g 33 -m 750 html data
   sudo install -d -o 10021 -g 10021 -m 700 db
   sudo install -d /mnt/nas
   sudo install -d -o 33 -g 33 /mnt/nas/cloud/Shared
   docker compose up -d
   ```
   The first start takes about 5 minutes.
4. Add `nextcloud.example.internal` and `onlyoffice.example.internal` in the reverse proxy
   ([how to](../gateway#add-an-app)), with Websockets on. For Nextcloud, also put this in the
   advanced settings, so large uploads and calendar apps work:
   ```nginx
   client_max_body_size 0;
   proxy_request_buffering off;
   location = /.well-known/carddav { return 301 /remote.php/dav/; }
   location = /.well-known/caldav  { return 301 /remote.php/dav/; }
   ```

## Set it up (once)

`occ` is Nextcloud's command line tool. Paste the first line, then the rest:

```bash
occ() { docker exec -u www-data nextcloud php occ "$@"; }

# Apps: extra folders, two-factor login, virus scan, office, calendar
occ app:enable files_external
for app in twofactor_totp files_antivirus onlyoffice calendar; do occ app:install $app; done

# Virus scan of every upload
occ config:app:set files_antivirus av_mode --value=daemon
occ config:app:set files_antivirus av_host --value=clamav
occ config:app:set files_antivirus av_port --value=3310
occ config:app:set files_antivirus av_stream_max_length --value=104857600

# Office
occ config:system:set allow_local_remote_servers --type=boolean --value=true
occ config:app:set onlyoffice DocumentServerUrl --value=https://onlyoffice.example.internal/
occ config:app:set onlyoffice DocumentServerInternalUrl --value=http://onlyoffice/
occ config:app:set onlyoffice StorageUrl --value=http://nextcloud/
occ config:app:set onlyoffice jwt_secret --value="$(sudo cat /opt/secrets/onlyoffice-jwt)"

# A group, and a folder everyone in it can use
occ group:add family
occ files_external:create Shared local null::null -c datadir=/mnt/nas/cloud/Shared
occ files_external:applicable --add-group=family <id>    # the number the line above printed
```

Nextcloud also needs a small job every 5 minutes. Run `occ background:cron`, then `sudo crontab -e`
and add:

```
*/5 * * * * docker exec -u www-data nextcloud php -f /var/www/html/cron.php
```

## Good to know

- **Add people** in the web page under Accounts and put them in the `family` group.
- **Require two-factor login** for everyone with `occ twofactorauth:enforce --on`.
- **Calendar on the phone:** built in on iPhone (add a CalDAV account), DAVx⁵ on Android. Use an app
  password from your Nextcloud security settings.
- **Where things are:** only files in shared folders like `Shared` are on `/mnt/nas`. Everything else
  is in `data`. Back up both, and the database.
