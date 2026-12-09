# tripwire

A honeypot and new-app alarm for Termux, part of Secure Front. Look-only:
it never uninstalls, blocks or changes an app, and every alert stays on the
phone (a Termux:API notification). Nothing is sent anywhere.

    tripwire            # status
    tripwire on | off   # start / stop (on also sets everything up)
    tripwire demo       # watch an alert fire on a practice decoy + a fake spy app
    tripwire alerts     # what it caught (also shown when you open Termux)
    tripwire apps       # new apps it has seen; check now
    tripwire peek       # look at a decoy without setting it off (30 s)
    tripwire replant    # fresh decoys with new fake passwords
    tripwire check      # one check now

## The decoys

Two files full of **fake** logins (bank, email, PayPal, Wi-Fi), made up at
random on your phone, never based on anything real:

- `~/passwords.txt` in Termux. Only Termux (or root) can read this, so if it
  goes off, something running inside Termux read it: a script you ran, a
  package, or someone using Termux on your phone. The alert lists what was
  running in Termux at that moment, newest first.
- `Bank logins.txt` in Download. Any app with file access can see this one.
  The alert names the app that was on screen at the time (needs Shizuku).

Opening, reading, changing, moving or deleting a decoy sends an alert. A
changed copy is kept in `~/.tripwire/evidence/` and a fresh decoy is put back.

## New-app watch

Every 10 minutes (and every 15 from the backup job) it compares your apps to
the list from the day you turned it on.

- **Loud alert**: a new app from an APK file, USB / wireless debugging, an
  unknown source, or one whose name is on the known-spyware list (Echap's
  stalkerware list, which Secure Front downloads).
- **Quiet alert**: a new app from the Play Store or Galaxy Store.
- **Loud alert**: an app newly allowed to "Install unknown apps" (needs Shizuku).
- **Quiet alert**: an APK file showing up in Download.

Each app alert has an **App info** button that opens Android's own page for
that app, where you can see it and uninstall it yourself.

The app list is read through Shizuku (sukey). Plain Termux is tried too, but
newer Android often refuses it. If neither works you get one notice a day.

## What it can't do (no root)

- It can't tell which app opened a decoy for certain. "On screen then" and
  "running in Termux then" are best guesses.
- Android's own file picker and system file services read Download in a way
  this can't see, so a file opened through them may not set it off. Changes
  and deletes are still caught (checked every minute).
- It can't block an install, and it can't see an install that failed.
- It only sees opens while it's running. It starts when Termux opens, when the
  phone boots (Termux:Boot app), and the 15-minute backup job (Termux:API)
  catches changes, deletes and new apps even if Android closed Termux.
- A clean result isn't proof. Also run `securefront check`, Play Protect, and
  Samsung's Device protection scan.

If you open a decoy yourself, it goes off. That's working. Use `tripwire peek`.

## Install

    bash -c 'curl -fsSL "$0" | bash' https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full/tools/tripwire/install.sh
