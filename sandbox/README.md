# sandbox

**A throwaway computer inside your server.** Use it for a game server with friends, or to try things
that might break. When you are done, you wipe it and the next project starts clean.

It is a virtual machine, not a container, and it is locked in: it can't reach your home network, the
server or your other apps. Friends connect through [Tailscale](https://tailscale.com), not your VPN.

## Start

You need a CPU with virtualization turned on, and these packages (Debian):

```bash
sudo apt install qemu-system-x86 qemu-utils libvirt-daemon-system virtinst cloud-image-utils
```

1. Build the clean base image. You do this once, and it takes a few minutes:
   ```bash
   sudo ./sandbox.sh build-base
   ```
2. Describe your project: memory, disk, and which ports friends may use. Everything is closed until
   you open it:
   ```bash
   cp profiles/example.conf profiles/minecraft.conf && nano profiles/minecraft.conf
   ```
3. Start it and log in:
   ```bash
   sudo ./sandbox.sh new minecraft
   sudo ./sandbox.sh ssh
   ```

Docker and Tailscale are already installed inside.

## Let friends in

1. Once: `sudo ./sandbox.sh acl` prints the Tailscale rules. Add them to your Tailscale policy
   **first**. Friends then reach only this VM, and only the ports you open in the project file.
2. Connect the VM to Tailscale. Inside the VM, run this and open the link it prints:
   ```bash
   sudo tailscale up --advertise-tags=tag:sandbox --hostname=sandbox-minecraft
   ```
3. Share the machine with your friends in the Tailscale admin page.
4. `sudo ./sandbox.sh friends` prints what to send them: the address and the open ports.

With `FRIEND_SSH=on` in the project file, it also makes a login for them: the user `guest` with a
random password. It has no admin rights. Run the same command again after changing the ports, or for a
new password.

### Connect new VMs by themselves (optional)

In the Tailscale admin console, under Trust credentials, create an OAuth credential that only has
**Auth Keys: write** and the tag `tag:sandbox`. Save its secret on the server. Paste it, press Enter,
then Ctrl+D:

```bash
sudo install -m 600 /dev/null /opt/secrets/tailscale-sandbox-key
sudo tee /opt/secrets/tailscale-sandbox-key >/dev/null
```

From then on, `new` connects each VM for you and prints what to send to your friends.

## All commands

| `sudo ./sandbox.sh ...` | What it does |
|---|---|
| `build-base` | Builds the clean base image |
| `new <project>` | Starts a new project |
| `start` / `stop` | Turns the VM on or off |
| `ssh` | Logs you in |
| `tailscale` | Connects the VM to Tailscale with the saved key |
| `friends` | Opens the ports from the project file and makes a new `guest` password |
| `status` | Shows the project and every VM on the machine, and warns if there is more than the one expected |
| `backup` | Saves the folders listed in `BACKUP_PATHS` |
| `acl` | Prints the Tailscale rules |
| `reset` | **Deletes the project and everything in it** |

## Good to know

- After restarting the server, run `sudo ./sandbox.sh boot`. It sets the firewall rules again and
  starts the VM if a project is active.
- Backups don't run by themselves. Run `backup` by hand or add a timer.
