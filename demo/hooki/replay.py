#!/usr/bin/env python3
"""Odtwarzacz demo offline: wygląda jak sesja Claude Code, ale niczego nie wywołuje i nie potrzebuje sieci.

Użycie (zwykle przez make actN-dummy):
    python3 replay.py replays/act1.json --prompt "..." [--cwd DIR]

Klawisze: Ctrl+C dwa razy albo /exit — wyjście; Ctrl+O — widok transkryptu (pełne wyniki, kod z Code Mode);
w pytaniu o zgodę: 1/2/3, strzałki + Enter, Esc = No. SPEED=2 przyspiesza dwukrotnie.
Akty 1–4 to zapisy prawdziwych prób (proba/runs); act5 i ship są ułożone na podstawie dokumentacji.
"""
import argparse, json, os, random, re, select, shutil, subprocess, sys, termios, textwrap, time, tty

ESC = "\x1b["
RST = ESC + "0m"
BOLD = ESC + "1m"
DIM = ESC + "2m"
ORANGE = ESC + "38;5;173m"
GREEN = ESC + "38;5;114m"
RED = ESC + "38;5;203m"
GREY = ESC + "38;5;245m"
CODE = ESC + "38;5;147m"
DIFF_ADD = ESC + "38;5;114m"
DIFF_DEL = ESC + "38;5;203m"
SPIN = "·✢✳✶✻✽✻✶✳✢"
VERBS = ["Thinking", "Pondering", "Considering", "Working", "Reasoning", "Planning", "Checking"]

SPEED = float(os.environ.get("SPEED", "1") or 1)
W = max(60, min(shutil.get_terminal_size((100, 30)).columns, 120))
rnd = random.Random(7)

normal, expanded = [], []      # transkrypt: widok zwykły i rozwinięty (Ctrl+O)


def out(s="", both=True, exp=None):
    sys.stdout.write(s + "\n"); sys.stdout.flush()
    normal.append(s)
    if both:
        expanded.append(s if exp is None else exp)


def sleep(t):
    time.sleep(max(0.0, t / SPEED))


def vlen(s):
    return len(re.sub(r"\x1b\[[0-9;]*m", "", s))


# ---------------------------------------------------------------- markdown-lite
def inline(s):
    s = re.sub(r"\*\*(.+?)\*\*", lambda m: BOLD + m[1] + RST, s)
    s = re.sub(r"`([^`]+)`", lambda m: CODE + m[1] + RST, s)
    return s


NBSP = " "


def md_lines(text, width):
    # spacje w `kodzie` i **pogrubieniach** nie mogą być miejscem łamania linii
    text = re.sub(r"`[^`\n]+`|\*\*[^*\n]+\*\*", lambda m: m[0].replace(" ", NBSP), text)
    lines = _md_lines(text, width)
    return [l.replace(NBSP, " ") for l in lines]


def _md_lines(text, width):
    lines, in_code = [], False
    for raw in text.split("\n"):
        if raw.strip().startswith("```"):
            in_code = not in_code; continue
        if in_code:
            lines.append(GREY + "  " + raw + RST); continue
        if not raw.strip():
            lines.append(""); continue
        m = re.match(r"^(\s*)([-*]|\d+\.)\s+(.*)$", raw)
        if m:
            ind, bullet, body = m.groups()
            bullet = "•" if bullet in "-*" else bullet
            first = ind + bullet + " "
            for i, w in enumerate(textwrap.wrap(body, width - len(first)) or [""]):
                lines.append((first if i == 0 else " " * len(first)) + inline(w))
        else:
            for w in textwrap.wrap(raw, width) or [""]:
                lines.append(inline(w))
    return lines


# ---------------------------------------------------------------- elementy UI
def banner(cwd):
    inner = W - 4
    rows = [f"{ORANGE}✻{RST} Welcome to {BOLD}Claude Code{RST}!", "",
            f"  {GREY}/help for help, /status for your current setup{RST}", "",
            f"  {GREY}cwd: {cwd}{RST}"]
    out(ORANGE + "╭" + "─" * (inner + 2) + "╮" + RST)
    for r in rows:
        out(ORANGE + "│" + RST + " " + r + " " * max(0, inner - vlen(r)) + " " + ORANGE + "│" + RST)
    out(ORANGE + "╰" + "─" * (inner + 2) + "╯" + RST)
    out()


def user_msg(text):
    wrapped = textwrap.wrap(text, W - 4) or [""]
    for i, l in enumerate(wrapped):
        out(GREY + ("> " if i == 0 else "  ") + RST + l)
    out()


def spinner(seconds, tokens=None):
    verb = rnd.choice(VERBS)
    t0 = time.time(); i = 0
    tok = tokens or rnd.randint(180, 900)
    try:
        while (time.time() - t0) * SPEED < seconds:
            el = int((time.time() - t0) * SPEED) + 1
            shown = int(tok * min(1, (time.time() - t0) * SPEED / max(seconds, 0.1)))
            sys.stdout.write(f"\r{ESC}2K{ORANGE}{SPIN[i % len(SPIN)]} {verb}…{RST} {GREY}({el}s · ↓ {shown} tokens · esc to interrupt){RST}")
            sys.stdout.flush(); i += 1; time.sleep(0.12)
    finally:
        sys.stdout.write(f"\r{ESC}2K"); sys.stdout.flush()


def tool_label(name, arg):
    first = arg.split("\n")[0]
    more = "…" if "\n" in arg.strip() else ""
    room = W - len(name) - 6
    if len(first) + len(more) > room:
        first, more = first[: room - 1], "…"
    return f"{BOLD}{name}{RST}({first}{more})"


def running(label, seconds):
    t0 = time.time(); on = True
    while (time.time() - t0) * SPEED < seconds:
        sys.stdout.write(f"\r{ESC}2K{(GREY + '⏺' + RST) if on else ' '} {label}"); sys.stdout.flush()
        on = not on; time.sleep(0.25)
    sys.stdout.write(f"\r{ESC}2K"); sys.stdout.flush()


def clean_out(s):
    return "\n".join(l for l in s.split("\n") if not l.startswith("(eval):")).strip("\n")


def result_lines(text, error=False, diff=False, limit=4, tail=False):
    """Zwraca (zwinięte, rozwinięte) linie wyniku narzędzia, z prefiksem ⎿."""
    body = clean_out(text)
    raw = body.split("\n") if body else ["(No content)"]
    if error:
        wrapped = [l for w in raw if w.strip() for l in textwrap.wrap(w, W - 8)]
        col = [RED + l + RST for l in wrapped[:6]]
        if len(wrapped) > 6:
            col.append(GREY + f"… +{len(wrapped) - 6} lines (ctrl+o to expand)" + RST)
        full = [RED + l + RST for w in raw for l in (textwrap.wrap(w, W - 8) or [""])]
    else:
        def paint(l):
            if diff and re.match(r"^\s*\d+ \+", l): return DIFF_ADD + l + RST
            if diff and re.match(r"^\s*\d+ -", l): return DIFF_DEL + l + RST
            return l
        cut = [paint(l[: W - 8]) for l in raw]
        if tail and len(cut) > limit:                   # pokaż koniec wyniku (np. ostatni przebieg testów)
            col = [GREY + f"… +{len(cut) - limit} lines (ctrl+o to expand)" + RST] + cut[-limit:]
        else:
            col = cut[:limit]
            if len(cut) > limit:
                col.append(GREY + f"… +{len(cut) - limit} lines (ctrl+o to expand)" + RST)
        full = cut
    pre = lambda ls: [("  ⎿  " if i == 0 else "     ") + l for i, l in enumerate(ls)]
    return pre(col), pre(full)


def show_tool(st, subst):
    arg = subst(st.get("arg", ""))
    label = tool_label(st["name"], arg)
    running(label, rnd.uniform(0.6, 1.4) + st.get("run", 0))
    err = st.get("error", False)
    dot = (RED if err else GREEN) + "⏺" + RST
    full_label = f"{BOLD}{st['name']}{RST}({arg})"
    out(f"{dot} {label}", exp=f"{dot} {full_label}")
    col, full = result_lines(subst(st.get("out", "")), err, st.get("diff", False), tail=st.get("tail", False), limit=st.get("limit", 4))
    for c in col: out(c, both=False)
    for f in full: expanded.append(f)
    out()


def show_text(text, subst):
    lines = md_lines(subst(text), W - 4)
    for i, l in enumerate(lines):
        pre = "⏺ " if i == 0 else "  "
        out(pre + l)
        sleep(0.035 if l else 0.01)
    out()


def show_code(st, subst):
    hint = GREY + "(ctrl+o to expand)" + RST
    running(f"{BOLD}Code{RST}", 1.2)
    out(f"{GREEN}⏺{RST} {BOLD}Code{RST} {hint}", exp=f"{GREEN}⏺{RST} {BOLD}Code{RST}")
    for l in st["js"].split("\n"):
        expanded.append("     " + CODE + l + RST)
    expanded.append("")
    for c in st["calls"]:
        sleep(rnd.uniform(0.25, 0.7))
        err = c.get("error", False)
        dot = (RED if err else GREEN) + "⏺" + RST
        lab = tool_label(c["name"], c["arg"])
        out(f"  {dot} {lab}")
        col, full = result_lines(c.get("out", ""), err, limit=3)
        for x in col: out("  " + x, both=False)
        for x in full: expanded.append("  " + x)
    out()


# ---------------------------------------------------------------- klawiatura
class Raw:
    def __enter__(self):
        self.fd = sys.stdin.fileno(); self.old = termios.tcgetattr(self.fd)
        tty.setraw(self.fd); return self

    def __exit__(self, *a):
        termios.tcsetattr(self.fd, termios.TCSADRAIN, self.old)


def getkey():
    ch = os.read(sys.stdin.fileno(), 1).decode(errors="ignore")
    if ch == "\x1b":
        if select.select([sys.stdin], [], [], 0.05)[0]:
            ch += os.read(sys.stdin.fileno(), 2).decode(errors="ignore")
    return ch


def wr(s):
    sys.stdout.write(s.replace("\n", "\r\n")); sys.stdout.flush()


def redraw(mode):
    lines = expanded if mode == "exp" else normal
    if mode == "exp":
        lines = [GREY + "Transcript view · ctrl+o to return" + RST, ""] + lines
    wr(ESC + "2J" + ESC + "H" + "\n".join(lines) + "\n")


def input_box(expect=None):
    """Pole wpisywania jak w Claude Code. Zwraca wpisany tekst albo None (wyjście)."""
    buf, ctrl_c, mode = "", 0, "norm"
    inner = W - 4

    def draw(first=False):
        if not first:
            wr(f"\r{ESC}1A{ESC}J")
        shown = buf[-(inner - 3):]
        wr(GREY + "╭" + "─" * (inner + 2) + "╮" + RST + "\n")
        wr(GREY + "│" + RST + " > " + shown + " " * (inner - 1 - len(shown)) + GREY + "│" + RST + "\n")
        wr(GREY + "╰" + "─" * (inner + 2) + "╯" + RST + "\n")
        hint = "Press Ctrl-C again to exit" if ctrl_c else "⏵⏵ auto mode on (shift+tab to cycle)"
        wr(f"  {ORANGE if not ctrl_c else GREY}{hint}{RST}")
        wr(f"\r{ESC}2A{ESC}{5 + len(shown)}C")

    with Raw():
        draw(first=True)
        while True:
            k = getkey()
            if k == "\x03":
                if ctrl_c or not buf:
                    if ctrl_c:
                        wr(f"\r{ESC}1A{ESC}J"); return None
                    ctrl_c = 1; buf = ""; draw(); continue
                buf = ""; ctrl_c = 1; draw(); continue
            ctrl_c = 0
            if k == "\x04" and not buf:
                wr(f"\r{ESC}1A{ESC}J"); return None
            if k == "\x0f":                                      # Ctrl+O
                mode = "exp" if mode == "norm" else "norm"
                redraw(mode); draw(first=True); continue
            if k in ("\r", "\n"):
                if not buf.strip(): continue
                if mode == "exp":
                    redraw("norm"); mode = "norm"
                wr(f"\r{ESC}1A{ESC}J")
                return buf.strip()
            if k in ("\x7f", "\x08"):
                buf = buf[:-1]; draw(); continue
            if k.startswith("\x1b"):
                continue
            if k.isprintable():
                buf += k; draw()


def permission(cmd, desc):
    """Okno zgody jak w Claude Code. True = Yes."""
    opts = ["Yes", f"Yes, and don't ask again for {BOLD}git push{RST} commands in this project",
            "No, and tell Claude what to do differently (esc)"]
    inner = W - 4
    sel = 0

    def row(s):
        return ORANGE + "│" + RST + " " + s + " " * max(0, inner - vlen(s)) + " " + ORANGE + "│" + RST + "\n"

    def box():
        s = ORANGE + "╭" + "─" * (inner + 2) + "╮" + RST + "\n"
        s += row(f"{BOLD}Bash command{RST}") + row("")
        s += row("  " + cmd) + row("  " + GREY + desc + RST) + row("")
        s += row("Do you want to proceed?")
        for i, o in enumerate(opts):
            s += row((f"{ORANGE}❯ {i + 1}. {RST}" if i == sel else f"  {i + 1}. ") + o)
        s += ORANGE + "╰" + "─" * (inner + 2) + "╯" + RST
        return s

    h = box().count("\n") + 1
    with Raw():
        wr(box())
        while True:
            k = getkey()
            choice = None
            if k in ("1", "2", "3"): choice = int(k) - 1
            elif k in ("\r", "\n"): choice = sel
            elif k == "\x1b": choice = 2
            elif k == "\x03": choice = 2
            elif k in ("\x1b[A", "k"): sel = (sel - 1) % 3
            elif k in ("\x1b[B", "j", "\t"): sel = (sel + 1) % 3
            if choice is not None:
                wr(f"\r{ESC}{h - 1}A{ESC}J")
                return choice != 2
            wr(f"\r{ESC}{h - 1}A{ESC}J" + box())


# ---------------------------------------------------------------- przebieg
def git(cwd, *a):
    try:
        return subprocess.run(["git", "-C", cwd, *a], capture_output=True, text=True, timeout=3).stdout.strip()
    except Exception:
        return ""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("script"); ap.add_argument("--prompt", required=True); ap.add_argument("--cwd", default=os.getcwd())
    a = ap.parse_args()
    steps = json.loads(open(a.script, encoding="utf-8").read())["steps"]
    cwd = os.path.abspath(a.cwd)
    url = git(cwd, "remote", "get-url", "origin")
    m = re.search(r"github\.com[:/](.+?)(?:\.git)?$", url)
    vals = {"CWD": cwd, "BASE": git(cwd, "rev-parse", "--short", "HEAD") or "2980034",
            "REPO": m[1] if m else "dubel/ship-demo", "PR": os.environ.get("PR", "4")}
    subst = lambda s: re.sub(r"\{(CWD|BASE|REPO|PR)\}", lambda x: vals[x[1]], s or "")

    sys.stdout.write(ESC + "2J" + ESC + "H")
    banner(cwd)
    user_msg(a.prompt)
    spinner(rnd.uniform(2.0, 3.2))
    approved = True
    for i, st in enumerate(steps):
        t = st["t"]
        if t == "text_if_no":
            if not approved: show_text(st["text"], subst)
            continue
        if t == "text" and not approved:
            continue                       # po „No” zamiast podsumowania idzie text_if_no
        if t == "wait":
            while True:
                got = input_box()
                if got is None or got == "/exit": return
                user_msg(got)
                if got.lower() == st["expect"]: break
            spinner(rnd.uniform(1.5, 2.5))
            continue
        if t == "tool" and st.get("perm"):
            cmd = subst(st["arg"])
            label = tool_label(st["name"], cmd)
            out(f"{GREY}⏺{RST} {label}")
            ok = permission(cmd, st.get("desc", ""))
            normal.pop(); expanded.pop()
            sys.stdout.write(f"\r{ESC}1A{ESC}2K"); sys.stdout.flush()
            approved = ok
            if ok:
                show_tool(st, subst)
            else:
                out(f"{RED}⏺{RST} {label}")
                out("  ⎿  " + RED + "User rejected the tool use" + RST)
                out()
            continue
        if t == "tool":
            spinner(st.get("think", rnd.uniform(1.4, 3.0)))
            show_tool(st, subst)
        elif t == "code":
            spinner(rnd.uniform(2.5, 3.5))
            show_code(st, subst)
        elif t == "text":
            spinner(rnd.uniform(1.0, 2.2))
            show_text(st["text"], subst)
    while True:
        got = input_box()
        if got is None or got == "/exit": return
        user_msg(got)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
    finally:
        sys.stdout.write(RST + "\n"); sys.stdout.flush()
