import pytest

from app.emojis import emoji_for


@pytest.mark.parametrize("text, emoji", [
    ("Beer", "🍺"),
    ("Bananas", "🍌"),
    ("Milk", "🥛"),
    ("Cheese", "🧀"),
    ("Eggs", "🥚"),
    ("Strawberries", "🍓"),
    ("Peanut butter", "🥜"),
    ("Toilet paper", "🧻"),
    ("Red onions", "🧅"),
    ("Cherry tomatoes", "🍅"),
    ("Greek yogurt", "🥛"),
    ("Chese", "🧀"),
    ("Strawbery", "🍓"),
])
def test_english_words(text, emoji):
    assert emoji_for(text) == emoji


@pytest.mark.parametrize("text, emoji", [
    # German still wins its own words, stems and compounds.
    ("Bier", "🍺"),
    ("Beeren", "🫐"),
    ("Ananas", "🍍"),
    ("Vollmilch", "🥛"),
    ("Kirschtomaten", "🍅"),
    # English keys take no part in compounds: these German typos must not
    # end in "ale", "drink", "melon" or "salt".
    ("Emmentale", "🧀"),
    ("Hafedrink", "🌾"),
    ("Wassermelon", "🍉"),
    ("Feldsalt", "🥬"),
])
def test_german_is_unchanged(text, emoji):
    assert emoji_for(text) == emoji


def test_apps_ship_the_current_word_list():
    """After changing the words: python -m app.emojis > <path> for both files."""
    from pathlib import Path

    from app.emojis import words_json

    repo = Path(__file__).resolve().parents[2]
    for path in ("APK/app/src/main/assets/words.json", "iOS/GoodsList/words.json"):
        assert (repo / path).read_text(encoding="utf-8") == words_json(), path
