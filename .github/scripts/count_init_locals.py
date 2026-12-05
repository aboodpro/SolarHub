"""Fail if any module's Init function declares too many top-level locals.

The official Luau compiler accepts these files, but the script executor's
compiler did not: ArcaneMisc.Init with 205 top-level locals (commit 7614a7b)
stopped the Arcane script from loading, while 193 worked. Keep every Init
under LIMIT so a new feature cannot silently break loading again.

Usage: python3 count_init_locals.py FILE... [--limit N]
"""
import re
import sys

LIMIT = 195


def strip_comments_and_strings(src):
    out = []
    i = 0
    n = len(src)
    while i < n:
        if src.startswith("--", i):
            m = re.match(r"--\[(=*)\[", src[i:])
            if m:
                j = src.find("]" + m.group(1) + "]", i)
                i = n if j < 0 else j + len(m.group(1)) + 2
                continue
            j = src.find("\n", i)
            i = n if j < 0 else j
            continue
        m = re.match(r"\[(=*)\[", src[i:])
        if m:
            j = src.find("]" + m.group(1) + "]", i)
            out.append(' "" ')
            i = n if j < 0 else j + len(m.group(1)) + 2
            continue
        c = src[i]
        if c in "\"'`":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\\":
                    j += 1
                j += 1
            out.append(' "" ')
            i = j + 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


def count_init_locals(src):
    s = strip_comments_and_strings(src)
    results = []
    for match in re.finditer(r"function\s+[\w.]+\.Init\s*\(", s):
        tokens = list(re.finditer(r"\b(function|if|do|repeat|end|until|local)\b", s[match.start():]))
        depth = 0
        count = 0
        for token in tokens:
            word = token.group(0)
            if word in ("function", "if", "do", "repeat"):
                depth += 1
            elif word in ("end", "until"):
                depth -= 1
                if depth == 0:
                    break
            elif word == "local" and depth == 1:
                rest = s[match.start() + token.end(): match.start() + token.end() + 300]
                if re.match(r"\s*function\b", rest):
                    count += 1
                else:
                    names = re.match(r"\s*([\w\s,:<>?{}.|]+?)(=|\n)", rest)
                    if names:
                        cleaned = re.sub(r":[^,]*", "", names.group(1))
                        count += len([x for x in cleaned.split(",") if x.strip()])
        line = s.count("\n", 0, match.start()) + 1
        results.append((line, count))
    return results


def main(argv):
    limit = LIMIT
    files = []
    args = iter(argv)
    for arg in args:
        if arg == "--limit":
            limit = int(next(args))
        else:
            files.append(arg)

    failed = False
    for path in files:
        with open(path, encoding="utf-8") as handle:
            source = handle.read()
        for line, count in count_init_locals(source):
            status = "OK " if count < limit else "TOO MANY"
            print(f"{status} {path}:{line} Init has {count} top-level locals (limit {limit})")
            if count >= limit:
                failed = True
                print(f"::error file={path},line={line}::Init has {count} top-level locals; "
                      f"the executor fails to load around 200. Wrap new code in its own "
                      f"function or move it to a separate module.")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
