"""Deterministic builder and validator for the F3 Phase A real English subtitle corpus."""

from __future__ import annotations

import argparse
import html
import json
import re
import urllib.request
from pathlib import Path
from typing import Any

from f3_eval.common import (
    CONFIG_DIR,
    CORPUS_DIR,
    DEFAULT_RAW_CORPUS_DIR,
    SDH_RE,
    TAG_RE,
    load_json,
    normalize_for_tokens,
    sha256_bytes,
    sha256_file,
    tokenize_words,
)

_TS_RE = re.compile(
    r"(?P<sh>\d{1,2}):(?P<sm>\d{2}):(?P<ss>\d{2})[,.](?P<sms>\d{3})\s*-->\s*"
    r"(?P<eh>\d{1,2}):(?P<em>\d{2}):(?P<es>\d{2})[,.](?P<ems>\d{3})"
)
_SENT_SPLIT_RE = re.compile(r"(?<=[.!?])\s+(?=[A-Z\"'\u201c])")
_RAW_REL_PATHS: dict[str, str] = {
    "charade_1963": "drama_dialogue/charade_1963.en.srt",
    "tears_of_steel": "drama_dialogue/tears_of_steel.en.srt",
    "sintel": "drama_dialogue/sintel.en.srt",
    "nasa_hwhap_ep425": "podcast_interview/nasa_hwhap_deep_space_comms.html",
    "wikimedia_podcasting": "podcast_interview/wikimedia_podcasting.en.srt",
    "ton_roosendaal_interview": "podcast_interview/ton_roosendaal_interview.en.srt",
    "fbi_charity_scams": "podcast_interview/fbi_podcast_charity_scams.en.srt",
    "niosh_science_speaks": "podcast_interview/niosh_science_speaks.en.srt",
    "nasa_josh_cassada": "podcast_interview/nasa_josh_cassada.en.srt",
    "complexity_01": "science_talk/complexity_01_intro.en-gb.srt",
    "complexity_03": "science_talk/complexity_03_systems_thinking.en-gb.srt",
    "complexity_04": "science_talk/complexity_04_systems_theory.en-gb.srt",
    "complexity_06": "science_talk/complexity_06_network_theory.en-gb.srt",
    "complexity_07": "science_talk/complexity_07_cas.en-gb.srt",
    "complexity_08": "science_talk/complexity_08_self_org.en-gb.srt",
    "complexity_10": "science_talk/complexity_10_sociotech.en-gb.srt",
    "sem_lecture_1": "science_talk/sem_lecture_1.en.srt",
    "sem_lecture_2": "science_talk/sem_lecture_2.en.srt",
    "quantum_utility": "science_talk/quantum_utility.en.srt",
    "climate_geoengineering": "science_talk/climate_geoengineering.en.srt",
    "hubblecast_109": "science_talk/hubblecast_109.en.srt",
    "iss_astrophysics_101": "science_talk/iss_astrophysics_101.en.srt",
    "nasa_ancient_galaxy": "science_talk/nasa_ancient_galaxy.en.srt",
    "nasa_mariner4_60yr": "science_talk/nasa_mariner4_60yr.en.srt",
    "nsf_rita_colwell": "science_talk/nsf_rita_colwell.en.srt",
}


def _hms_to_ms(h: str, m: str, s: str, ms: str) -> int:
    return ((int(h) * 60 + int(m)) * 60 + int(s)) * 1000 + int(ms)


def _clean_cue_text(raw: str) -> str:
    txt = html.unescape(raw)
    txt = TAG_RE.sub(" ", txt)
    txt = SDH_RE.sub(" ", txt)
    txt = re.sub(r"[\u2669-\u266f]+\s*MUSIC\s*[\u2669-\u266f]*", " ", txt, flags=re.IGNORECASE)
    txt = re.sub(r"[\u2669-\u266f]+", " ", txt)
    txt = txt.replace("\ufeff", "")
    txt = normalize_for_tokens(txt)
    txt = re.sub(r"\s+", " ", txt).strip()
    return txt


def parse_srt_cues(raw_text: str) -> list[dict[str, Any]]:
    text = raw_text.replace("\r\n", "\n").replace("\r", "\n")
    cues: list[dict[str, Any]] = []
    for block in re.split(r"\n\s*\n", text.strip()):
        lines = [line.strip() for line in block.split("\n") if line.strip()]
        ts_idx = -1
        ts_match = None
        for i, line in enumerate(lines):
            m = _TS_RE.search(line)
            if m:
                ts_idx = i
                ts_match = m
                break
        if ts_idx < 0 or ts_match is None:
            continue
        cleaned = _clean_cue_text(" ".join(lines[ts_idx + 1 :]))
        toks = tokenize_words(cleaned)
        if not toks:
            continue
        start_ms = _hms_to_ms(ts_match.group("sh"), ts_match.group("sm"), ts_match.group("ss"), ts_match.group("sms"))
        end_ms = _hms_to_ms(ts_match.group("eh"), ts_match.group("em"), ts_match.group("es"), ts_match.group("ems"))
        cues.append(
            {
                "cue_index": len(cues) + 1,
                "start_ms": start_ms,
                "end_ms": end_ms,
                "text": cleaned,
                "token_count": len(toks),
            }
        )
    return cues


def parse_nasa_transcript_cues(raw_html: str) -> list[dict[str, Any]]:
    m = re.search(
        r"<strong>\s*Transcript\s*</strong>\s*</p>(.*?)(?:</article>|<footer|<div class=\"entry-footer|<section class=\"related)",
        raw_html,
        re.S | re.I,
    )
    if not m:
        raise ValueError("Could not locate NASA Transcript section marker.")
    cues: list[dict[str, Any]] = []
    for pm in re.finditer(r"<p[^>]*>(.*?)</p>", m.group(1), re.S | re.I):
        inner = pm.group(1).strip()
        plain = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", inner))).strip()
        if re.search(
            r"^(?:This episode was recorded|Explore more episodes|For more NASA podcasts|Last Updated|Editor:)",
            plain,
            re.I,
        ):
            break
        if re.fullmatch(r"\s*<strong>[^<]{1,60}</strong>\s*", inner, re.I):
            continue
        if not plain or plain.startswith("[") or re.fullmatch(r"\d{1,2}:\d{2}(?::\d{2})?", plain):
            continue
        cleaned = _clean_cue_text(plain)
        for sent in _SENT_SPLIT_RE.split(cleaned):
            sent = sent.strip()
            toks = tokenize_words(sent)
            if not toks:
                continue
            cues.append(
                {
                    "cue_index": len(cues) + 1,
                    "start_ms": None,
                    "end_ms": None,
                    "text": sent,
                    "token_count": len(toks),
                }
            )
    return cues


def _fetch_raw_source_bytes(src: dict[str, Any]) -> bytes:
    req = urllib.request.Request(
        src["fetch_url"],
        headers={"User-Agent": "Fresa-F3-CorpusAudit/1.0 (https://github.com/blackSnack/Fresa)"},
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        data = resp.read()
    if src.get("wikimedia_revid") is not None:
        payload = json.loads(data.decode("utf-8"))
        pages = list(payload["query"]["pages"].values())
        content = pages[0]["revisions"][0]["slots"]["main"]["*"]
        return content.encode("utf-8")
    return data


def _render_corpus_notice(cfg: dict[str, Any], per_source: dict[str, dict[str, Any]]) -> str:
    lines = [
        "# F3 Phase A Evaluation Corpus — Attribution & License Notice",
        "",
        "Evaluation-only corpus stored strictly outside `apps/` and `packages/`.",
        "NEVER bundled into the Echo Speak base app package or shipping Chinese gloss DB.",
        "",
        "Allowed licenses: " + ", ".join(cfg["allowed_licenses"]) + ".",
        "",
        "| Source ID | Genre | License | Tokens | Cues | Attribution | URL |",
        "| :--- | :--- | :--- | ---: | ---: | :--- | :--- |",
    ]
    for src in cfg["sources"]:
        st = per_source.get(src["id"], {"tokens": 0, "cues": 0})
        attr = src["attribution"].replace("|", "\\|")
        lines.append(
            f"| `{src['id']}` | `{src['genre']}` | {src['license']} | {st['tokens']} | {st['cues']} | {attr} | {src['source_url']} |"
        )
    return "\n".join(lines) + "\n"


def build_corpus(
    corpus_sources_path: Path = CONFIG_DIR / "corpus_sources.json",
    raw_dir: Path = DEFAULT_RAW_CORPUS_DIR,
    out_jsonl: Path = CORPUS_DIR / "phase_a_corpus.jsonl",
    out_notice: Path = CORPUS_DIR / "CORPUS_NOTICE.md",
    *,
    refetch: bool = False,
) -> dict[str, Any]:
    cfg = load_json(corpus_sources_path)
    records: list[dict[str, Any]] = []
    per_source: dict[str, dict[str, Any]] = {}

    for src in cfg["sources"]:
        sid = src["id"]
        raw_path = raw_dir / _RAW_REL_PATHS[sid]
        if refetch or not raw_path.exists():
            raw_bytes = _fetch_raw_source_bytes(src)
            raw_path.parent.mkdir(parents=True, exist_ok=True)
            raw_path.write_bytes(raw_bytes)
        else:
            raw_bytes = raw_path.read_bytes()

        actual_sha = sha256_bytes(raw_bytes)
        if actual_sha != src["raw_sha256"]:
            raise ValueError(
                f"Raw corpus SHA-256 mismatch for {sid}: got {actual_sha}, expected {src['raw_sha256']}"
            )

        raw_text = raw_bytes.decode("utf-8", errors="replace")
        cues = parse_srt_cues(raw_text) if src["format"] == "srt" else parse_nasa_transcript_cues(raw_text)
        src_tokens = 0
        for cue in cues:
            src_tokens += cue["token_count"]
            records.append(
                {
                    "id": f"{sid}:{cue['cue_index']:04d}",
                    "source_id": sid,
                    "genre": src["genre"],
                    "license": src["license"],
                    "cue_index": cue["cue_index"],
                    "start_ms": cue["start_ms"],
                    "end_ms": cue["end_ms"],
                    "text": cue["text"],
                    "token_count": cue["token_count"],
                }
            )
        per_source[sid] = {"tokens": src_tokens, "cues": len(cues)}

    out_jsonl.parent.mkdir(parents=True, exist_ok=True)
    with out_jsonl.open("w", encoding="utf-8", newline="\n") as f:
        for rec in records:
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")
    out_notice.write_text(_render_corpus_notice(cfg, per_source), encoding="utf-8", newline="\n")
    return verify_corpus_metrics(out_jsonl, corpus_sources_path)


def verify_corpus_metrics(
    corpus_jsonl: Path = CORPUS_DIR / "phase_a_corpus.jsonl",
    corpus_sources_path: Path = CONFIG_DIR / "corpus_sources.json",
) -> dict[str, Any]:
    cfg = load_json(corpus_sources_path)
    allowed_licenses = set(cfg["allowed_licenses"])
    required_genres = list(cfg["required_genres"])
    min_tokens = int(cfg["token_budget"]["min"])
    max_tokens = int(cfg["token_budget"]["max"])
    src_map = {s["id"]: s for s in cfg["sources"]}

    by_genre: dict[str, dict[str, int]] = {}
    by_source: dict[str, dict[str, Any]] = {}
    total_tokens = 0
    total_cues = 0
    errors: list[str] = []

    with corpus_jsonl.open(encoding="utf-8") as f:
        for line_no, line in enumerate(f, start=1):
            if not line.strip():
                continue
            row = json.loads(line)
            sid = row.get("source_id", "")
            genre = row.get("genre", "")
            lic = row.get("license", "")
            text = row.get("text", "")
            recomputed = len(tokenize_words(text))
            if sid not in src_map:
                errors.append(f"line {line_no}: unknown source_id '{sid}'")
            elif src_map[sid]["license"] != lic or src_map[sid]["genre"] != genre:
                errors.append(f"line {line_no}: metadata mismatch for '{sid}'")
            if lic not in allowed_licenses:
                errors.append(f"line {line_no}: disallowed license '{lic}'")
            if recomputed != row.get("token_count"):
                errors.append(f"line {line_no}: token_count mismatch ({row.get('token_count')} != {recomputed})")
            total_cues += 1
            total_tokens += recomputed
            g = by_genre.setdefault(genre, {"cues": 0, "tokens": 0})
            g["cues"] += 1
            g["tokens"] += recomputed
            s = by_source.setdefault(sid, {"genre": genre, "license": lic, "cues": 0, "tokens": 0})
            s["cues"] += 1
            s["tokens"] += recomputed

    if total_tokens < min_tokens or total_tokens > max_tokens:
        errors.append(f"total_tokens {total_tokens} outside required range [{min_tokens}, {max_tokens}]")
    missing_genres = [g for g in required_genres if by_genre.get(g, {}).get("tokens", 0) == 0]
    if missing_genres:
        errors.append(f"missing required genres: {missing_genres}")

    return {
        "passed": len(errors) == 0,
        "errors": errors,
        "corpus_path": corpus_jsonl.as_posix(),
        "corpus_sha256": sha256_file(corpus_jsonl),
        "corpus_bytes": corpus_jsonl.stat().st_size,
        "source_count": len(by_source),
        "total_cues": total_cues,
        "total_tokens": total_tokens,
        "token_budget": {"min": min_tokens, "max": max_tokens},
        "by_genre": dict(sorted(by_genre.items())),
        "by_source": dict(sorted(by_source.items())),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Build or verify F3 Phase A real English subtitle corpus.")
    sub = parser.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build")
    b.add_argument("--refetch", action="store_true")
    b.add_argument("--raw-dir", type=Path, default=DEFAULT_RAW_CORPUS_DIR)
    b.add_argument("--out", type=Path, default=CORPUS_DIR / "phase_a_corpus.jsonl")
    b.add_argument("--notice-out", type=Path, default=CORPUS_DIR / "CORPUS_NOTICE.md")
    v = sub.add_parser("verify")
    v.add_argument("--corpus", type=Path, default=CORPUS_DIR / "phase_a_corpus.jsonl")
    args = parser.parse_args()

    if args.cmd == "build":
        res = build_corpus(raw_dir=args.raw_dir, out_jsonl=args.out, out_notice=args.notice_out, refetch=args.refetch)
    else:
        res = verify_corpus_metrics(args.corpus)
    print(json.dumps(res, indent=2, ensure_ascii=False))
    return 0 if res["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
