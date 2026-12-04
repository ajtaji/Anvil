"""Compare literal top-level Anvil command names. Runtime tests cover their behavior."""

from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def command_names(source, procedure, storage=()):
    lines = (ROOT / source).read_text(encoding="utf-8").splitlines()
    start = next(i for i, line in enumerate(lines)
                 if re.match(rf"^Procedure\.i\s+{procedure}\(", line, re.I))
    conditions = []
    for line in lines[start + 1:]:
        if re.match(r"^EndProcedure\b", line, re.I):
            break
        # Preserve the dispatcher's outer If/ElseIf chain. Nested tests parse
        # subcommands such as "status", which are not prompt command names.
        match = re.match(r"^(\s*)(?:If|ElseIf)\s+(.+)", line, re.I)
        if match:
            conditions.append((len(match[1].expandtabs()), match[2].split(";", 1)[0]))
    if not conditions:
        raise ValueError(f"No dispatcher conditions found in {source} ({procedure})")
    outer = min(indent for indent, _ in conditions)
    names = set()
    for indent, expr in conditions:
        if indent == outer:
            if re.match(r"DispatchStorageCommand\(\)", expr, re.I):
                names.update(storage)
            names.update(re.findall(r'WordIs\("([^"]+)"\)', expr, re.I))
            names.update(chr(int(code)) for code in re.findall(r"LetterIs\((\d+)\)", expr, re.I))
    if not names:
        raise ValueError(f"No literal command names found in {source} ({procedure})")
    return names


def main():
    shared = command_names("Anvil/Core/fs_cmd.pbi", "DispatchStorageCommand")
    reference = command_names("RaspberryPi4/Board/board.pi4", "HwCommandDispatch", shared)
    target = command_names("Zentaji/Board/board.zentaji", "HwCommandDispatch", shared)
    missing = reference - target
    print(f"{len(reference)} reference names and aliases, {len(shared)} in shared storage.")
    if missing:
        print("Missing from Zentaji:", ", ".join(sorted(missing)))
        return 1
    print("Zentaji dispatches each name. Capability refusals and runtime behavior require separate checks.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
