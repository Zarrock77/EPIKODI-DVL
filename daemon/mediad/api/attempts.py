"""The limit on wrong codes, shared by the pairing code (auth.py) and the code of a child profile (profiles.py).

shortcut: in memory, so a restart of the daemon forgets the counts and the blocks (docs/daemon/known-limits.md).
"""

import math
from collections.abc import Callable, Hashable


class TooManyAttempts(Exception):
    """Too many wrong codes: no code is looked at, right or wrong, for `retry_after` seconds."""

    def __init__(self, retry_after: int) -> None:
        super().__init__(f"too many wrong codes, retry in {retry_after} s")
        self.retry_after = retry_after


class AttemptLimit:
    """Counts the wrong codes of each key (an address, a profile): `maximum` of them block it for `block` seconds."""

    def __init__(self, maximum: int, block: float, clock: Callable[[], float]) -> None:
        self._maximum = maximum
        self._block = block
        self._clock = clock
        self._failures: dict[Hashable, tuple[int, float]] = {}  # key -> (wrong codes, blocked until)

    def check(self, key: Hashable) -> None:
        """To call before comparing a code. Raises TooManyAttempts while `key` is blocked."""
        _, blocked_until = self._failures.get(key, (0, 0.0))
        left = blocked_until - self._clock()
        if left > 0:
            # round first: (t + 300) - t can be 300.0000000000009 and ceil would give 301
            raise TooManyAttempts(math.ceil(round(left, 3)))
        if blocked_until:  # the block is over: start again
            del self._failures[key]

    def fail(self, key: Hashable) -> None:
        count = self._failures.get(key, (0, 0.0))[0] + 1
        self._failures[key] = (count, self._clock() + self._block if count >= self._maximum else 0.0)

    def clear(self, key: Hashable) -> None:
        self._failures.pop(key, None)
