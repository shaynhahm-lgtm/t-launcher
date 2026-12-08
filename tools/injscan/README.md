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

Exit code: 0 clean, 1 something found, 2 couldn't read it.

"Weaker signs" are things normal writing also has (like "send the file"),
so they only count strongly when they're hidden.
