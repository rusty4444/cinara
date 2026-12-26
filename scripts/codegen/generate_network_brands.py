#!/usr/bin/env python3
"""Build Cinara's network brand catalogue.

Reads the curated table below, resolves each brand to a logo file on Wikimedia
Commons (directly by file name, or through a Wikidata item's logo image, P154),
downloads a raster of it, turns it into a white-on-transparent mark, records
the file's licence, and writes:

  assets/networks/<slug>.png            white logo, transparent background
  assets/networks/CREDITS.md            source, author and licence per logo
  lib/networks/network_brand_data.dart  the catalogue the app reads

Logos are trademarks of their owners and are used only to identify each
network. Only files Commons marks as public domain or freely licensed are used.

Usage (Pillow needed):
  python3 scripts/codegen/generate_network_brands.py --cache DIR [--repo .] [--names FILE]

Afterwards run `dart format -l 120 lib/networks/network_brand_data.dart`.

--cache keeps downloads between runs. --names is an optional file of extra
server network names (one per line) to match automatically by Wikidata label.
"""
import argparse, colorsys, hashlib, io, json, pathlib, re, sys, time, urllib.parse, urllib.request

from PIL import Image

UA = "CinaraNetworkLogos/1.0 (https://github.com/rusty4444/cinara; hermes@samrusselltech.net)"
S, A, U, K, C, J, I = "streaming", "australia", "unitedStates", "unitedKingdom", "kids", "japan", "international"
CC_GROUP = {"AU": A, "US": U, "GB": K, "JP": J}
CC_PREF = ["US", "GB", "AU", "CA", "JP"]

# name(s) -> (source, group, rank, colour override)
# source: Commons file name, "Q…" Wikidata id (its first logo), "auto" (match by label), or None (name tile).
T = [
    # Streaming
    (["Netflix"], "Q907311", S, 1, None),
    (["Disney+", "Disney Plus"], "Disney+ 2024.svg", S, 2, 0xFF0B2A5B),
    (["HBO Max"], "HBO Max (2025).svg", S, 3, 0xFF4A1FB8),
    (["Max"], "Max logo.svg", S, 4, 0xFF0A2AD6),
    (["Prime Video", "Amazon Prime Video", "Amazon"], "Prime Video logo (2024).svg", S, 5, 0xFF0A6FB8),
    (["Apple TV", "Apple TV+"], "Q62446736", S, 6, 0xFF2C2C30),
    (["Paramount+"], "Paramount Plus.svg", S, 7, None),
    (["Hulu"], "Hulu logo (2018).svg", S, 8, None),
    (["Peacock"], "NBCUniversal Peacock Logo (2020–2026).svg", S, 9, 0xFF1D1D24),
    (["Stan"], "Q18643770", S, 10, None),
    (["Binge"], "Q97357888", S, 11, None),
    (["YouTube"], "YouTube Logo 2017.svg", S, 12, None),
    (["YouTube Premium"], "Q18643737", S, None, None),
    (["Paramount+ with Showtime"], "Paramount+ with Showtime logo.svg", S, None, None),
    (["CBS All Access"], "CBS All Access Logo.svg", S, None, None),
    (["discovery+"], "Q103813557", S, None, None),
    (["BritBox"], "Q30681965", S, None, None),
    (["Crave"], "Q18643693", S, None, None),
    (["Tubi"], "Q21189826", S, None, None),
    (["Crackle"], "Q5180408", S, None, None),
    (["DC Universe"], "Q52619587", S, None, None),
    (["BET+"], None, S, None, None),
    (["MGM+"], "Q5383759", S, None, None),
    (["Hayu"], "Q48815367", S, None, None),
    (["Facebook Watch"], "Q45782118", S, None, None),
    (["Yahoo! Screen"], "Q4115106", S, None, None),
    (["Twitch"], "Q98081129", S, None, None),
    (["Rooster Teeth"], "Rooster-teeth-logo-new.svg", S, None, None),
    (["Machinima"], None, S, None, None),
    (["Acorn TV"], None, S, None, None),
    (["Hallmark+"], None, S, None, None),
    (["DailyWire+"], None, S, None, None),
    (["FIFA+"], None, S, None, None),
    (["Beacon"], None, S, None, None),
    (["Alpha"], None, S, None, None),
    # Australia
    (["ABC TV", "ABC (AU)", "ABC Australia"], "Q781365", A, 1, 0xFF1F2937),
    (["ABC iview"], "Q4650276", A, 2, None),
    (["Seven Network", "Seven", "Channel 7", "7"], "Q908659", A, 3, None),
    (["Nine Network", "Nine", "Channel 9", "9"], "Q1432195", A, 4, None),
    (["10", "10 (Online)", "Network 10", "Network Ten"], "Network 10 2025.png", A, 5, 0xFF12307A),
    (["SBS"], "Q1075994", A, 6, None),
    (["Foxtel"], "Foxtel logo 2020.svg", A, 7, None),
    (["7mate"], "Q4643923", A, None, None),
    (["LifeStyle"], None, A, None, None),
    (["7plus"], None, A, None, None), (["10 Comedy"], None, A, None, None), (["Eleven"], None, A, None, None),
    (["ABC2"], None, A, None, None), (["ABC TV Plus"], None, A, None, None), (["ABC Me"], None, A, None, None),
    (["SBS On Demand"], None, A, None, None), (["showcase"], None, A, None, None),
    (["FOX Showcase"], None, A, None, None), (["Arena"], None, A, None, None),
    (["The Comedy Channel"], None, A, None, None),
    # United States
    (["HBO"], "HBO logo.svg", U, 1, 0xFF17171C),
    (["ABC", "ABC (US)"], "ABC-2021-LOGO.svg", U, 2, 0xFF1B1B20),
    (["NBC"], "Q13974", U, 3, 0xFF23395D),
    (["CBS"], "Q43380", U, 4, 0xFF0B3A82),
    (["FOX"], "Q166419", U, 5, 0xFF10243F),
    (["The CW"], "Q212252", U, 6, None),
    (["FX"], "FX International logo.svg", U, 7, 0xFF1B1B20),
    (["AMC"], "AMC logo 2019.svg", U, 8, 0xFF1B1B20),
    (["Showtime"], "Q23589", U, 9, None),
    (["STARZ"], "Q2422698", U, 10, 0xFF0E2B33),
    (["Syfy"], "SYFY.svg", U, 11, 0xFF3A1D6E),
    (["USA Network"], "USA Network logo (2016).svg", U, 12, 0xFF17335F),
    (["Comedy Central"], "Comedy Central 2018.svg", U, 13, 0xFF1B1B20),
    (["A&E"], "Q277561", U, None, None), (["Adult Swim"], "Q379052", U, None, 0xFF1B1B20),
    (["Bravo"], "Bravo 2024.svg", U, None, None), (["BET"], "Q880256", U, None, None),
    (["BBC America"], "BBC America logo 2021.svg", U, None, None),
    (["Cinemax"], "Q249892", U, None, None), (["CMT"], "Q179636", U, None, None),
    (["Discovery", "Discovery Channel"], "Q43404", U, None, None), (["E!"], "E! Logo 2012.svg", U, None, None),
    (["ESPN"], "Q217776", U, None, None), (["HGTV"], "Q3124856", U, None, None),
    (["History"], "Q1621107", U, None, None), (["IFC"], "Q1150514", U, None, None),
    (["Investigation Discovery"], "Q668203", U, None, None),
    (["Lifetime"], "Logo Lifetime 2020.svg", U, None, None), (["MTV"], "MTV-2021.svg", U, None, 0xFF1B1B20),
    (["National Geographic"], "Q157118", U, None, None), (["PBS"], "Q215616", U, None, None),
    (["Spike"], "Q249674", U, None, None), (["TBS"], "Q543534", U, None, None),
    (["TLC"], "TLC Logo.svg", U, None, None), (["TNT", "TNT (US)"], "Q688333", U, None, None),
    (["truTV"], "Q709644", U, None, None), (["Turner Classic Movies"], "Q749719", U, None, None),
    (["VH1"], "Q203078", U, None, None), (["Viceland"], "Q23022864", U, None, None),
    (["Hallmark Channel"], "Q641746", U, None, None), (["Paramount Network"], "Q47460738", U, None, None),
    (["Epix"], None, U, None, None), (["ABC Family"], None, U, None, None), (["Fox Family"], None, U, None, None),
    (["Science"], None, U, None, None), (["Syndication"], None, U, None, None), (["The 101"], None, U, None, None),
    (["Warner Bros."], None, U, None, None), (["Warner Bros. Home Entertainment Group"], None, U, None, None),
    (["Warner Home Video"], None, U, None, None),
    # United Kingdom
    (["BBC One"], "Q191472", K, 1, 0xFF1B1B20), (["BBC Two"], "Q216108", K, 2, 0xFF1B1B20),
    (["BBC Three", "BBC Three (Online)"], "Q107011665", K, 3, 0xFF1B1B20),
    (["ITV1", "ITV"], "Q674608", K, 4, 0xFF14213D), (["Channel 4"], "Q501070", K, 5, 0xFF1B1B20),
    (["5", "5 (Online)", "Channel 5"], None, K, 6, None),
    (["Sky Atlantic"], None, K, 7, None), (["Sky One"], "Q909662", K, 8, None), (["E4"], "Q1156382", K, 9, None),
    (["BBC Four"], "Q787211", K, None, 0xFF1B1B20), (["BBC Scotland"], "Q681822", K, None, None),
    (["Sky"], "SKY Basic Logo.svg", K, None, None),
    (["ITV2"], None, K, None, None), (["ITVBe"], None, K, None, None), (["ITVX"], None, K, None, None),
    (["ITV Encore"], None, K, None, None), (["Sky History"], None, K, None, None),
    (["Sky Living"], None, K, None, None), (["Sky Max"], None, K, None, None),
    (["Sky Showcase"], None, K, None, None), (["U&Alibi"], None, K, None, None),
    (["U&Drama"], None, K, None, None), (["TLC UK"], None, K, None, None),
    (["London Weekend Television"], None, K, None, None),
    # Kids
    (["Cartoon Network"], "Q708290", C, 1, 0xFF1B1B20), (["Nickelodeon"], "Q154958", C, 2, None),
    (["Disney Channel"], "Q178837", C, 3, 0xFF14307A), (["Disney XD"], "Q1858139", C, 4, None),
    (["ABC Kids"], "Q4650119", C, 5, None), (["Disney Junior", "Disney Jr."], "Q313621", C, None, None),
    (["Nick Jr."], "Q1081049", C, None, None), (["Nicktoons"], "Q18878", C, None, None),
    (["Cartoonito"], "Q16827894", C, None, None), (["PBS Kids"], "Q3245159", C, None, None),
    (["CBBC"], "Q935802", C, None, None), (["CITV"], "Q1997305", C, None, None),
    (["Treehouse TV"], "Q945825", C, None, None), (["Fox Kids"], None, C, None, None),
    (["Family Channel"], "Q2481717", C, None, None), (["The Family Channel"], None, C, None, None),
    (["Toon Disney"], None, C, None, None), (["Family Chrgd"], None, C, None, None),
    # Japan
    (["Tokyo MX"], "Q115146", J, 1, None), (["Fuji TV"], "Q744800", J, 2, None),
    (["TV Tokyo"], "Q734663", J, 3, None), (["Nippon TV"], "Q864910", J, 4, None),
    (["tv asahi"], "Q908436", J, 5, None), (["MBS"], "Q1331921", J, 6, None),
    (["AT-X"], "Q298702", J, 7, None), (["BS11"], "Q843957", J, 8, None), (["NHK G"], "Q909336", J, 9, None),
    (["ANIMAX"], "Q161405", J, None, None), (["Kansai TV"], "Ktv logo.svg", J, None, None),
    (["WOWOW Prime", "WOWOW"], "WOWOW logo.svg", J, None, None),
    (["CBC"], "Q27621346", J, None, None), (["MBC"], "Q8013907", J, None, None), (["ATV"], "Q843427", J, None, None),
    (["HTV"], "Q593799", J, None, None), (["KBC"], "Q843686", J, None, None), (["MRT"], "Q8013807", J, None, None),
    (["NST"], "Q843451", J, None, None), (["OBS"], "Q843659", J, None, None), (["RBC"], "Q4617243", J, None, None),
    (["SBC"], "Q843663", J, None, None), (["STV"], "Q843629", J, None, None), (["tbc"], "Q843723", J, None, None),
    (["TSC"], "Q328264", J, None, None), (["TVI"], "Q843430", J, None, None), (["tvk"], "Q1143787", J, None, None),
    (["FBC"], "Q843644", J, None, None), (["HOME"], "Q843332", J, None, None),
] + [([n], None, J, None, None) for n in [
    "Ehime Asahi TV", "Fukui TV", "Fukushima TV", "Gunma TV", "KRY", "KTK", "NHK BS2", "Okinawa Television Broadcasting",
    "RAB", "RCC", "RKB", "Ryu-Q Asahi Broadcasting", "SAGA TV", "Sakuranbo TV", "Shizuoka Asahi TV",
    "Television Shin Hiroshima System", "Tokai Television Broadcasting", "TV Kumamoto", "TVQ", "UMK TV Miyazaki",
    "YBC", "Anime OAV", "Sun TV"]] + [
    # International
    (["CBC Television"], "Q1022955", I, None, None), (["CTV"], "CTV logo 2018.svg", I, None, None),
    (["Citytv"], "Q1532871", I, None, None), (["Global TV", "Global"], "Q1142327", I, None, None),
    (["tvN"], "Q333424", I, None, None), (["iQiyi"], "IQIYI logo (2022).svg", I, None, None),
] + [([n], None, I, None, None) for n in [
    "Space", "The Movie Network", "Three", "RTÉ One", "HBO Asia", "HBO Europe", "CCTV-8", "GMM 25", "HOT3", "M-Net",
    "MGM Brasil", "NRK P3", "SonyLIV", "STAR World", "StarPlus", "wavve", "bilibili", "Tencent Video", "FR3",
    "ICI TOU.TV Extra", "Fox Life"]]


# Film studios whose movies sit with a brand (matched against the movie library's
# studio field, which holds a film's first production company).
MOVIE_STUDIOS = {
    "Netflix": ["Netflix", "Netflix International Pictures", "Netflix Animation", "Netflix Studios"],
    "Disney+": ["Walt Disney Pictures", "Walt Disney Animation Studios", "Walt Disney Productions",
                "Walt Disney Feature Animation", "DisneyToon Studios", "Disney Television Animation", "Pixar",
                "Marvel Studios", "Lucasfilm Ltd.", "Lucasfilm"],
    "HBO Max": ["Warner Bros. Pictures", "Warner Bros.", "Warner Animation Group", "Warner Bros. Animation",
                "Warner Bros. Feature Animation", "Warner Bros. Pictures Animation", "Warner Independent Pictures",
                "New Line Cinema", "DC Studios", "DC Films"],
    "Prime Video": ["Amazon MGM Studios", "Amazon Studios", "Metro-Goldwyn-Mayer", "MGM", "Orion Pictures"],
    "Apple TV": ["Apple Studios", "Apple Original Films", "Apple"],
    "Paramount+": ["Paramount Pictures", "Paramount", "Paramount Players", "Paramount Animation", "Paramount Vantage",
                   "Paramount Television Studios"],
    "Hulu": ["Searchlight Pictures", "Fox Searchlight Pictures", "20th Century Studios", "20th Century Fox",
             "Fox 2000 Pictures", "Hulu"],
    "Peacock": ["Universal Pictures", "Universal International Pictures", "Focus Features", "DreamWorks Animation",
                "Illumination", "Illumination Entertainment"],
    "Stan": ["Stan"],
    "HBO": ["HBO", "HBO Films", "HBO Documentary Films"],
    "BBC One": ["BBC", "BBC Film", "BBC Films", "British Broadcasting Corporation (BBC)"],
    "Channel 4": ["Film4", "Film4 Productions", "Channel 4"],
    "Comedy Central": ["Comedy Central"],
    "Nickelodeon": ["Nickelodeon Movies", "Nickelodeon"],
    "Cartoon Network": ["Cartoon Network", "Cartoon Network Studios"],
}


def norm(s):
    return re.sub(r"\s+", " ", s.strip().lower())


def get(url, binary=False):
    for i in range(5):
        try:
            data = urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA}), timeout=60).read()
            return data if binary else json.loads(data)
        except Exception as e:  # noqa: BLE001
            if "404" in str(e):
                return None
            time.sleep(4 + 4 * i)
    return None


def slug(names):
    s = re.sub(r"[^a-z0-9]+", "_", names[0].lower().replace("+", " plus ").replace("&", " and ").replace("!", "")).strip("_")
    return s or "n" + hashlib.md5(names[0].encode()).hexdigest()[:8]


def whiten(img):
    """White mark on transparent. Handles opaque backgrounds and white knock-outs."""
    img = img.convert("RGBA")
    px = img.load()
    w, h = img.size
    opaque = [(px[x, y]) for y in range(0, h, 2) for x in range(0, w, 2) if px[x, y][3] > 200]
    total = (w // 2 + w % 2) * (h // 2 + h % 2)
    out = Image.new("LA", (w, h), (255, 0))
    o = out.load()
    cover = len(opaque) / max(total, 1)
    whiteish = sum(1 for p in opaque if min(p[:3]) > 232) / max(len(opaque), 1)
    darkish = 1 - whiteish
    if cover > 0.97:
        # No transparency: take the corner colour as background.
        bg = px[1, 1][:3]
        for y in range(h):
            for x in range(w):
                r, g, b, _ = px[x, y]
                d = max(abs(r - bg[0]), abs(g - bg[1]), abs(b - bg[2]))
                o[x, y] = (255, min(255, int(d * 2.2)))
        mode = "opaque-bg"
    elif whiteish > 0.04 and darkish > 0.25:
        # Coloured shape with white detail on it: knock the white out.
        for y in range(h):
            for x in range(w):
                r, g, b, a = px[x, y]
                keep = 1 - max(0, (min(r, g, b) - 150)) / 105
                o[x, y] = (255, int(a * max(0.0, min(1.0, keep))))
        mode = "knockout"
    else:
        for y in range(h):
            for x in range(w):
                o[x, y] = (255, px[x, y][3])
        mode = "alpha"
    box = out.getchannel("A").point(lambda v: 255 if v > 12 else 0).getbbox()
    if box:
        out = out.crop(box)
    out.thumbnail((480, 240), Image.LANCZOS)
    return out, mode


def brand_colour(img):
    img = img.convert("RGBA")
    img.thumbnail((160, 160))
    sat, n = {}, 0
    for r, g, b, a in img.getdata():
        if a < 200:
            continue
        n += 1
        h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
        if s > 0.35 and 0.15 < l < 0.85:
            k = int(h * 24)
            e = sat.setdefault(k, [0, 0.0, 0.0, 0.0])
            e[0] += 1; e[1] += h; e[2] += l; e[3] += s
    if not sat or n == 0:
        return None
    k, e = max(sat.items(), key=lambda kv: kv[1][0])
    if e[0] / n < 0.18:
        return None
    h, l, s = e[1] / e[0], e[2] / e[0], e[3] / e[0]
    if 0.09 < h < 0.20:
        return None  # yellows turn to mustard once dark enough for a white logo
    l = max(0.22, min(0.34, l * 0.8))
    s = min(0.66, s)
    r, g, b = colorsys.hls_to_rgb(h, l, s)
    return 0xFF000000 | int(r * 255) << 16 | int(g * 255) << 8 | int(b * 255)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--names")
    ap.add_argument("--wikidata", help="wikidata.json from an earlier label fetch, for --names matching")
    args = ap.parse_args()
    cache = pathlib.Path(args.cache); (cache / "raw").mkdir(parents=True, exist_ok=True)
    repo = pathlib.Path(args.repo)

    wd = json.loads(pathlib.Path(args.wikidata).read_text()) if args.wikidata else {}
    table = list(T)
    assert set(MOVIE_STUDIOS) <= {names[0] for names, *_ in table}, "MOVIE_STUDIOS key is not a brand"
    seen = {norm(n) for names, *_ in table for n in names}
    assert len(seen) == sum(len(names) for names, *_ in table), "duplicate name in table"
    if args.names and wd:
        idx = {}
        for q, r in wd.items():
            for n in [r["label"]] + r["alts"]:
                idx.setdefault(norm(n), []).append(q)
        for name in [l.strip() for l in pathlib.Path(args.names).read_text().splitlines() if l.strip()]:
            if norm(name) in seen:
                continue
            seen.add(norm(name))
            c = list(dict.fromkeys(idx.get(norm(name), [])))
            if not c:
                continue  # no catalogue entry: the app lists it under More networks
            c.sort(key=lambda q: CC_PREF.index(wd[q]["cc"]) if wd[q]["cc"] in CC_PREF else 9)
            table.append(([name], c[0], CC_GROUP.get(wd[c[0]]["cc"], I), None, None))

    # Resolve Q ids to file names.
    qids = sorted({src for _, src, *_ in table if src and re.fullmatch(r"Q\d+", src)})
    qfile = {q: wd[q]["logos"][0] for q in qids if q in wd}
    missing = [q for q in qids if q not in qfile]
    for i in range(0, len(missing), 40):
        d = get("https://www.wikidata.org/w/api.php?" + urllib.parse.urlencode(
            {"action": "wbgetentities", "ids": "|".join(missing[i:i + 40]), "props": "claims", "format": "json"}))
        for q, e in (d or {}).get("entities", {}).items():
            cl = e.get("claims", {}).get("P154", [])
            if cl and cl[0]["mainsnak"].get("datavalue"):
                qfile[q] = cl[0]["mainsnak"]["datavalue"]["value"]

    entries, files = [], {}
    for names, src, group, rank, colour in table:
        f = qfile.get(src) if src and re.fullmatch(r"Q\d+", src) else src
        if f and not f.lower().endswith((".svg", ".png")):
            f = None  # jpg/gif/webp logos have baked backgrounds
        entries.append({"names": names, "file": f, "group": group, "rank": rank, "colour": colour, "slug": slug(names)})
        if f:
            files[f] = None

    # Licence metadata.
    meta_path = cache / "meta.json"
    meta = json.loads(meta_path.read_text()) if meta_path.exists() else {}
    todo = [f for f in files if f not in meta]
    for i in range(0, len(todo), 25):
        d = get("https://commons.wikimedia.org/w/api.php?" + urllib.parse.urlencode({
            "action": "query", "titles": "|".join("File:" + f for f in todo[i:i + 25]), "prop": "imageinfo",
            "iiprop": "extmetadata|url", "format": "json"}))
        pages = (d or {}).get("query", {}).get("pages", {})
        back = {n["to"]: n["from"] for n in (d or {}).get("query", {}).get("normalized", [])}
        for p in pages.values():
            title = back.get(p["title"], p["title"])[5:]
            if "imageinfo" not in p:
                meta[title] = None
                continue
            em = p["imageinfo"][0].get("extmetadata", {})
            strip = lambda s: re.sub(r"\s+", " ", re.sub(r"<[^>]+>", "", s or "")).strip()
            meta[title] = {"licence": strip(em.get("LicenseShortName", {}).get("value")),
                           "artist": strip(em.get("Artist", {}).get("value"))[:120],
                           "page": p["imageinfo"][0].get("descriptionurl"),
                           "free": em.get("NonFree", {}).get("value") != "true"}
        meta_path.write_text(json.dumps(meta))
        time.sleep(0.5)

    out_dir = repo / "assets" / "networks"
    out_dir.mkdir(parents=True, exist_ok=True)
    for old in out_dir.glob("*.png"):
        old.unlink()
    report, credits = [], []
    for e in entries:
        f = e["file"]
        e["asset"] = None
        if not f:
            continue
        m = meta.get(f) or meta.get(f.replace("_", " "))
        if not m or not m["free"] or not m["licence"]:
            report.append(f"SKIP no free licence: {e['names'][0]} <- {f} ({m})")
            continue
        raw = cache / "raw" / (hashlib.md5(f.encode()).hexdigest() + ".png")
        if not raw.exists():
            data = get("https://commons.wikimedia.org/wiki/Special:FilePath/" + urllib.parse.quote(f.replace(" ", "_")) + "?width=640", binary=True)
            if not data:
                report.append(f"SKIP download failed: {e['names'][0]} <- {f}")
                continue
            raw.write_bytes(data)
            time.sleep(0.6)
        try:
            img = Image.open(io.BytesIO(raw.read_bytes())); img.load()
        except Exception as ex:  # noqa: BLE001
            report.append(f"SKIP unreadable: {e['names'][0]} <- {f} ({ex})")
            continue
        white, mode = whiten(img)
        if white.size[0] < 40 or white.size[1] < 12:
            report.append(f"SKIP empty after whitening: {e['names'][0]} <- {f}")
            continue
        if e["colour"] is None:
            e["colour"] = brand_colour(img)
        white.save(out_dir / (e["slug"] + ".png"), optimize=True)
        e["asset"] = f"assets/networks/{e['slug']}.png"
        e["mode"] = mode
        credits.append((e["names"][0], f, m))

    (cache / "report.txt").write_text("\n".join(report) + "\n")
    (cache / "entries.json").write_text(json.dumps(entries, indent=1))

    lines = ["# Network logos", "",
             "The logos in this folder identify television networks and streaming services in the Networks screen.",
             "Each is a trademark of its owner. Cinara is not affiliated with or endorsed by any of them.",
             "Every file is a white rendering of an image from Wikimedia Commons, made by",
             "`scripts/codegen/generate_network_brands.py`. Sources and licences:", "",
             "| Network | Commons file | Licence | Author |", "|---|---|---|---|"]
    for name, f, m in sorted(credits, key=lambda c: c[0].lower()):
        esc = lambda s: (s or "").replace("|", "\\|")
        lines.append(f"| {esc(name)} | [{esc(f)}]({m['page']}) | {esc(m['licence'])} | {esc(m['artist']) or 'not stated'} |")
    (out_dir / "CREDITS.md").write_text("\n".join(lines) + "\n")

    def dart_str(s):
        return "'" + s.replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$") + "'"

    d = ["// GENERATED by scripts/codegen/generate_network_brands.py. Do not edit by hand.", "",
         "import 'network_brand.dart';", "", "const List<NetworkBrand> networkBrands = ["]
    for e in entries:
        parts = [f"names: [{', '.join(dart_str(n) for n in e['names'])}]"]
        if e["asset"]:
            parts.append(f"logoPath: {dart_str(e['asset'])}")
        if e["colour"] is not None:
            parts.append(f"color: 0x{e['colour']:08X}")
        parts.append(f"group: NetworkGroup.{e['group']}")
        if e["rank"] is not None:
            parts.append(f"rank: {e['rank']}")
        if MOVIE_STUDIOS.get(e["names"][0]):
            parts.append(f"movieStudios: [{', '.join(dart_str(n) for n in MOVIE_STUDIOS[e['names'][0]])}]")
        d.append(f"  NetworkBrand({', '.join(parts)}),")
    d.append("];")
    (repo / "lib" / "networks").mkdir(parents=True, exist_ok=True)
    (repo / "lib" / "networks" / "network_brand_data.dart").write_text("\n".join(d) + "\n")
    print(f"{len(entries)} brands, {sum(1 for e in entries if e['asset'])} with logos, {len(report)} skipped (see report.txt)")


if __name__ == "__main__":
    sys.exit(main())
