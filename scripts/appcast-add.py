#!/usr/bin/env python3
"""Add one release to a Sparkle appcast (creates the file if missing). Replaces an item with the same tag.

usage: appcast-add.py <appcast.xml> <app-name> <tag> <build> <download-url> "<sign_update output>" \
                      [--channel beta] [--min-os 14.0] [--notes-url URL]
<sign_update output> is the `sparkle:edSignature="..." length="..."` line Sparkle's sign_update prints.
Stable items carry no channel; beta items get <sparkle:channel>beta</sparkle:channel>.
"""
import argparse, re, sys
import xml.etree.ElementTree as ET
from email.utils import formatdate
from pathlib import Path

SP = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SP)
q = lambda n: f"{{{SP}}}{n}"

p = argparse.ArgumentParser()
for a in ("feed", "app", "tag", "build", "url", "signature"):
    p.add_argument(a)
p.add_argument("--channel", default="")
p.add_argument("--min-os", default="")
p.add_argument("--notes-url", default="")
a = p.parse_args()

def attr(name):
    m = re.search(rf'{re.escape(name)}="([^"]*)"', a.signature)
    if not m:
        sys.exit(f"missing {name} in signature: {a.signature}")
    return m.group(1)

path = Path(a.feed)
if path.exists() and path.stat().st_size:
    tree = ET.parse(path)
    rss = tree.getroot()
else:
    rss = ET.Element("rss", {"version": "2.0"})
    ch = ET.SubElement(rss, "channel")
    ET.SubElement(ch, "title").text = a.app
    ET.SubElement(ch, "description").text = f"{a.app} updates"
    tree = ET.ElementTree(rss)
feed = rss.find("channel")
title = f"{a.app} {a.tag}"
for item in feed.findall("item"):
    if item.findtext("title") == title:
        feed.remove(item)

item = ET.Element("item")
def child(tag, text):
    ET.SubElement(item, tag).text = text
child("title", title)
child("pubDate", formatdate(localtime=False))
child(q("version"), a.build)
child(q("shortVersionString"), a.tag.lstrip("v"))
if a.min_os: child(q("minimumSystemVersion"), a.min_os)
if a.notes_url: child(q("releaseNotesLink"), a.notes_url)
if a.channel: child(q("channel"), a.channel)
ET.SubElement(item, "enclosure", {"url": a.url, "type": "application/octet-stream",
                                  q("edSignature"): attr("sparkle:edSignature"), "length": attr("length")})
first = next((i for i, c in enumerate(list(feed)) if c.tag == "item"), len(feed))
feed.insert(first, item)
ET.indent(tree)
tree.write(path, encoding="utf-8", xml_declaration=True)
print(f"Added {a.tag} (build {a.build}{', ' + a.channel if a.channel else ''}) to {path}")
