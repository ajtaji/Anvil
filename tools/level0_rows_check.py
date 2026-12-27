#!/usr/bin/env python3
"""level0_rows_check.py - every service has said what its arguments are before a level-0 program can reach it.

    python tools/level0_rows_check.py        exit 0 PASS, 1 FAIL. Reads the source; no compiler, no board.

Each slot BuildServiceTable (Anvil/Hal/abi.pbi) fills needs one row in Level0Rows (Anvil/Kernel/AArch64/
level0_door.pbi), with the name of the same procedure. Two more things are held: a slot whose procedure takes a
pointer (its parameter is written *name, or is one of the names in POINTERS) may not be l0Plain, and an argument that is
one has a kind that judges it. A slot whose procedure has no answer (Procedure without a type) is l0Silent or l0Own, and one
that has one ends by giving it: otherwise the program would get what a register of the monitor's happened to hold.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
POINTERS = {"dst", "src", "request", "data", "peer", "info", "status", "name", "host", "destination", "protocols",
            "argsBase", "entry", "fn"}
KINDS = {"#L0A_ANY": 0, "#L0A_SMALL": 1, "#L0A_TEXT": 2, "#L0A_PATH": 3, "#L0A_READS": 4, "#L0A_WRITES": 5,
         "#L0A_WRITE": 6, "#L0A_PIN": 7, "#L0A_CAP": 8, "#L0A_ONE": 9, "#L0A_REQUEST": 10}
JUDGES = {2, 3, 4, 5, 6, 10}


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return re.sub(r"(?m)^\s*;.*$", "", f.read().replace("\r\n", "\n"))


def key(text):
    return re.sub(r"\s+", "", text).replace("#SVC_HDR_WORDS+", "")


def main():
    abi, door = read("Anvil/Hal/abi.pbi"), read("Anvil/Kernel/AArch64/level0_door.pbi")
    table = {key(m[1]): m[2] for m in re.finditer(r"gSvcTab\[([^\]]+)\]\s*=\s*@(\w+)", abi) if m[2] != "SvcUnimplemented"}
    takes, answers = {}, {}
    for m in re.finditer(r"(?m)^\s*Procedure(?:\.\w)?\s+(Svc\w+)\(([^)]*)\)", abi):
        takes[m[1]] = [a.strip() for a in m[2].split(",") if a.strip()]
        body = re.sub(r"(?m)\s*;[^\n\"]*$", "", abi[m.end():abi.index("EndProcedure", m.end())])
        body = [l.strip() for l in body.split("\n") if l.strip() and not l.strip().startswith("Compiler")]
        typed = re.match(r"\s*Procedure\.\w", m[0]) is not None
        answers[m[1]] = typed and answers.get(m[1], True) and bool(body) and "ProcedureReturn" in body[-1]
    rows, fails, count = {}, [], {}
    for m in re.finditer(r'(?m)^\s*l0(Plain|Checked|Silent|Own|Texts|Answer|Refuse)\(([^,]+), "(\w+)"(?:, ([^\n]*))?\)\s*$', door):
        k = key(m[2])
        if k in rows:
            fails.append("two rows for %s" % m[2])
        rows[k] = (m[1], m[3], m[4] or "")
        count[m[1]] = count.get(m[1], 0) + 1
    for k, proc in table.items():
        if k not in rows:
            fails.append("%s (%s) has no row: say what its arguments are, or refuse it" % (proc, k))
            continue
        kind, name, rest = rows[k]
        if name != proc:
            fails.append("the row for %s names %s, and the table has %s" % (k, name, proc))
        pointers = [i for i, a in enumerate(takes.get(proc, [])) if a[0] == "*" or a.split(".")[0] in POINTERS]
        if proc not in takes:
            fails.append("no declaration of %s was found" % proc)
        if kind in ("Plain", "Texts") and pointers:
            fails.append("%s takes a pointer and its row does not judge it" % proc)
        if kind in ("Plain", "Checked", "Texts") and not answers.get(proc):
            fails.append("%s does not always answer, so its row is l0Silent or l0Own" % proc)
        if kind in ("Checked", "Own", "Silent"):
            spec = rest.rsplit(",", 1)[0] if kind != "Silent" else rest
            for n, v in KINDS.items():
                spec = re.sub(re.escape(n) + r"\b", str(v), spec)
            word = eval(spec.replace("$", "0x"), {"__builtins__": {}})
            for i in pointers:
                if (word >> (4 * i)) & 15 not in JUDGES:
                    fails.append("%s: argument %d is a pointer and is not judged" % (proc, i + 1))
    for k in rows:
        if k not in table:
            fails.append("a row for %s, which the table does not fill" % k)
    reach = sum(count.get(c, 0) for c in ("Plain", "Checked", "Silent", "Own", "Texts", "Answer"))
    if fails or len(table) < 100:
        print("level0_rows_check: FAIL")
        for f in fails:
            print("  !! " + f)
        return 1
    print("level0_rows_check: %d services, %d within reach of level 0 (%d of numbers alone, %d judged, %d with a fixed answer), "
          "%d refused by name: PASS" % (len(table), reach, count["Plain"], reach - count["Plain"] - count["Answer"], count["Answer"], count["Refuse"]))
    return 0


sys.exit(main())
