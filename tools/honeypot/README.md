# Secure Front bait server (honeypot)

A cheap cloud server you rent becomes bait. It runs
[Cowrie](https://github.com/cowrie/cowrie), a well-known fake SSH/Telnet
server: bots log in to a fake shell and everything they type is recorded.
Nothing real sits behind it.

- **Your real login** moves to port 22222, key only, no passwords.
- **Ports 22 and 23** go to the bait once you activate.
- **The bait can't reach out**: the firewall only lets it answer whoever
  knocks. (Download URLs they try are recorded, not fetched. `--allow-downloads`
  turns on slow fetching to 80/443 if you ever want the files.)
- **Off-box logs**: alerts when someone gets in, a quiet log every 15 minutes,
  a digest every 6 hours, all to your ntfy topic. The ntfy app keeps them on
  your phone, so wrecking the server doesn't erase what it caught.
- **Can't lock you out**: setup keeps port 22 working for you until you log in
  on 22222 and activate.

## Easiest: from your phone

    securefront hp setup

It makes a key, walks you through the server's IP, installs everything over
SSH, activates, and shows your alert topic for the ntfy app.

## By hand, on the server (Ubuntu 24.04)

    curl -fsSL https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full/tools/honeypot/server-setup.sh -o setup.sh && sudo bash setup.sh --topic YOUR-TOPIC

Then log in again on port 22222 and run `sudo honeypot activate`.

## On the server

    sudo honeypot status      # health + last 24 h counts
    sudo honeypot recent 48   # who got in, what they typed, top IPs and logins
    sudo honeypot test        # test alert to your phone
    sudo honeypot export > logs.tar.gz
    sudo honeypot off / on

## VPN

Turn your VPN on before you manage the server. The server's own login records
then show the VPN's address, not your home's. Alerts only ever show the
attackers' addresses.

Only run this on a server you own. Don't scan or probe anyone else's.
