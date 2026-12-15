"""Adapter contract (section 15.1)."""

from dataclasses import dataclass


@dataclass(frozen=True)
class AdapterInfo:
    adapter_id: str
    version: str
    formats: tuple[str, ...]
    capabilities: tuple[str, ...]
    required_dependencies: tuple[str, ...] = ()
    security_requirements: tuple[str, ...] = ()
    known_limitations: tuple[str, ...] = ()
