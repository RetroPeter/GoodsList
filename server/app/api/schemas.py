"""Request bodies."""

from typing import Annotated
from uuid import UUID

from pydantic import BaseModel, Field

# Ids beyond this do not fit into the database.
RowId = Annotated[int, Field(ge=0, le=2**63 - 1)]


class NameIn(BaseModel):
    name: str


class BundleIn(BaseModel):
    codes: list[str]


class AddIn(BaseModel):
    # Required for text items; with photo_id it defaults to the label.
    text: str | None = None
    # Optional: who added the items (PATCH keeps it, it names the creator).
    author: str | None = None
    # An existing photo of this list: one more item with it.
    photo_id: RowId | None = None
    # One item with exactly this text (undo, moving a list): no splitting on commas.
    single: bool = False
    # Optional amount ("2 kg", "1 Bund"). With an amount the text is one item.
    amount: str | None = None


class PatchIn(BaseModel):
    # All optional: rename sends only text, check-off only done.
    text: str | None = None
    done: bool | None = None
    # Photo items: remember the photo (true) / remove it from the library.
    persist: bool | None = None
    # New amount; "" removes it.
    amount: str | None = None


class MoveIn(BaseModel):
    # The item to follow; null or missing = to the top.
    after: RowId | None = None


class TransferPhotoIn(BaseModel):
    id: int
    name: str
    thumb: bool = False


class TransferSnapshotIn(BaseModel):
    id: int
    text: str
    emoji: str | None = None
    created_at: int
    author: str | None = None
    done: bool
    photo: TransferPhotoIn | None = None
    amount: str | None = None


class TransferIn(BaseModel):
    operation_id: UUID
    expected: TransferSnapshotIn
    text: str | None = None
    persist: bool | None = None
    # New amount; "" removes it, missing keeps it.
    amount: str | None = None


class UndoTransferIn(BaseModel):
    operation_id: UUID


class LabelIn(BaseModel):
    label: str
