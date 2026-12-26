# host

**A few files for the server itself, not for Docker.** They are optional. The folders under `files/`
show where each file belongs: `files/etc/docker/daemon.json` goes to `/etc/docker/daemon.json`.

## Smaller Docker networks

Docker reserves a huge address range for every network and runs out after about 30. This setting
makes them small. Do it **before** you create any networks:

```bash
sudo install -m 644 files/etc/docker/daemon.json /etc/docker/daemon.json   # replaces your own, if you have one
sudo systemctl restart docker
```

## Host checks

Gatus runs inside Docker and can't see everything. This script checks the server from the outside
and reports to [`gatus/`](../gatus):

| Check | Raises the alarm when |
|---|---|
| Disk | it is more than 85 % full |
| Services | a system service has failed |
| Reboot | a new kernel is waiting for a restart |
| SSH | there were 5 or more failed logins in 10 minutes |
| System files | an installed program was changed (once a day) |
| NAS | the NAS folders can't be read (every 3 hours) |
| Backup | the last backup is too old or failed |

```bash
sudo apt install debsums
sudo install -D -m 755 files/opt/monitor/host-check.sh /opt/monitor/host-check.sh
sudo install -m 644 files/etc/systemd/system/* /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now host-check.timer integrity-check.timer nas-check.timer
```

## Good to know

- The backup check expects a systemd timer named `restic-backup.timer`. The NAS check expects
  `/mnt/nas/media/Movies` and `/mnt/nas/cloud/Shared`. Change these in the script to fit your
  server, or remove the check there and in `/opt/secrets/gatus.yaml`.
- The script needs the push token from the [`gatus/`](../gatus) setup.
