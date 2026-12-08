"""Mini calculator — demo project for the Claude Code meetup."""


def add(a: float, b: float) -> float:
    return a + b


def percent(value: float, pct: float) -> float:
    """Returns `pct` percent of `value`, e.g. percent(200, 10) == 20."""
    return value * pct / 100
