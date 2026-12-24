#!/usr/bin/env python3
"""Make the radar's airport list from OurAirports (public domain), small strips included.

usage: build_airfields.py airports.csv Resources/Data
(airports.csv from https://github.com/davidmegginson/ourairports-data)
"""
import csv, os, sys

ranks = {"large_airport": 0, "medium_airport": 1, "small_airport": 2, "seaplane_base": 2}
def clean(s): return " ".join(s.replace("\t", " ").split())

n = 0
with open(sys.argv[1], encoding="utf-8", newline="") as source, \
     open(os.path.join(sys.argv[2], "airfields.tsv"), "w", encoding="utf-8") as out:
    for r in csv.DictReader(source):
        if r["type"] not in ranks or not r["latitude_deg"] or not r["longitude_deg"]:
            continue
        code = r["iata_code"] or r["local_code"] or r["gps_code"] or r["ident"]
        out.write("\t".join([clean(code), clean(r["name"]), "%.4f" % float(r["latitude_deg"]),
                             "%.4f" % float(r["longitude_deg"]), str(ranks[r["type"]])]) + "\n")
        n += 1
print(f"{n} airfields")
