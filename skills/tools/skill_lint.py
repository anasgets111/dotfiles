#!/usr/bin/env python3
"""Lint SKILL.md files for unslop rules and token budget. Deterministic, no model calls.
Usage: python3 -I skill_lint.py [--shared] PATH... (files or skill dirs). Exit 1 if any FAIL.
--shared: also fail on Claude-only tool names (skill is meant for Claude, Codex and Gemini)."""
import re, sys, os

DESC_MAX_CHARS, DESC_WARN_CHARS = 1024, 400
BODY_WARN_TOK, BODY_FAIL_TOK = 800, 2000          # bigger skills must move detail to reference files
AI_VOCAB = r"\b(additionally|crucial|delve|enduring|enhance|fostering|garner|interplay|intricate|landscape|pivotal|showcase|tapestry|testament|underscore|vibrant|robust|seamless|leverag\w*|utiliz\w*|facilitat\w*|numerous|comprehensive|streamline)\b"
CHATBOT = r"(I hope this helps|Let me know if|Of course!|Certainly!|Great (catch|question)|You'?re absolutely right)"
FILLER = r"\b(in order to|due to the fact that|it is important to note|it'?s worth noting|in the event that)\b"
FANCY_IS = r"\b(serves as|stands as|boasts)\b"
CLAUDE_ONLY = r"\b(Agent tool|Skill tool|TodoWrite|Task tool|subagent_type|ExitPlanMode|AskUserQuestion)\b"

def lint(path, shared):
    txt = open(path, encoding="utf-8").read()
    m = re.match(r"^---\n(.*?)\n---\n?(.*)$", txt, re.S)
    out = []
    def add(level, rule, detail=""): out.append((level, rule, detail))
    if not m:
        add("FAIL", "frontmatter", "missing --- block"); fm, body = "", txt
    else:
        fm, body = m.group(1), m.group(2)
    try:
        import yaml
        y = yaml.safe_load(fm) if m else None
        if m and not isinstance(y, dict): add("FAIL", "frontmatter", "not a YAML mapping")
        elif m and not isinstance(y.get("description"), str): add("FAIL", "description", "not a string")
    except ImportError: pass
    except Exception as e: add("FAIL", "frontmatter YAML", str(e).splitlines()[0] + "; quote the description")
    nm = re.search(r"^name:\s*(\S+)\s*$", fm, re.M)
    if not nm: add("FAIL", "name", "missing")
    elif os.path.basename(path) == "SKILL.md" and nm.group(1) != os.path.basename(os.path.dirname(os.path.abspath(path))):
        add("FAIL", "name", f"{nm.group(1)!r} differs from folder name")
    dm = re.search(r"^description:\s*(.*?)(?=^\w[\w-]*:|\Z)", fm, re.S | re.M)
    desc = re.sub(r"\s+", " ", dm.group(1)).strip() if dm else ""
    if len(desc) > 1 and desc[0] == desc[-1] and desc[0] in "\"'": desc = desc[1:-1]
    if not desc: add("FAIL", "description", "missing")
    elif len(desc) > DESC_MAX_CHARS: add("FAIL", "description length", f"{len(desc)} chars > {DESC_MAX_CHARS}")
    elif len(desc) > DESC_WARN_CHARS: add("FAIL", "description length", f"{len(desc)} chars, always-on cost ~{len(desc)//4} tok")
    if desc and not re.search(r"\b(use (when|for|whenever)|when the user|triggers?|says?)\b", desc, re.I):
        add("WARN", "description trigger", "no 'use when' / trigger words")
    body_tok = len(body) // 4
    if body_tok > BODY_FAIL_TOK: add("FAIL", "body budget", f"~{body_tok} tok > {BODY_FAIL_TOK}; move detail to reference files")
    elif body_tok > BODY_WARN_TOK: add("WARN", "body budget", f"~{body_tok} tok > {BODY_WARN_TOK}")
    if shared:                                                  # before stripping: `AskUserQuestion` still counts
        hits = re.findall(CLAUDE_ONLY, txt)
        if hits: add("FAIL", "Claude-only tool name (shared skill)", f"{len(hits)}× e.g. {hits[0]!r}")
    prose = re.sub(r"```.*?```", "", txt, flags=re.S)          # don't lint code blocks
    prose = re.sub(r"`[^`]*`", "", prose)
    prose = re.sub(r'"[^"\n]{1,120}"', "", prose)          # quoted examples (e.g. unslop's banned-phrase list)
    checks = [
        ("FAIL", "em/en dash (unslop 11)", r"[—–]"),
        ("FAIL", "curly quotes (unslop 14)", r"[“”‘’]"),
        ("FAIL", "chatbot phrase (unslop 15)", CHATBOT),
        ("WARN", "AI vocabulary (unslop 5/6)", AI_VOCAB),
        ("WARN", "filler (unslop 6)", FILLER),
        ("WARN", "fancy 'is' (unslop 7)", FANCY_IS),
        ("WARN", "inline-header list (unslop 13)", r"^\s*[-*]\s+\*\*[^*]+:\*\*"),
        ("WARN", "decorative emoji (unslop 14)", r"[\U0001F300-\U0001FAFF\u2705\u274C\u2728]"),
        ("WARN", "Artifacts mention (user bans them)", r"(?:^|[.!?]\s)(?![^.!?\n]*\b(?:never|not|don'?t|no|unless)\b)[^.!?\n]*\b(?:Claude Artifacts?|Artifacts? tool|publish an? Artifact)\b"),
    ]
    for level, rule, rx in checks:
        hits = re.findall(rx, prose, re.I | re.M)
        if hits:
            ex = hits[0] if isinstance(hits[0], str) else next((h for h in hits[0] if h), "")
            add(level, rule, f"{len(hits)}× e.g. {ex!r}")
    heads = [h for h in re.findall(r"^#{1,4}\s+(.+)$", body, re.M) if len(h.split()) > 1]
    tc = [h for h in heads if sum(w[:1].isupper() for w in h.split()[1:]) >= max(1, len(h.split()[1:]) // 2 + 1)]
    if tc: add("WARN", "title case heading (unslop 14)", repr(tc[0]))
    passive = len(re.findall(r"\b(is|are|was|were|be|been)\s+\w+ed\b", prose, re.I))
    if passive > 4: add("WARN", "passive voice (unslop 21)", f"{passive}×")
    return dict(path=path, desc_tok=len(desc) // 4, body_tok=body_tok, issues=out)

def main():
    shared = "--shared" in sys.argv
    paths = [p for p in sys.argv[1:] if p != "--shared"]
    files = []
    for p in paths:
        files.append(os.path.join(p, "SKILL.md") if os.path.isdir(p) else p)
    bad = 0
    for f in files:
        r = lint(f, shared)
        fails = sum(i[0] == "FAIL" for i in r["issues"])
        bad += fails
        status = "FAIL" if fails else ("WARN" if r["issues"] else "PASS")
        print(f"{status:4}  {r['desc_tok']:>4} desc tok  {r['body_tok']:>5} body tok  {f}")
        for lvl, rule, d in r["issues"]:
            print(f"      {lvl:4} {rule}: {d}")
    sys.exit(1 if bad else 0)

if __name__ == "__main__":
    main()
