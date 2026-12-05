#!/usr/bin/env python3
"""Adds one release to appcast.xml (the Sparkle update feed) and prints its notes.

  appcast.py notes <version>          print that version's section of docs/release-notes.md
  appcast.py add <version> <build> <dmg-url> <ed-signature> <length>
                                      put a new <item> at the top of appcast.xml, notes included

Standard library only. The notes markdown is the small subset release-notes.md uses:
bullets, **bold**, `code` and [links](url).
"""
import email.utils
import html
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
NOTES = ROOT / "docs" / "release-notes.md"
APPCAST = ROOT / "appcast.xml"
MIN_MACOS = "26.0"

EMPTY = """<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>MacMoney</title>
    <link>https://github.com/sirforce/macosmoney</link>
    <description>MacMoney updates</description>
    <language>en</language>
  </channel>
</rss>
"""


def notes(version: str) -> str:
    m = re.search(rf"^## {re.escape(version)}\s*\n(.*?)(?=^## |\Z)", NOTES.read_text(), re.M | re.S)
    if not m:
        sys.exit(f"No '## {version}' section in {NOTES.relative_to(ROOT)}. Write the release notes first.")
    return m.group(1).strip()


def inline(text: str) -> str:
    text = html.escape(text, quote=False)
    text = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", text)
    text = re.sub(r"`(.+?)`", r"<code>\1</code>", text)
    return re.sub(r"\[(.+?)\]\((.+?)\)", r'<a href="\2">\1</a>', text)


def to_html(md: str) -> str:
    out, in_list = [], False
    for line in md.splitlines():
        if line.startswith("- "):
            if not in_list:
                out.append("<ul>")
                in_list = True
            out.append(f"<li>{inline(line[2:])}</li>")
            continue
        if in_list:
            out.append("</ul>")
            in_list = False
        if line.strip():
            out.append(f"<p>{inline(line)}</p>")
    if in_list:
        out.append("</ul>")
    return "\n".join(out)


def add(version, build, url, signature, length):
    feed = APPCAST.read_text() if APPCAST.exists() else EMPTY
    if f"<sparkle:shortVersionString>{version}</sparkle:shortVersionString>" in feed:
        sys.exit(f"appcast.xml already lists {version}.")
    item = f"""    <item>
      <title>MacMoney {version}</title>
      <pubDate>{email.utils.formatdate(usegmt=True)}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{MIN_MACOS}</sparkle:minimumSystemVersion>
      <description><![CDATA[
{to_html(notes(version))}
      ]]></description>
      <enclosure url="{url}" length="{length}" type="application/octet-stream" sparkle:edSignature="{signature}"/>
    </item>
"""
    # Newest first: after the channel's own elements, before any existing item.
    at = feed.find("    <item>")
    at = at if at >= 0 else feed.find("  </channel>")
    APPCAST.write_text(feed[:at] + item + feed[at:])


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "notes":
        print(notes(sys.argv[2]))
    elif len(sys.argv) == 7 and sys.argv[1] == "add":
        add(*sys.argv[2:])
    else:
        sys.exit(__doc__)
