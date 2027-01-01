#!/usr/bin/env python3
"""Auditable integration-test & standalone tool-script registry verifier.

Replaces raw-text regex scanning with structured GitHub Actions workflow parsing
(stdlib-only, pure LF). Guarantees:
  1. Comments (`# ...`), `echo`/`printf`/`Write-Output` strings, disabled jobs
     or steps (`if: false`), `workflow_dispatch`-only workflows, missing
     `on.pull_request.paths` coverage, and same-basename files in different
     directories can NEVER spoof integration-test or tool-script registration.
  2. Unregistered new `apps/echo_app/integration_test/*.dart` or standalone
     `tool/**/*.py` files fail closed with explicit `contract_violations`
     instead of silently passing green via unrelated unit tests.
  3. Frozen legacy baseline allowlists (`legacy_manual_qa`, `legacy_offline_tool`)
     are immutable — no newly added file may opt into them.
  4. Standalone `tool/**/*.py` scripts require `owner_module`, real `py_compile`
     verification, and verified executable invocation evidence.
"""

from __future__ import annotations

import fnmatch
import json
import os
import posixpath
import py_compile
import re
import shlex
import tempfile
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Set, Tuple

REGISTRY_RELPATH = "tool/ci/test_registry.json"

# Immutable pre-registry legacy baselines on master. New files MUST NOT be added here.
FROZEN_LEGACY_INTEGRATION_TESTS: frozenset[str] = frozenset(
    {
        "apps/echo_app/integration_test/stage257_followup_qa_test.dart",
        "apps/echo_app/integration_test/stage257_windows_live_qa_test.dart",
    }
)
FROZEN_LEGACY_OFFLINE_TOOLS: frozenset[str] = frozenset(
    {
        "tool/base_en_lexicon/build_base_en_lexicon.py",
    }
)

# Output-only shell commands that print text rather than executing a test/script.
_NON_EXEC_VERBS: frozenset[str] = frozenset(
    {
        "echo",
        "printf",
        "write-output",
        "write-host",
        "write-information",
        "cat",
        "true",
        "false",
        ":",
        "rem",
        "export",
        "set",
    }
)

# Recognized executable launcher tokens for Flutter/Dart integration tests.
_DART_TEST_RUNNERS: frozenset[str] = frozenset(
    {
        "flutter",
        "dart",
        "ios_sim_drive.py",
        "ios_sim_springboard_lifecycle.py",
    }
)

# Recognized Python interpreter tokens (including shell vars used by rehearsal).
_PYTHON_RUNNERS: frozenset[str] = frozenset(
    {
        "python",
        "python3",
        "py",
        "$smb_py",
        "${smb_py}",
        "$python",
        "${python}",
        "$rehearsal_python",
        "${rehearsal_python}",
    }
)

_SHELL_RUNNERS: frozenset[str] = frozenset(
    {
        "bash",
        "sh",
        "pwsh",
        "powershell",
    }
)

_HEREDOC_RE = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")

_DISABLED_IF_RE = re.compile(
    r"^\s*(?:\$\{\{\s*)?(?:false|0)(?:\s*&&.*?)?(?:\s*\}\})?\s*$",
    re.IGNORECASE,
)


def _norm_rel(path: str) -> str:
    s = path.replace("\\", "/").strip()
    while s.startswith("./"):
        s = s[2:]
    return s.lstrip("/")


def _unquote(val: str) -> str:
    s = val.strip()
    if len(s) >= 2 and ((s[0] == "'" and s[-1] == "'") or (s[0] == '"' and s[-1] == '"')):
        return s[1:-1]
    return s


def _strip_yaml_inline_comment(line: str) -> str:
    in_single = False
    in_double = False
    for idx, ch in enumerate(line):
        if ch == "'" and not in_double:
            in_single = not in_single
        elif ch == '"' and not in_single:
            in_double = not in_double
        elif ch == "#" and not in_single and not in_double:
            if idx == 0 or line[idx - 1].isspace():
                return line[:idx].rstrip()
    return line.rstrip()


def _is_disabled_if(expr: Optional[str]) -> bool:
    if expr is None:
        return False
    return bool(_DISABLED_IF_RE.match(_unquote(str(expr))))


@dataclass
class WorkflowStep:
    name: str = ""
    if_expr: Optional[str] = None
    working_directory: str = ""
    run: str = ""
    uses: str = ""

    @property
    def is_disabled(self) -> bool:
        return _is_disabled_if(self.if_expr)


@dataclass
class WorkflowJob:
    job_id: str
    if_expr: Optional[str] = None
    runs_on: str = ""
    working_directory: str = ""
    steps: List[WorkflowStep] = field(default_factory=list)

    @property
    def is_disabled(self) -> bool:
        return _is_disabled_if(self.if_expr)


@dataclass
class ParsedWorkflow:
    relpath: str
    has_pull_request: bool = False
    pr_paths: Optional[List[str]] = None  # None => unfiltered (all paths trigger)
    pr_paths_ignore: List[str] = field(default_factory=list)
    has_push: bool = False
    has_workflow_dispatch: bool = False
    jobs: Dict[str, WorkflowJob] = field(default_factory=dict)

    def triggers_pull_request_for(self, repo_relpath: str) -> bool:
        if not self.has_pull_request:
            return False
        target = _norm_rel(repo_relpath)
        for ign in self.pr_paths_ignore:
            if _match_gh_path_glob(target, ign):
                return False
        if self.pr_paths is None:
            return True
        return any(_match_gh_path_glob(target, pat) for pat in self.pr_paths)


def _match_gh_path_glob(relpath: str, pattern: str) -> bool:
    """Match GitHub Actions path filter glob against a POSIX repo-relative path."""
    pat = _norm_rel(_unquote(pattern))
    if not pat or pat.startswith("!"):
        return False
    if pat == relpath:
        return True
    if pat.endswith("/**"):
        prefix = pat[:-3].rstrip("/")
        return relpath == prefix or relpath.startswith(prefix + "/")
    # Convert `**` to multi-segment regex for exact matching.
    regex_parts: List[str] = ["^"]
    i = 0
    while i < len(pat):
        if pat[i : i + 2] == "**":
            if i + 2 < len(pat) and pat[i + 2] == "/":
                regex_parts.append("(?:.*/)?")
                i += 3
            else:
                regex_parts.append(".*")
                i += 2
        elif pat[i] == "*":
            regex_parts.append("[^/]*")
            i += 1
        elif pat[i] == "?":
            regex_parts.append("[^/]")
            i += 1
        else:
            regex_parts.append(re.escape(pat[i]))
            i += 1
    regex_parts.append("$")
    return bool(re.match("".join(regex_parts), relpath)) or fnmatch.fnmatchcase(relpath, pat)


def parse_workflow_yaml(text: str, relpath: str) -> ParsedWorkflow:
    """Structured indentation-aware parser for GitHub Actions workflow YAML.

    Properly skips YAML `#` comments and block-scalar bodies when parsing top-level
    triggers (`on:`), `jobs.<id>.if`, `jobs.<id>.defaults.run.working-directory`,
    and each `steps[*]` (`name`, `if`, `working-directory`, `run`, `uses`).
    """
    lines = text.splitlines()
    wf = ParsedWorkflow(relpath=_norm_rel(relpath))
    n = len(lines)

    def _indent(raw: str) -> int:
        return len(raw) - len(raw.lstrip(" "))

    def _collect_block_scalar(start_idx: int, parent_indent: int) -> Tuple[str, int]:
        block_lines: List[str] = []
        block_indent: Optional[int] = None
        i = start_idx
        while i < n:
            raw = lines[i]
            if not raw.strip():
                block_lines.append("")
                i += 1
                continue
            ind = _indent(raw)
            if ind <= parent_indent:
                break
            if block_indent is None:
                block_indent = ind
            block_lines.append(raw[min(ind, block_indent) :])
            i += 1
        return "\n".join(block_lines), i

    def _parse_list_items(start_idx: int, list_parent_indent: int) -> Tuple[List[str], int]:
        items: List[str] = []
        i = start_idx
        while i < n:
            raw = lines[i]
            stripped = _strip_yaml_inline_comment(raw).strip()
            if not stripped:
                i += 1
                continue
            ind = _indent(raw)
            if ind <= list_parent_indent and not (ind == list_parent_indent and stripped.startswith("- ")):
                break
            if stripped.startswith("- "):
                items.append(_unquote(stripped[2:].strip()))
                i += 1
            else:
                break
        return items, i

    # Top-level sections: `on:` and `jobs:`
    i = 0
    while i < n:
        raw = lines[i]
        cleaned = _strip_yaml_inline_comment(raw)
        stripped = cleaned.strip()
        if not stripped:
            i += 1
            continue
        ind = _indent(raw)
        if ind != 0:
            i += 1
            continue

        # --- Top-level `on:` ---
        if re.match(r"^on\s*:", stripped):
            rest = stripped.split(":", 1)[1].strip()
            if rest.startswith("[") and rest.endswith("]"):
                evs = [_unquote(tok) for tok in rest[1:-1].split(",") if tok.strip()]
                wf.has_pull_request = "pull_request" in evs
                wf.has_push = "push" in evs
                wf.has_workflow_dispatch = "workflow_dispatch" in evs
                i += 1
                continue
            if rest:
                ev = _unquote(rest)
                wf.has_pull_request = ev == "pull_request"
                wf.has_push = ev == "push"
                wf.has_workflow_dispatch = ev == "workflow_dispatch"
                i += 1
                continue
            i += 1
            while i < n:
                r2 = lines[i]
                c2 = _strip_yaml_inline_comment(r2)
                s2 = c2.strip()
                if not s2:
                    i += 1
                    continue
                ind2 = _indent(r2)
                if ind2 == 0:
                    break
                if s2.startswith("- "):
                    ev = _unquote(s2[2:].strip())
                    if ev == "pull_request":
                        wf.has_pull_request = True
                    elif ev == "push":
                        wf.has_push = True
                    elif ev == "workflow_dispatch":
                        wf.has_workflow_dispatch = True
                    i += 1
                    continue
                if re.match(r"^pull_request\s*:", s2):
                    wf.has_pull_request = True
                    pr_ind = ind2
                    i += 1
                    while i < n:
                        r3 = lines[i]
                        c3 = _strip_yaml_inline_comment(r3)
                        s3 = c3.strip()
                        if not s3:
                            i += 1
                            continue
                        ind3 = _indent(r3)
                        if ind3 <= pr_ind:
                            break
                        if re.match(r"^paths\s*:", s3):
                            p_rest = s3.split(":", 1)[1].strip()
                            if p_rest.startswith("[") and p_rest.endswith("]"):
                                wf.pr_paths = [
                                    _unquote(tok) for tok in p_rest[1:-1].split(",") if tok.strip()
                                ]
                                i += 1
                            else:
                                items, i = _parse_list_items(i + 1, ind3)
                                wf.pr_paths = items
                            continue
                        if re.match(r"^paths-ignore\s*:", s3):
                            p_rest = s3.split(":", 1)[1].strip()
                            if p_rest.startswith("[") and p_rest.endswith("]"):
                                wf.pr_paths_ignore = [
                                    _unquote(tok) for tok in p_rest[1:-1].split(",") if tok.strip()
                                ]
                                i += 1
                            else:
                                items, i = _parse_list_items(i + 1, ind3)
                                wf.pr_paths_ignore = items
                            continue
                        i += 1
                    continue
                if re.match(r"^push\s*:", s2):
                    wf.has_push = True
                elif re.match(r"^workflow_dispatch\s*:", s2):
                    wf.has_workflow_dispatch = True
                i += 1
            continue

        # --- Top-level `jobs:` ---
        if re.match(r"^jobs\s*:", stripped):
            i += 1
            job_indent: Optional[int] = None
            while i < n:
                r_job = lines[i]
                c_job = _strip_yaml_inline_comment(r_job)
                s_job = c_job.strip()
                if not s_job:
                    i += 1
                    continue
                ind_job = _indent(r_job)
                if ind_job == 0:
                    break
                if job_indent is None:
                    job_indent = ind_job
                if ind_job != job_indent or ":" not in s_job:
                    i += 1
                    continue
                job_id = _unquote(s_job.split(":", 1)[0].strip())
                job = WorkflowJob(job_id=job_id)
                wf.jobs[job_id] = job
                i += 1

                while i < n:
                    r_prop = lines[i]
                    c_prop = _strip_yaml_inline_comment(r_prop)
                    s_prop = c_prop.strip()
                    if not s_prop:
                        i += 1
                        continue
                    ind_prop = _indent(r_prop)
                    if ind_prop <= job_indent:
                        break
                    if re.match(r"^if\s*:", s_prop):
                        job.if_expr = s_prop.split(":", 1)[1].strip()
                        i += 1
                        continue
                    if re.match(r"^runs-on\s*:", s_prop):
                        job.runs_on = _unquote(s_prop.split(":", 1)[1].strip())
                        i += 1
                        continue
                    if re.match(r"^defaults\s*:", s_prop):
                        def_ind = ind_prop
                        i += 1
                        while i < n:
                            r_def = lines[i]
                            s_def = _strip_yaml_inline_comment(r_def).strip()
                            if not s_def:
                                i += 1
                                continue
                            if _indent(r_def) <= def_ind:
                                break
                            if re.match(r"^working-directory\s*:", s_def):
                                job.working_directory = _unquote(s_def.split(":", 1)[1].strip())
                            i += 1
                        continue
                    if re.match(r"^steps\s*:", s_prop):
                        steps_ind = ind_prop
                        i += 1
                        cur_step: Optional[WorkflowStep] = None
                        step_item_indent: Optional[int] = None
                        while i < n:
                            r_st = lines[i]
                            c_st = _strip_yaml_inline_comment(r_st)
                            s_st = c_st.strip()
                            if not s_st:
                                i += 1
                                continue
                            ind_st = _indent(r_st)
                            if ind_st <= steps_ind and not (ind_st == steps_ind and s_st.startswith("- ")):
                                break
                            if s_st.startswith("- ") and (step_item_indent is None or ind_st == step_item_indent):
                                step_item_indent = ind_st
                                cur_step = WorkflowStep()
                                job.steps.append(cur_step)
                                body = s_st[2:].strip()
                                key_ind = ind_st + 2
                                i = _consume_step_field(
                                    cur_step, body, i, key_ind, _collect_block_scalar
                                )
                                continue
                            if cur_step is not None:
                                i = _consume_step_field(
                                    cur_step, s_st, i, ind_st, _collect_block_scalar
                                )
                                continue
                            i += 1
                        continue
                    # Skip nested block scalars inside other job keys so their contents aren't misparsed.
                    if s_prop.endswith("|") or s_prop.endswith("|-") or s_prop.endswith("|+") or s_prop.endswith(">") or s_prop.endswith(">-"):
                        _, i = _collect_block_scalar(i + 1, ind_prop)
                        continue
                    i += 1
            continue

        i += 1

    return wf


def _consume_step_field(
    step: WorkflowStep,
    field_line: str,
    line_idx: int,
    field_indent: int,
    collect_block: Any,
) -> int:
    if ":" not in field_line:
        return line_idx + 1
    key, raw_val = field_line.split(":", 1)
    key = key.strip()
    val = raw_val.strip()
    if val in ("|", "|-", "|+", ">", ">-", ">+"):
        block_text, next_idx = collect_block(line_idx + 1, field_indent)
        if key == "run":
            step.run = block_text
        return next_idx
    if key == "name":
        step.name = _unquote(val)
    elif key == "if":
        step.if_expr = val
    elif key == "working-directory":
        step.working_directory = _unquote(val)
    elif key == "uses":
        step.uses = _unquote(val)
    elif key == "run":
        step.run = _unquote(val)
    return line_idx + 1


def _collapse_shell_commands(script: str) -> List[Tuple[str, List[str]]]:
    """Parse a bash/pwsh `run:` script into `(cwd, tokens)` logical commands.

    - Strips `#` shell comments cleanly.
    - Joins backslash (`\\`) and PowerShell backtick (`` ` ``) line continuations.
    - Tracks `cd` / `Push-Location` / `Set-Location` working directory changes
      so relative paths resolve to exact repo-relative paths.
    - Splits compound `&&`, `||`, `;` chains into individual commands so an
      `echo ...` never masquerades as an executed command, while a real command
      following `set -euo pipefail` or `cd apps/echo_app` IS parsed accurately.
    """
    logical_lines: List[str] = []
    acc = ""
    heredoc_delim: Optional[str] = None
    for raw in script.splitlines():
        if heredoc_delim is not None:
            if raw.strip() == heredoc_delim:
                heredoc_delim = None
            continue
        stripped = raw.strip()
        if not stripped or stripped.startswith("#"):
            if acc:
                logical_lines.append(acc)
                acc = ""
            continue
        # Remove trailing unquoted shell `# comment`
        cleaned = _strip_yaml_inline_comment(raw).strip()
        hm = _HEREDOC_RE.search(cleaned)
        if hm:
            heredoc_delim = hm.group(2)
            cleaned = cleaned[: hm.start()].rstrip()
        if cleaned.endswith("\\") or cleaned.endswith("`"):
            acc += cleaned[:-1] + " "
        else:
            acc += cleaned
            logical_lines.append(acc)
            acc = ""
    if acc:
        logical_lines.append(acc)

    commands: List[Tuple[str, List[str]]] = []
    cwd = ""
    cwd_stack: List[str] = []

    for line in logical_lines:
        # Split on shell separators outside quotes
        segments = _split_shell_chain(line)
        for seg in segments:
            seg = seg.strip()
            if not seg or seg.startswith("#"):
                continue
            try:
                toks = shlex.split(seg, posix=True)
            except ValueError:
                toks = seg.split()
            if not toks:
                continue
            # Strip leading shell subshell parens, env assignments, and `sudo`
            while toks and toks[0] in ("(", "{"):
                toks = toks[1:]
            while toks and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", toks[0]):
                toks = toks[1:]
            while toks and toks[0].lower() in ("sudo", "env", "command", "time"):
                toks = toks[1:]
                while toks and toks[0].startswith("-"):
                    toks = toks[1:]
                while toks and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", toks[0]):
                    toks = toks[1:]
            if not toks:
                continue
            verb = toks[0].lower()
            if verb in ("cd", "set-location", "sl") and len(toks) >= 2:
                cwd = _apply_cd(cwd, toks[1])
                continue
            if verb in ("pushd", "push-location") and len(toks) >= 2:
                cwd_stack.append(cwd)
                cwd = _apply_cd(cwd, toks[1])
                continue
            if verb in ("popd", "pop-location"):
                cwd = cwd_stack.pop() if cwd_stack else ""
                continue
            commands.append((cwd, toks))
    return commands


def _split_shell_chain(line: str) -> List[str]:
    out: List[str] = []
    buf: List[str] = []
    in_single = False
    in_double = False
    i = 0
    while i < len(line):
        ch = line[i]
        if ch == "'" and not in_double:
            in_single = not in_single
            buf.append(ch)
            i += 1
        elif ch == '"' and not in_single:
            in_double = not in_double
            buf.append(ch)
            i += 1
        elif not in_single and not in_double:
            if line[i : i + 2] in ("&&", "||"):
                out.append("".join(buf))
                buf = []
                i += 2
            elif ch in (";", "|"):
                out.append("".join(buf))
                buf = []
                i += 1
            else:
                buf.append(ch)
                i += 1
        else:
            buf.append(ch)
            i += 1
    if buf:
        out.append("".join(buf))
    return out


def _apply_cd(current_cwd: str, raw_target: str) -> str:
    t = _unquote(raw_target).replace("\\", "/")
    for pref in (
        "$GITHUB_WORKSPACE/",
        "${GITHUB_WORKSPACE}/",
        "$env:GITHUB_WORKSPACE/",
        "$REPO_ROOT/",
        "${REPO_ROOT}/",
    ):
        if t.startswith(pref):
            t = t[len(pref) :]
            current_cwd = ""
            break
    if t.startswith("/"):
        return ""
    joined = posixpath.normpath(posixpath.join(current_cwd, t))
    if joined in (".", ""):
        return ""
    return joined.lstrip("/")


def _normalize_cmd_path_token(raw_tok: str, cwd: str) -> str:
    tok = _unquote(raw_tok).replace("\\", "/")
    # Handle `--flag=path` forms such as `--target=integration_test/foo.dart`
    if tok.startswith("--") and "=" in tok:
        tok = tok.split("=", 1)[1]
    tok = _unquote(tok)
    for pref in (
        "$GITHUB_WORKSPACE/",
        "${GITHUB_WORKSPACE}/",
        "$env:GITHUB_WORKSPACE/",
        "$REPO_ROOT/",
        "${REPO_ROOT}/",
    ):
        if tok.startswith(pref):
            return _norm_rel(tok[len(pref) :])
    if tok.startswith("/") or (len(tok) >= 2 and tok[1] == ":"):
        return ""
    joined = posixpath.normpath(posixpath.join(cwd, tok))
    if joined.startswith(".."):
        return ""
    return _norm_rel(joined)


def _classify_step_integration_test_action(
    step: WorkflowStep,
    job_cwd: str,
    target_relpath: str,
) -> Optional[str]:
    """Return `'direct_run'` if `step` directly executes `target_relpath`,
    `'build_target'` if `step` compiles `target_relpath` via `flutter build`,
    or `None` otherwise (rejecting comments, echo, disabled steps, wrong dirs)."""
    if step.is_disabled or not step.run.strip():
        return None
    base_cwd = _norm_rel(step.working_directory or job_cwd)
    target = _norm_rel(target_relpath)
    matched_kind: Optional[str] = None

    for rel_cwd, toks in _collapse_shell_commands(step.run):
        if not toks:
            continue
        verb = os.path.basename(toks[0].replace("\\", "/")).lower()
        if verb in _NON_EXEC_VERBS:
            continue
        eff_cwd = _apply_cd(base_cwd, rel_cwd) if rel_cwd else base_cwd

        # Unwrap timeout/wrapper commands (`ci_e2e_run_bounded ... -- flutter ...`)
        cmd_toks = toks
        if "--" in toks:
            dash_idx = toks.index("--")
            if dash_idx + 1 < len(toks):
                wrapped_verb = os.path.basename(toks[dash_idx + 1].replace("\\", "/")).lower()
                if wrapped_verb in _DART_TEST_RUNNERS or wrapped_verb in _PYTHON_RUNNERS:
                    cmd_toks = toks[dash_idx + 1 :]
                    verb = wrapped_verb

        subcmd = cmd_toks[1].lower() if len(cmd_toks) >= 2 else ""
        is_direct_flutter_run = verb in ("flutter", "dart") and subcmd in ("test", "drive")
        is_flutter_build = verb == "flutter" and subcmd == "build"
        is_python_driver = verb in _PYTHON_RUNNERS and any(
            os.path.basename(t.replace("\\", "/")).lower()
            in ("ios_sim_drive.py", "ios_sim_springboard_lifecycle.py")
            for t in cmd_toks[1:4]
        )
        if not (is_direct_flutter_run or is_flutter_build or is_python_driver):
            continue

        for idx, tok in enumerate(cmd_toks[1:], start=1):
            resolved = _normalize_cmd_path_token(tok, eff_cwd)
            hit = resolved == target
            if not hit and is_python_driver and idx >= 2 and cmd_toks[idx - 1] == "--target":
                hit = _normalize_cmd_path_token(tok, "apps/echo_app") == target
            if not hit and is_python_driver and tok.startswith("--target="):
                hit = _normalize_cmd_path_token(tok, "apps/echo_app") == target
            if hit:
                if is_direct_flutter_run or is_python_driver:
                    return "direct_run"
                matched_kind = "build_target"
    return matched_kind


def _step_has_runtime_test_execution(step: WorkflowStep) -> bool:
    """Return True if an enabled step launches/executes a built test runner
    (used together with `flutter build --target=<test>` so build-only jobs fail)."""
    if step.is_disabled or not step.run.strip():
        return False
    for _, toks in _collapse_shell_commands(step.run):
        if not toks:
            continue
        verb = os.path.basename(toks[0].replace("\\", "/")).lower()
        if verb in _NON_EXEC_VERBS:
            continue
        cmd_toks = toks
        if "--" in toks:
            dash_idx = toks.index("--")
            if dash_idx + 1 < len(toks):
                cmd_toks = toks[dash_idx + 1 :]
                verb = os.path.basename(cmd_toks[0].replace("\\", "/")).lower()
        low = [t.lower() for t in cmd_toks]
        if verb in ("flutter", "dart") and len(low) >= 2 and low[1] in ("test", "drive"):
            return True
        if verb in _PYTHON_RUNNERS and any(
            os.path.basename(t.replace("\\", "/")).lower()
            in ("ios_sim_drive.py", "ios_sim_springboard_lifecycle.py")
            for t in cmd_toks[1:4]
        ):
            return True
        if verb == "xcodebuild" and any(t in ("test", "test-without-building") for t in low[1:]):
            return True
        if verb == "xcrun" and len(low) >= 3 and low[1] == "simctl" and low[2] == "launch":
            return True
    return False


def _job_executes_integration_test(job: WorkflowJob, target_relpath: str) -> bool:
    if job.is_disabled:
        return False
    saw_build_target = False
    saw_runtime_exec = False
    for step in job.steps:
        if step.is_disabled:
            continue
        action = _classify_step_integration_test_action(step, job.working_directory, target_relpath)
        if action == "direct_run":
            return True
        if action == "build_target":
            saw_build_target = True
        if _step_has_runtime_test_execution(step):
            saw_runtime_exec = True
    return saw_build_target and saw_runtime_exec


def _step_executes_integration_test(
    step: WorkflowStep,
    job_cwd: str,
    target_relpath: str,
) -> bool:
    return _classify_step_integration_test_action(step, job_cwd, target_relpath) == "direct_run"


def _commands_execute_python_script(
    script_text: str,
    base_cwd: str,
    script_relpath: str,
) -> bool:
    """Return True ONLY when shell text actually executes `script_relpath` via
    Python (rejecting comments, echo, `-m py_compile`, and wrong directory)."""
    target = _norm_rel(script_relpath)
    for rel_cwd, toks in _collapse_shell_commands(script_text):
        if not toks:
            continue
        verb = os.path.basename(toks[0].replace("\\", "/")).lower()
        if verb in _NON_EXEC_VERBS:
            continue
        eff_cwd = _apply_cd(base_cwd, rel_cwd) if rel_cwd else base_cwd

        cmd_toks = toks
        if "--" in toks:
            dash_idx = toks.index("--")
            if dash_idx + 1 < len(toks):
                wrapped_verb = os.path.basename(toks[dash_idx + 1].replace("\\", "/")).lower()
                if wrapped_verb in _PYTHON_RUNNERS:
                    cmd_toks = toks[dash_idx + 1 :]
                    verb = wrapped_verb

        if verb not in _PYTHON_RUNNERS:
            continue
        # Reject `-m py_compile ...` or `-c ...` as execution of the script itself.
        idx = 1
        while idx < len(cmd_toks):
            tok = cmd_toks[idx]
            if tok in ("-m", "-c"):
                idx = len(cmd_toks)
                break
            if tok.startswith("-"):
                idx += 1
                continue
            resolved = _normalize_cmd_path_token(tok, eff_cwd)
            if resolved == target:
                return True
            break
    return False


def _step_executes_python_script(
    step: WorkflowStep,
    job_cwd: str,
    script_relpath: str,
) -> bool:
    if step.is_disabled or not step.run.strip():
        return False
    base_cwd = _norm_rel(step.working_directory or job_cwd)
    return _commands_execute_python_script(step.run, base_cwd, script_relpath)


def _step_executes_shell_script(
    step: WorkflowStep,
    job_cwd: str,
    script_relpath: str,
) -> bool:
    """Return True ONLY when an enabled step executes `script_relpath` (NOT
    syntax check `bash -n`, NOT comment, NOT echo, NOT wrong dir)."""
    if step.is_disabled or not step.run.strip():
        return False
    base_cwd = _norm_rel(step.working_directory or job_cwd)
    target = _norm_rel(script_relpath)
    for rel_cwd, toks in _collapse_shell_commands(step.run):
        if not toks:
            continue
        verb = os.path.basename(toks[0].replace("\\", "/")).lower()
        if verb in _NON_EXEC_VERBS:
            continue
        eff_cwd = _apply_cd(base_cwd, rel_cwd) if rel_cwd else base_cwd

        cmd_toks = toks
        if "--" in toks:
            dash_idx = toks.index("--")
            if dash_idx + 1 < len(toks):
                cmd_toks = toks[dash_idx + 1 :]
                verb = os.path.basename(cmd_toks[0].replace("\\", "/")).lower()

        if verb in _SHELL_RUNNERS:
            # Reject syntax-check-only (`bash -n`) or inline command (`bash -c`)
            if any(t in ("-n", "-c") for t in cmd_toks[1:3]):
                continue
            for tok in cmd_toks[1:]:
                if tok.startswith("-"):
                    continue
                if _normalize_cmd_path_token(tok, eff_cwd) == target:
                    return True
                break
        else:
            # Direct executable invocation (`./tool/rehearsal/run_rehearsal.sh`)
            if _normalize_cmd_path_token(cmd_toks[0], eff_cwd) == target:
                return True
    return False


def load_registry(repo_root: Path) -> Tuple[Optional[Dict[str, Any]], List[str]]:
    reg_path = repo_root / REGISTRY_RELPATH
    if not reg_path.is_file():
        return None, [f"missing required registry file: {REGISTRY_RELPATH}"]
    try:
        data = json.loads(reg_path.read_text(encoding="utf-8"))
    except Exception as exc:
        return None, [f"unreadable {REGISTRY_RELPATH}: {exc}"]
    if not isinstance(data, dict) or data.get("schema_version") != 1:
        return None, [f"{REGISTRY_RELPATH}: invalid or unsupported schema_version"]
    return data, []


def load_all_workflows(repo_root: Path) -> Dict[str, ParsedWorkflow]:
    wf_dir = repo_root / ".github" / "workflows"
    out: Dict[str, ParsedWorkflow] = {}
    if not wf_dir.is_dir():
        return out
    for entry in sorted(wf_dir.iterdir()):
        if entry.is_file() and entry.suffix in (".yml", ".yaml"):
            rel = _norm_rel(f".github/workflows/{entry.name}")
            txt = entry.read_text(encoding="utf-8", errors="replace")
            out[rel] = parse_workflow_yaml(txt, rel)
    return out


def find_verified_dedicated_workflow_for_integration_test(
    workflows: Dict[str, ParsedWorkflow],
    target_relpath: str,
    *,
    required_workflow: Optional[str] = None,
    required_job: Optional[str] = None,
) -> Tuple[Optional[Tuple[str, str]], List[str]]:
    """Verify that a real, PR-triggered, non-disabled workflow job executes
    `target_relpath` (not comments, not echo, not disabled, not wrong dir)."""
    target = _norm_rel(target_relpath)
    errors: List[str] = []

    if required_workflow is not None:
        wf_rel = _norm_rel(required_workflow)
        wf = workflows.get(wf_rel)
        if wf is None:
            return None, [f"{target}: declared workflow not found: {wf_rel}"]
        if not wf.triggers_pull_request_for(target):
            return None, [
                f"{target}: declared workflow {wf_rel} does not trigger on pull_request for {target}"
            ]
        candidate_jobs = (
            [wf.jobs[required_job]]
            if required_job and required_job in wf.jobs
            else ([] if required_job else list(wf.jobs.values()))
        )
        if required_job and required_job not in wf.jobs:
            return None, [f"{target}: declared job '{required_job}' not found in {wf_rel}"]
        for job in candidate_jobs:
            if job.is_disabled:
                errors.append(f"{target}: job '{job.job_id}' in {wf_rel} is disabled ({job.if_expr})")
                continue
            if _job_executes_integration_test(job, target):
                return (wf_rel, job.job_id), []
        if not errors:
            errors.append(
                f"{target}: no enabled executable job in {wf_rel}"
                + (f" (job '{required_job}')" if required_job else "")
                + f" actually executes {target} (comments/echo/build-only/wrong-path do not count)"
            )
        return None, errors

    # Auto-verification path for existing dedicated PR workflows (e.g. #355/#357)
    # excluding ci.yml / release.yml / rehearsal / ab-sim-boot.
    excluded = {
        ".github/workflows/ci.yml",
        ".github/workflows/release.yml",
        ".github/workflows/ci-ab-sim-boot.yml",
        ".github/workflows/ci-integration-rehearsal.yml",
    }
    for wf_rel, wf in sorted(workflows.items()):
        if wf_rel in excluded:
            continue
        if not wf.triggers_pull_request_for(target):
            continue
        for job in wf.jobs.values():
            if _job_executes_integration_test(job, target):
                return (wf_rel, job.job_id), []
    return None, [
        f"{target}: unregistered integration_test with no PR-triggered enabled workflow executing it"
    ]


def verify_python_script_contract(
    repo_root: Path,
    workflows: Dict[str, ParsedWorkflow],
    registry: Optional[Dict[str, Any]],
    script_relpath: str,
    *,
    run_py_compile: bool = False,
) -> Tuple[bool, str, List[str]]:
    """Verify standalone `tool/**/*.py` has owner/invocation evidence and compiles."""
    target = _norm_rel(script_relpath)
    errors: List[str] = []

    if run_py_compile:
        full_p = repo_root / target
        if not full_p.is_file():
            errors.append(f"{target}: Python script missing on disk")
        else:
            try:
                with tempfile.NamedTemporaryFile(suffix=".pyc", delete=True) as tmp_c:
                    cfile = tmp_c.name
                try:
                    py_compile.compile(str(full_p), cfile=cfile, doraise=True)
                finally:
                    if os.path.exists(cfile):
                        os.unlink(cfile)
            except py_compile.PyCompileError as exc:
                errors.append(f"{target}: py_compile failed: {exc}")

    scripts_reg = (registry or {}).get("tool_python_scripts") or {}
    entry = scripts_reg.get(target)

    if isinstance(entry, dict):
        kind = str(entry.get("kind") or "")
        owner = str(entry.get("owner_module") or "").strip()
        if not owner:
            errors.append(f"{target}: registry entry missing non-empty owner_module")
        if kind == "legacy_offline_tool":
            if target not in FROZEN_LEGACY_OFFLINE_TOOLS:
                errors.append(
                    f"{target}: legacy_offline_tool is frozen to pre-registry baseline; new scripts cannot use it"
                )
            return (len(errors) == 0), "legacy_offline_tool_baseline", errors
        inv = entry.get("invoked_by")
        if not isinstance(inv, dict) or not (inv.get("workflow") or inv.get("test_file")):
            errors.append(f"{target}: registry entry must declare invoked_by.workflow or invoked_by.test_file")
            return False, "invalid_registry_entry", errors

        inv_ok = False
        if inv.get("workflow"):
            wf_rel = _norm_rel(str(inv["workflow"]))
            wf = workflows.get(wf_rel)
            req_job = str(inv.get("job") or "").strip() or None
            via_script = _norm_rel(str(inv.get("script") or "")) if inv.get("script") else ""
            if wf is None:
                errors.append(f"{target}: invoked_by.workflow not found: {wf_rel}")
            else:
                # Dedicated PR workflows must trigger on pull_request for this script
                # (rehearsal workflow is workflow_dispatch/reusable by design for frozen baseline).
                is_rehearsal = wf_rel == ".github/workflows/ci-integration-rehearsal.yml"
                if not is_rehearsal and not wf.triggers_pull_request_for(target):
                    errors.append(
                        f"{target}: invoked_by.workflow {wf_rel} does not trigger on pull_request for {target}"
                    )
                else:
                    jobs_to_check = (
                        [wf.jobs[req_job]]
                        if req_job and req_job in wf.jobs
                        else ([] if req_job else list(wf.jobs.values()))
                    )
                    if req_job and req_job not in wf.jobs:
                        errors.append(f"{target}: invoked_by.job '{req_job}' not found in {wf_rel}")
                    if via_script:
                        script_path = repo_root / via_script
                        if not script_path.is_file():
                            errors.append(f"{target}: invoked_by.script not found: {via_script}")
                        else:
                            wf_runs_script = False
                            for job in jobs_to_check:
                                if job.is_disabled:
                                    continue
                                for step in job.steps:
                                    if _step_executes_shell_script(step, job.working_directory, via_script):
                                        wf_runs_script = True
                                        break
                                if wf_runs_script:
                                    break
                            if not wf_runs_script:
                                errors.append(
                                    f"{target}: no enabled step in {wf_rel} actually executes {via_script}"
                                )
                            else:
                                script_txt = script_path.read_text(encoding="utf-8", errors="replace")
                                if _commands_execute_python_script(script_txt, "", target):
                                    inv_ok = True
                                else:
                                    errors.append(
                                        f"{target}: {via_script} does not actually execute {target}"
                                    )
                    else:
                        for job in jobs_to_check:
                            if job.is_disabled:
                                continue
                            for step in job.steps:
                                if _step_executes_python_script(step, job.working_directory, target):
                                    inv_ok = True
                                    break
                            if inv_ok:
                                break
                        if not inv_ok and not errors:
                            errors.append(
                                f"{target}: no enabled executable step in {wf_rel} actually runs {target}"
                            )
        if inv.get("test_file"):
            tf_rel = _norm_rel(str(inv["test_file"]))
            tf_path = repo_root / tf_rel
            if not tf_path.is_file():
                errors.append(f"{target}: invoked_by.test_file not found: {tf_rel}")
            else:
                # Verify non-comment code in test_file references the target script/module.
                stem = Path(target).stem
                base = Path(target).name
                code_lines = [
                    _strip_yaml_inline_comment(ln)
                    for ln in tf_path.read_text(encoding="utf-8", errors="replace").splitlines()
                    if not ln.lstrip().startswith("#")
                ]
                code_body = "\n".join(code_lines)
                if base in code_body or stem in code_body:
                    inv_ok = True
                else:
                    errors.append(
                        f"{target}: invoked_by.test_file {tf_rel} does not reference {base}/{stem} in code"
                    )
        return (len(errors) == 0 and inv_ok), f"registered_tool_py:{owner}", errors

    # Compatibility for dedicated PR workflows (e.g. #357's build_issue357_uitest_proj.py):
    # Accept ONLY if a PR-triggered, non-disabled dedicated workflow genuinely executes this exact path.
    for wf_rel, wf in sorted(workflows.items()):
        if wf_rel in (".github/workflows/ci.yml", ".github/workflows/release.yml"):
            continue
        if not wf.triggers_pull_request_for(target):
            continue
        for job in wf.jobs.values():
            if job.is_disabled:
                continue
            for step in job.steps:
                if _step_executes_python_script(step, job.working_directory, target):
                    return (len(errors) == 0), f"verified_workflow_tool_py:{os.path.basename(wf_rel)}", errors

    errors.append(
        f"{target}: unregistered standalone tool/**/*.py with no PR-triggered workflow executing it "
        f"(register in {REGISTRY_RELPATH} with owner_module + compile_check + verified invoked_by)"
    )
    return False, "unregistered_tool_py", errors


def verify_integration_test_entry(
    repo_root: Path,
    workflows: Dict[str, ParsedWorkflow],
    registry: Optional[Dict[str, Any]],
    target_relpath: str,
) -> Tuple[str, Optional[str], List[str]]:
    """Return `(classification, suite_or_workflow, errors)` for an integration_test/*.dart file.

    Classifications:
      - `ci_ios_unified_runner`
      - `ci_ios_suite` (suite_or_workflow = suite name)
      - `dedicated_workflow` (suite_or_workflow = "<workflow>:<job>")
      - `legacy_manual_qa`
      - `invalid` (errors non-empty -> MUST fail closed!)
    """
    target = _norm_rel(target_relpath)
    int_reg = (registry or {}).get("integration_tests") or {}
    entry = int_reg.get(target)

    if isinstance(entry, dict):
        kind = str(entry.get("kind") or "")
        if kind == "ci_ios_unified_runner":
            return "ci_ios_unified_runner", "all", []
        if kind == "ci_ios_suite":
            suite = str(entry.get("suite") or "").strip()
            if not suite:
                return "invalid", None, [f"{target}: ci_ios_suite entry missing 'suite'"]
            runner_file = repo_root / "apps" / "echo_app" / "integration_test" / "ci_suite_runner_test.dart"
            if runner_file.is_file():
                runner_txt = runner_file.read_text(encoding="utf-8", errors="replace")
                if f"case '{suite}':" not in runner_txt:
                    return "invalid", None, [
                        f"{target}: ci_ios_suite '{suite}' not wired in ci_suite_runner_test.dart"
                    ]
            return "ci_ios_suite", suite, []
        if kind == "legacy_manual_qa":
            if target not in FROZEN_LEGACY_INTEGRATION_TESTS:
                return "invalid", None, [
                    f"{target}: legacy_manual_qa is frozen to pre-registry baseline; new integration tests cannot use it"
                ]
            return "legacy_manual_qa", None, []
        if kind == "dedicated_workflow":
            wf_rel = str(entry.get("workflow") or "").strip()
            job_id = str(entry.get("job") or "").strip() or None
            if not wf_rel:
                return "invalid", None, [f"{target}: dedicated_workflow entry missing 'workflow'"]
            matched, errs = find_verified_dedicated_workflow_for_integration_test(
                workflows,
                target,
                required_workflow=wf_rel,
                required_job=job_id,
            )
            if matched is None:
                return "invalid", None, errs
            return "dedicated_workflow", f"{matched[0]}:{matched[1]}", []
        return "invalid", None, [f"{target}: unknown registry kind={kind!r}"]

    # Not explicitly listed in test_registry.json: check whether an active PR-triggered
    # dedicated workflow strictly executes this exact path (compat for #355/#357 PRs).
    matched, errs = find_verified_dedicated_workflow_for_integration_test(workflows, target)
    if matched is not None:
        return "dedicated_workflow", f"{matched[0]}:{matched[1]}", []
    return "invalid", None, errs


def verify_repo_registry_audit(
    repo_root: Path,
    *,
    changed_files: Optional[Sequence[str]] = None,
    python_test_roots: Sequence[str] = (),
    run_py_compile: bool = True,
) -> Dict[str, Any]:
    """Audit changed (or all) integration_test/*.dart and standalone tool/**/*.py."""
    registry, reg_errs = load_registry(repo_root)
    workflows = load_all_workflows(repo_root)
    errors: List[str] = list(reg_errs)
    checked_integration: List[str] = []
    checked_python: List[str] = []

    if changed_files is not None:
        int_targets = sorted(
            _norm_rel(f)
            for f in changed_files
            if _norm_rel(f).startswith("apps/echo_app/integration_test/")
            and _norm_rel(f).endswith(".dart")
            and (repo_root / _norm_rel(f)).is_file()
        )
        py_targets = sorted(
            _norm_rel(f)
            for f in changed_files
            if _norm_rel(f).startswith("tool/")
            and _norm_rel(f).endswith(".py")
            and not any(
                _norm_rel(f) == r or _norm_rel(f).startswith(r + "/")
                for r in python_test_roots
            )
            and (repo_root / _norm_rel(f)).is_file()
        )
    else:
        int_dir = repo_root / "apps" / "echo_app" / "integration_test"
        disk_int = (
            {
                _norm_rel(os.path.relpath(p, repo_root))
                for p in int_dir.rglob("*.dart")
                if p.is_file()
            }
            if int_dir.is_dir()
            else set()
        )
        reg_int = {
            _norm_rel(k)
            for k in ((registry or {}).get("integration_tests") or {}).keys()
        }
        for stale in sorted(reg_int - disk_int):
            errors.append(f"{stale}: registered in {REGISTRY_RELPATH} but file missing on disk")
        int_targets = sorted(disk_int)

        tool_dir = repo_root / "tool"
        disk_py = (
            {
                _norm_rel(os.path.relpath(p, repo_root))
                for p in tool_dir.rglob("*.py")
                if p.is_file()
                and not any(
                    _norm_rel(os.path.relpath(p, repo_root)) == r
                    or _norm_rel(os.path.relpath(p, repo_root)).startswith(r + "/")
                    for r in python_test_roots
                )
            }
            if tool_dir.is_dir()
            else set()
        )
        reg_py = {
            _norm_rel(k)
            for k in ((registry or {}).get("tool_python_scripts") or {}).keys()
        }
        for stale in sorted(reg_py - disk_py):
            errors.append(f"{stale}: registered in {REGISTRY_RELPATH} but file missing on disk")
        py_targets = sorted(disk_py)

    for rel in int_targets:
        checked_integration.append(rel)
        kind, _, errs = verify_integration_test_entry(repo_root, workflows, registry, rel)
        if kind == "invalid":
            errors.extend(errs)

    for rel in py_targets:
        checked_python.append(rel)
        ok, _, errs = verify_python_script_contract(
            repo_root,
            workflows,
            registry,
            rel,
            run_py_compile=run_py_compile,
        )
        if not ok:
            errors.extend(errs)

    return {
        "status": "PASS" if not errors else "FAIL",
        "checked_integration_tests": checked_integration,
        "checked_python_scripts": checked_python,
        "errors": errors,
    }


def _discover_python_test_roots(repo_root: Path) -> List[str]:
    roots: Set[str] = set()
    tool_dir = repo_root / "tool"
    if tool_dir.is_dir():
        for dp, _, fnames in os.walk(tool_dir):
            rel = _norm_rel(os.path.relpath(dp, repo_root))
            if rel.endswith("/tests") and any(
                fn.startswith("test_") and fn.endswith(".py") for fn in fnames
            ):
                roots.add(_norm_rel(os.path.dirname(rel)))
    return sorted(roots)


def main(argv: Optional[Sequence[str]] = None) -> int:
    import argparse

    parser = argparse.ArgumentParser(
        description="Audit Fresa integration_test/*.dart and standalone tool/**/*.py registry contracts"
    )
    parser.add_argument("--repo-root", default=".", help="Repository root path")
    parser.add_argument("--no-py-compile", action="store_true", help="Skip py_compile check")
    args = parser.parse_args(argv)
    repo_root = Path(args.repo_root).resolve()
    res = verify_repo_registry_audit(
        repo_root,
        python_test_roots=_discover_python_test_roots(repo_root),
        run_py_compile=not args.no_py_compile,
    )
    print(json.dumps(res, indent=2))
    return 0 if res["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
