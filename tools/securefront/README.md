# Secure Front

A look-only security kit for Termux. It never uninstalls, switches off,
revokes or changes anything: every command it runs goes through a guard
that refuses write commands.

    securefront          # menu
    securefront check    # phone privacy check
    securefront demo     # the same check on a made-up phone with planted problems
    securefront last     # last saved report (~/.securefront/reports)
    securefront update   # refresh the known-spyware name list
    securefront inj ...  # injscan: hidden AI orders in a file, link or copied text
    securefront hp       # bait server (honeypot): what it caught, alerts, setup

## Phone privacy check

**Basic** (plain Termux): apps you installed and where each came from (Play,
Galaxy Store, an APK file, USB), apps with no home-screen icon, apps with
accessibility (can read the screen), notification readers, your keyboard,
proxy / VPN / private DNS, debugging, APK files in Download, known
spyware names, and apps new since your last check.

**Deep** (Shizuku running, via sukey's rish): adds device admin / device
owner apps, granted permissions (mic, camera, location, texts, call log),
install dates, and recent mic / camera / location use.

Flags come in three levels: LOOK NOW, WORTH A LOOK, FYI. Termux and
Shizuku are sideloaded on purpose and are listed as FYI.

A clean result isn't proof. Also run Play Protect (Play Store > profile >
Play Protect > Scan) and Samsung's Device protection scan (Settings >
Device care > Device protection).

Spyware package names come from Echap's
[stalkerware-indicators](https://github.com/AssoEchap/stalkerware-indicators)
list (CC-BY 4.0), downloaded to `~/.securefront/` by `securefront update`.

## Bait server (honeypot)

`securefront hp` sets up a honeypot on a cloud server you rent and shows what
it caught. Unlike the phone check, this part does change things, but only on
that one server. See [../honeypot/README.md](../honeypot/README.md).

## Install

    bash -c 'curl -fsSL "$0" | bash' https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full/tools/securefront/install.sh
