#!/usr/bin/env python3
"""Turn a checkout of vradarserver/standing-data (CC0) into the app's lookup files.

usage: build_data.py path/to/standing-data Resources/Data
"""
import csv, glob, os, struct, sys

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)

def rows(folder):
    for path in sorted(glob.glob(os.path.join(src, folder, "**", "*.csv"), recursive=True)):
        with open(path, encoding="utf-8-sig", newline="") as f:
            yield from csv.DictReader(f)

routes = {}
for r in rows("routes"):
    call, codes = r["Callsign"].strip().upper(), r["AirportCodes"].strip().upper()
    if 0 < len(call) <= 8 and call.isascii() and codes.isascii() and "-" in codes and len(codes) < 256:
        routes[call] = codes

# routes.bin: "OVH1", count, then sorted 12-byte records (callsign padded with NUL,
# offset into the string area), then length-prefixed route strings. All little-endian.
strings, offsets = bytearray(), {}
for codes in sorted(set(routes.values())):
    offsets[codes] = len(strings)
    strings += bytes([len(codes)]) + codes.encode()
with open(os.path.join(out, "routes.bin"), "wb") as f:
    f.write(b"OVH1" + struct.pack("<I", len(routes)))
    for call in sorted(routes):
        f.write(call.encode().ljust(8, b"\0") + struct.pack("<I", offsets[routes[call]]))
    f.write(strings)

used = {c for codes in routes.values() for c in codes.split("-")}
def clean(s): return " ".join(s.replace("\t", " ").split())
with open(os.path.join(out, "airports.tsv"), "w", encoding="utf-8") as f:
    n = 0
    for r in rows("airports"):
        if r["Code"] in used and r["Latitude"] and r["Longitude"]:
            f.write("\t".join([r["Code"], r["IATA"], clean(r["Location"] or r["Name"]), r["Latitude"], r["Longitude"]]) + "\n"); n += 1
with open(os.path.join(out, "airlines.tsv"), "w", encoding="utf-8") as f:
    m = 0
    for r in rows("airlines"):
        if len(r["ICAO"]) == 3:
            f.write("\t".join([r["ICAO"], r["IATA"], clean(r["Name"])]) + "\n"); m += 1
print(f"{len(routes)} routes, {n} airports, {m} airlines")
