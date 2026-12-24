"""Zero-overlap verifier proving Phase A corpus is disjoint from stage295_blind_gold."""

from __future__ import annotations

import argparse
import json
import subprocess
from pathlib import Path
from typing import Any

from f3_eval.common import CONFIG_DIR, CORPUS_DIR, load_json, normalize_match_text, sha256_str, word_ngrams

_BLIND_GOLD_SPLITS = (
    "tool/fixtures/stage295_blind_gold/development/train/cues.jsonl",
    "tool/fixtures/stage295_blind_gold/development/tune/cues.jsonl",
    "tool/fixtures/stage295_blind_gold/evaluator/heldout/cues.jsonl",
)


def _compute_exclusions_from_loader(read_text_fn: Any) -> dict[str, set[str]]:
    manifest = json.loads(read_text_fn("tool/fixtures/stage295_blind_gold/manifest.json"))
    exact_cue: set[str] = set()
    norm_cue: set[str] = set()
    ng5: set[str] = set()
    ng8: set[str] = set()
    for rel in _BLIND_GOLD_SPLITS:
        for line in read_text_fn(rel).splitlines():
            if not line.strip():
                continue
            row = json.loads(line)
            for field in ("text", "previous"):
                val = (row.get(field) or "").strip()
                if not val:
                    continue
                exact_cue.add(sha256_str(val))
                norm = normalize_match_text(val)
                if norm:
                    norm_cue.add(sha256_str(norm))
                    for g in word_ngrams(norm, 5):
                        ng5.add(sha256_str(g))
                    for g in word_ngrams(norm, 8):
                        ng8.add(sha256_str(g))
    return {
        "source_text_sha256": set(manifest["frozen"]["source_text_hashes"].values()),
        "exact_cue_sha256": exact_cue,
        "normalized_cue_sha256": norm_cue,
        "normalized_ngram5_sha256": ng5,
        "normalized_ngram8_sha256": ng8,
    }


def _check_against_sets(corpus_jsonl: Path, excl: dict[str, set[str]]) -> dict[str, Any]:
    counts = {
        "source_text_sha256": 0,
        "exact_cue_sha256": 0,
        "normalized_cue_sha256": 0,
        "normalized_ngram8_sha256": 0,
        "normalized_ngram5_sha256_diagnostic": 0,
    }
    source_texts: dict[str, list[str]] = {}
    hard_examples: list[dict[str, str]] = []
    ngram5_examples: list[dict[str, str]] = []

    with corpus_jsonl.open(encoding="utf-8") as f:
        cue_count = 0
        for line in f:
            if not line.strip():
                continue
            cue_count += 1
            row = json.loads(line)
            sid = row.get("source_id", "")
            text = (row.get("text") or "").strip()
            source_texts.setdefault(sid, []).append(text)

            exact_h = sha256_str(text)
            if exact_h in excl["exact_cue_sha256"]:
                counts["exact_cue_sha256"] += 1
                if len(hard_examples) < 10:
                    hard_examples.append({"kind": "exact_cue_sha256", "cue_id": row.get("id", ""), "sha256": exact_h})

            norm = normalize_match_text(text)
            if norm:
                norm_h = sha256_str(norm)
                if norm_h in excl["normalized_cue_sha256"]:
                    counts["normalized_cue_sha256"] += 1
                    if len(hard_examples) < 10:
                        hard_examples.append({"kind": "normalized_cue_sha256", "cue_id": row.get("id", ""), "sha256": norm_h})

                for g in word_ngrams(norm, 8):
                    gh = sha256_str(g)
                    if gh in excl["normalized_ngram8_sha256"]:
                        counts["normalized_ngram8_sha256"] += 1
                        if len(hard_examples) < 10:
                            hard_examples.append({"kind": "normalized_ngram8_sha256", "cue_id": row.get("id", ""), "sha256": gh})

                for g in word_ngrams(norm, 5):
                    gh = sha256_str(g)
                    if gh in excl["normalized_ngram5_sha256"]:
                        counts["normalized_ngram5_sha256_diagnostic"] += 1
                        if len(ngram5_examples) < 10:
                            ngram5_examples.append({"cue_id": row.get("id", ""), "ngram5": g, "sha256": gh})

    for sid, texts in source_texts.items():
        # Full-source token-stream 8-gram check catches overlaps spanning 2, 3, or more short cues
        stream_norm = normalize_match_text(" ".join(texts))
        for g in word_ngrams(stream_norm, 8):
            gh = sha256_str(g)
            if gh in excl["normalized_ngram8_sha256"]:
                counts["normalized_ngram8_sha256"] += 1
                if len(hard_examples) < 10:
                    hard_examples.append({"kind": "normalized_ngram8_stream", "source_id": sid, "sha256": gh})

        joined = "\n".join(texts)
        for candidate in (joined, normalize_match_text(joined)):
            sh = sha256_str(candidate)
            if sh in excl["source_text_sha256"]:
                counts["source_text_sha256"] += 1
                if len(hard_examples) < 10:
                    hard_examples.append({"kind": "source_text_sha256", "source_id": sid, "sha256": sh})

    hard_total = (
        counts["source_text_sha256"]
        + counts["exact_cue_sha256"]
        + counts["normalized_cue_sha256"]
        + counts["normalized_ngram8_sha256"]
    )
    return {
        "passed": hard_total == 0,
        "hard_overlap_total": hard_total,
        "cue_count_checked": cue_count,
        "source_count_checked": len(source_texts),
        "overlap_counts": counts,
        "hard_examples": hard_examples,
        "ngram5_diagnostic_examples": ngram5_examples,
    }


def _run_live_crosscheck(
    excl_sets: dict[str, set[str]],
    mode: str,
    ref_label: str,
    read_text_fn: Any,
) -> dict[str, Any]:
    live = _compute_exclusions_from_loader(read_text_fn)
    mismatches = [k for k in excl_sets if live[k] != excl_sets[k]]
    return {
        "mode": mode,
        "ref": ref_label,
        "matches_exclusion_manifest": len(mismatches) == 0,
        "mismatched_keys": mismatches,
    }


def check_disjointness(
    corpus_jsonl: Path = CORPUS_DIR / "phase_a_corpus.jsonl",
    exclusions_path: Path = CONFIG_DIR / "stage295_blind_gold_exclusions.json",
    *,
    blind_gold_git_ref: str | None = None,
    blind_gold_dir: Path | None = None,
) -> dict[str, Any]:
    excl_doc = load_json(exclusions_path)
    excl_sets = {
        "source_text_sha256": set(excl_doc["source_text_sha256"]),
        "exact_cue_sha256": set(excl_doc["exact_cue_sha256"]),
        "normalized_cue_sha256": set(excl_doc["normalized_cue_sha256"]),
        "normalized_ngram5_sha256": set(excl_doc["normalized_ngram5_sha256"]),
        "normalized_ngram8_sha256": set(excl_doc["normalized_ngram8_sha256"]),
    }
    res = _check_against_sets(corpus_jsonl, excl_sets)
    res["exclusions_source"] = excl_doc.get("derived_from", {})
    res["live_crosscheck"] = None

    if blind_gold_git_ref is not None:
        crosscheck = _run_live_crosscheck(
            excl_sets,
            "git_ref",
            blind_gold_git_ref,
            lambda rel: subprocess.check_output(["git", "show", f"{blind_gold_git_ref}:{rel}"], text=True, encoding="utf-8"),
        )
        res["live_crosscheck"] = crosscheck
        if not crosscheck["matches_exclusion_manifest"]:
            res["passed"] = False
    elif blind_gold_dir is not None:
        crosscheck = _run_live_crosscheck(
            excl_sets,
            "directory",
            blind_gold_dir.as_posix(),
            lambda rel: (blind_gold_dir / rel.replace("tool/fixtures/stage295_blind_gold/", "")).read_text(encoding="utf-8"),
        )
        res["live_crosscheck"] = crosscheck
        if not crosscheck["matches_exclusion_manifest"]:
            res["passed"] = False

    return res


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify zero overlap between Phase A corpus and stage295_blind_gold.")
    parser.add_argument("--corpus", type=Path, default=CORPUS_DIR / "phase_a_corpus.jsonl")
    parser.add_argument("--exclusions", type=Path, default=CONFIG_DIR / "stage295_blind_gold_exclusions.json")
    parser.add_argument("--blind-gold-git-ref", type=str, default=None)
    parser.add_argument("--blind-gold-dir", type=Path, default=None)
    args = parser.parse_args()

    res = check_disjointness(
        args.corpus,
        args.exclusions,
        blind_gold_git_ref=args.blind_gold_git_ref,
        blind_gold_dir=args.blind_gold_dir,
    )
    print(json.dumps(res, indent=2, ensure_ascii=False))
    return 0 if res["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
