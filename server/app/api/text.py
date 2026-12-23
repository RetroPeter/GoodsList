"""Normalizing and checking the texts clients send."""

import re

from fastapi import HTTPException

from ..emojis import resolve

MAX_ITEMS_PER_REQUEST = 50
MAX_TEXT_LENGTH = 200
MAX_AUTHOR_LENGTH = 40
MAX_NAME_LENGTH = 60
MAX_AMOUNT_LENGTH = 20
# Items are split on commas, semicolons and new lines - but never on a
# decimal comma: "1,5 l Milch" stays one item.
_SEPARATORS = re.compile(r"[;\n]|,(?!\d)|(?<!\d),")


def normalize(raw: str) -> str:
    # NUL and halves of a cut emoji cannot be stored; the rest of the text can.
    raw = raw.replace("\0", "").encode("utf-8", "ignore").decode("utf-8")
    return re.sub(r"\s+", " ", raw).strip()


def normalize_author(raw: str | None) -> str | None:
    return normalize(raw or "")[:MAX_AUTHOR_LENGTH] or None


def split_bulk(raw: str) -> list[str]:
    """Split bulk input on commas, semicolons and newlines; 400 for more than 50 items."""
    parts = _SEPARATORS.split(raw)
    cleaned = [text for p in parts if (text := normalize(p))]
    if len(cleaned) > MAX_ITEMS_PER_REQUEST:
        raise HTTPException(status_code=400, detail="too_many_items")
    return cleaned


def normalize_amount(raw: str | None) -> str | None:
    """None = no amount given; "" = remove it (PATCH); else the amount, at most 20 characters."""
    if raw is None:
        return None
    amount = normalize(raw)
    if len(amount) > MAX_AMOUNT_LENGTH:
        raise HTTPException(status_code=400, detail=f"amount too long (max {MAX_AMOUNT_LENGTH} characters)")
    return amount


def check_length(text: str) -> None:
    if len(text) > MAX_TEXT_LENGTH:
        raise HTTPException(
            status_code=400, detail=f"text too long (max {MAX_TEXT_LENGTH} characters)"
        )


def resolve_text(raw: str) -> tuple[str, str | None]:
    """(text, emoji) of a caption or item text; blank stays ("", None)."""
    text = normalize(raw)
    return resolve(text) if text else ("", None)


def list_name(raw: str) -> str:
    name = normalize(raw)
    if not 1 <= len(name) <= MAX_NAME_LENGTH:
        raise HTTPException(
            status_code=400, detail=f"name must be 1-{MAX_NAME_LENGTH} characters"
        )
    return name
