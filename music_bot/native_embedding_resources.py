"""Conservative Linux resource gate for the optional neural batch worker.

A point-in-time check is not a reservation. The container memory limit remains
the hard boundary; refuse unbounded runs and leave the API container alone.
"""
from pathlib import Path

MIB = 1024 ** 2
MIN_CONTAINER_FREE = 768 * MIB
MAX_CONTAINER_LIMIT = 1024 * MIB
MIN_HOST_AVAILABLE = 1280 * MIB


def inspect_resources(proc=Path("/proc"), cgroup=Path("/sys/fs/cgroup")):
    def read(path):
        try:
            return path.read_text().strip()
        except OSError:
            return None

    available = None
    for line in (read(proc / "meminfo") or "").splitlines():
        if line.startswith("MemAvailable:"):
            try:
                value, unit = line.split()[1:3]
                if unit == "kB":
                    available = int(value) * 1024
            except (ValueError, IndexError):
                pass
            break

    def integer(value):
        try:
            n = int(value)
            return n if 0 <= n < 2**60 else None
        except (ValueError, TypeError):
            return None

    # Docker's private cgroup namespace normally exposes the container at root.
    # An unrecognized hierarchy is deliberately treated as unavailable.
    limit = integer(read(cgroup / "memory.max"))
    used = integer(read(cgroup / "memory.current"))
    if limit is None or used is None:
        limit = integer(read(cgroup / "memory/memory.limit_in_bytes"))
        used = integer(read(cgroup / "memory/memory.usage_in_bytes"))
    free = max(0, limit-used) if limit is not None and used is not None else None
    reason = (
        "host_memory_unknown" if available is None else
        "container_memory_unknown" if free is None else
        "container_limit_too_high" if limit > MAX_CONTAINER_LIMIT else
        "container_memory_low" if free < MIN_CONTAINER_FREE else
        "host_memory_low" if available < MIN_HOST_AVAILABLE else
        "ready"
    )
    return {"ready": reason == "ready", "reason": reason,
            "host_available_mib": None if available is None else available // MIB,
            "container_limit_mib": None if limit is None else limit // MIB,
            "container_free_mib": None if free is None else free // MIB}
