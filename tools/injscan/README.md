# injscan

A starter prompt-injection scanner for Termux. It reads a file, a web page
or piped text and points out words aimed at an AI that a person isn't meant
to notice: hidden HTML text, orders in comments and alt text, invisible
characters, look-alike letters, encoded blobs and leaky image links.

It only reads. It never runs, opens or follows what it scans.

    injscan --demo              # try it on the 3 practice files
    injscan page.html           # scan a file
    injscan https://site.com    # download a page and scan it
    cat email.txt | injscan     # scan piped text
    injscan --rules             # what each rule means
    injscan --json FILE         # results as JSON

Exit code: 0 clean, 1 something found, 2 couldn't read it.

"Weaker signs" are things normal writing also has (like "send the file"),
so they only count strongly when they're hidden.

## Scanner page

    injscan-web                 # start it and open http://127.0.0.1:8091
    injscan-web stop

Paste text, pick files, drop files (DeX, tablet) or give a link. It only
listens on 127.0.0.1 and refuses requests from other websites. In Chrome,
menu → Add to home screen gives it an icon (start `injscan-web` first
after a restart).

## Share to scan

    injscan-share on | off | status

On: Share → Termux in any app scans the link, or the file after you tap
Edit. A handler you already had (like t-launcher's inbox) is kept in
~/.injscan/prev and still runs after the scan when you press Enter.
Off puts the old one back. The installer turns it on; install with
`--no-share` to skip that.
