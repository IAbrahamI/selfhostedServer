# wg-easy

**The VPN: your private tunnel home.** With it, your phone and laptop reach your apps from
anywhere, as if they were in your home network. It is the only part the internet can see.

## Start

1. Set the fixed IP (any free one in the `proxy-wgeasy` network you created):
   ```bash
   cp .env.example .env && nano .env
   docker compose up -d
   ```
2. On your **router**, forward UDP port `51820` to your server. No other port is needed.
3. Add the web page `wireguard.example.internal` in the reverse proxy
   ([how to](../gateway#add-an-app)). Your computer needs the server as its DNS server to open it
   until the VPN works.
4. In the web page, enter your public address as the host, and set for the clients:
   - **DNS:** the `DNSMASQ_IP` from `gateway/.env`, so your app names work.
   - **Allowed IPs:** your server's IP and `DNSMASQ_IP`, each with `/32`. Only visits to your server
     then use the tunnel. `0.0.0.0/0` sends all traffic through it.
5. Create one client per device and scan its QR code with the WireGuard app.

## Good to know

- **Home IP changes sometimes?** Use a dynamic DNS name as the host. Many routers have this built in.
- **Test it properly:** turn off Wi-Fi on your phone and open one of your apps over mobile data.
- **Connected, but nothing loads?** The container has two networks. If the masquerade rule under
  Hooks names one interface (`-o ...`), remove that part so it works on both.
