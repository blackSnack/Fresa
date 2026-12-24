"""Shared deterministic hashing, normalization, and tokenization helpers."""

from __future__ import annotations

import hashlib
import json
import re
import unicodedata
from pathlib import Path
from typing import Any

TOKEN_RE = re.compile(r"[A-Za-z]+(?:'[A-Za-z]+)?")
TAG_RE = re.compile(r"<[^>]+>|\{[^}]+\}")
SDH_RE = re.compile(r"\[[^\]]*\]|\([^)]*\)")

EVAL_ROOT = Path(__file__).resolve().parents[1]
REPO_ROOT = EVAL_ROOT.parents[1]
CONFIG_DIR = EVAL_ROOT / "config"
CORPUS_DIR = EVAL_ROOT / "corpus"
DEFAULT_UPSTREAM_DIR = REPO_ROOT / "build" / "f3_eval" / "upstream"
DEFAULT_RAW_CORPUS_DIR = REPO_ROOT / "build" / "f3_eval" / "raw_corpus"


def load_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def write_jsonl(path: Path, rows: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as f:
        for row in rows:
            f.write(json.dumps(row, ensure_ascii=False) + "\n")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_str(text: str) -> str:
    return sha256_bytes(text.encode("utf-8"))


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def normalize_for_tokens(text: str) -> str:
    s = unicodedata.normalize("NFKC", text)
    s = s.replace("\u2019", "'").replace("\u2018", "'")
    s = s.replace("\u201c", '"').replace("\u201d", '"')
    return s


def tokenize_words(text: str) -> list[str]:
    return TOKEN_RE.findall(normalize_for_tokens(text))


def normalize_match_text(text: str) -> str:
    return " ".join(tok.casefold() for tok in tokenize_words(text))


def word_ngrams(normalized_text: str, n: int) -> list[str]:
    toks = normalized_text.split()
    if len(toks) < n:
        return []
    return [" ".join(toks[i : i + n]) for i in range(len(toks) - n + 1)]
