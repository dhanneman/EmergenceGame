"""Bakes the globe textures from Natural Earth (public domain) data.

Usage:
    python3 tools/bake_map.py ne_110m_land.geojson ne_110m_populated_places_simple.geojson

Reads region seeds from data/regions.json and writes:
    assets/region_map.png  R = region index (255 = ocean), G = distance from the
                           region's seed (0..255, normalized per region),
                           B = 255 on region borders and coastlines
    assets/lights.png      greyscale city lights
It also writes each region's land area back into data/regions.json.

Needs Pillow and numpy. Only re-run this if you change region seeds.
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

W, H = 2048, 1024
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def to_px(lon, lat):
    return ((lon + 180.0) / 360.0 * W, (90.0 - lat) / 180.0 * H)


def main(land_path, places_path):
    regions_path = os.path.join(ROOT, "data", "regions.json")
    regions_doc = json.load(open(regions_path))
    regions = regions_doc["regions"]

    # 1. Land mask.
    land = Image.new("L", (W, H), 0)
    draw = ImageDraw.Draw(land)
    for feat in json.load(open(land_path))["features"]:
        geom = feat["geometry"]
        polys = [geom["coordinates"]] if geom["type"] == "Polygon" else geom["coordinates"]
        for poly in polys:
            outer = [to_px(x, y) for x, y in poly[0]]
            draw.polygon(outer, fill=255)
            for hole in poly[1:]:
                draw.polygon([to_px(x, y) for x, y in hole], fill=0)
    mask = np.array(land) > 127
    # No Antarctica in play.
    lat_rows = 90.0 - (np.arange(H) + 0.5) / H * 180.0
    mask[lat_rows < -58.0, :] = False

    # 2. Unit vectors for every pixel.
    lon = (np.arange(W) + 0.5) / W * 360.0 - 180.0
    lon_r = np.radians(lon)[None, :]
    lat_r = np.radians(lat_rows)[:, None]
    px = np.stack([
        np.cos(lat_r) * np.sin(lon_r),
        np.sin(lat_r) * np.ones_like(lon_r),
        np.cos(lat_r) * np.cos(lon_r),
    ], axis=-1)

    # 3. Voronoi on the sphere, from region seeds.
    seeds = []
    for r in regions:
        la, lo = math.radians(r["lat"]), math.radians(r["lon"])
        seeds.append([math.cos(la) * math.sin(lo), math.sin(la), math.cos(la) * math.cos(lo)])
    seeds = np.array(seeds)
    dots = np.einsum("hwc,rc->hwr", px, seeds)
    owner = np.argmax(dots, axis=-1)
    ang = np.arccos(np.clip(np.max(dots, axis=-1), -1, 1))

    rid = np.full((H, W), 255, np.uint8)
    rid[mask] = owner[mask].astype(np.uint8)

    dist = np.zeros((H, W), np.uint8)
    pixel_area = np.cos(lat_r) * np.ones((1, W))
    for i, r in enumerate(regions):
        sel = rid == i
        if not sel.any():
            print("WARNING: region has no land:", r["name"])
            r["area"] = 0
            continue
        m = ang[sel].max()
        dist[sel] = np.clip(ang[sel] / m * 250.0, 0, 250).astype(np.uint8)
        r["area"] = round(float(pixel_area[sel].sum()) / 1000.0, 2)

    # 4. Borders: where the region id changes (includes coastlines).
    border = np.zeros((H, W), bool)
    for dy, dx in ((0, 1), (1, 0), (0, -1), (-1, 0)):
        border |= (np.roll(np.roll(rid, dy, 0), dx, 1) != rid)
    border &= mask
    rgb = np.stack([rid, dist, np.where(border, 255, 0).astype(np.uint8)], axis=-1)
    Image.fromarray(rgb, "RGB").save(os.path.join(ROOT, "assets", "region_map.png"))

    # 5. City lights: big glows for cities plus faint noise over land.
    lights = Image.new("L", (W, H), 0)
    ld = ImageDraw.Draw(lights)
    for feat in json.load(open(places_path))["features"]:
        p = feat["properties"]
        x, y = to_px(p["longitude"], p["latitude"])
        pop = max(p.get("pop_max") or 0, 1)
        rad = max(1.0, 1.5 + min(5.0, math.log10(pop) - 4.5))
        ld.ellipse([x - rad, y - rad, x + rad, y + rad], fill=255)
    lights = lights.filter(ImageFilter.GaussianBlur(2.5))
    rng = np.random.default_rng(7)
    noise = (rng.random((H, W)) ** 6) * 160.0
    lit = np.array(lights).astype(np.float32) * 1.6 + noise * mask
    lit = np.clip(lit * mask, 0, 255).astype(np.uint8)
    Image.fromarray(lit, "L").save(os.path.join(ROOT, "assets", "lights.png"))

    with open(regions_path, "w") as f:
        json.dump(regions_doc, f, indent=1)
    print("baked", len(regions), "regions")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
