#!/usr/bin/env python3
"""
Combine multiple augmented diff files into one file. Writes the merged file to stdout.
De osmx-adiff-builder (CC0), sin cambios funcionales.

Usage: merge_adiffs.py INPUT_FILE...
"""

import sys

input_files = sys.argv[1:]

if not input_files:
    print("Error: no input files to merge", file=sys.stderr)
    exit(2)

from os import path
import xml.etree.ElementTree as ET

changeset = None
actions = []
for file in input_files:
    if path.basename(file) == "metadata.xml":
        metadata = ET.parse(file).getroot()
        changeset = metadata[0]
    else:
        adiff = ET.parse(file).getroot()
        for elem in adiff:
            if elem.tag != "action":
                continue
            actions.append(elem)

# build output file
tree = ET.ElementTree()
root = ET.Element("osm")

root.set("version", "0.6")
root.set("generator", "osmcha")
root.set("copyright", "OpenStreetMap and contributors")
root.set("attribution", "http://www.openstreetmap.org/copyright")
root.set("license", "http://opendatacommons.org/licenses/odbl/1-0/")

if changeset is not None:
    root.append(changeset)

for action in actions:
    root.append(action)

tree._setroot(root)

tree.write(sys.stdout.buffer, encoding="utf-8", xml_declaration=True)
sys.stdout.write('\n')
