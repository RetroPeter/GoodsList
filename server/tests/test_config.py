from pathlib import Path

import pytest

from app import config

BASE = {"GOODSLIST_OPERATOR": "Jane Doe", "GOODSLIST_CONTACT": "jane@example.org"}


def test_defaults():
    s = config.load(BASE)
    assert s.db_path == Path("/data/goodslist.db")
    assert s.images_dir == Path("/data/images")
    assert s.api_prefix == ""
    assert s.api_url is None and s.share_url is None
    assert s.long_poll_seconds == 25
    assert s.cleanup_interval_minutes == 60
    assert s.cleanup_empty_days == 30
    assert s.cleanup_idle_days == 90
    assert s.rate_create_per_hour == 10
    assert s.rate_create_per_day == 30
    assert s.rate_writes_per_minute == 120
    assert s.rate_photos_per_hour == 30
    assert s.rate_not_found_per_minute == 30
    assert s.max_persistent_photos == 0
    assert s.photo_grace_minutes == 60
    assert s.privacy is True
    assert s.operator == "Jane Doe" and s.contact == "jane@example.org"
    assert s.privacy_file is None


def test_all_values():
    s = config.load({
        "GOODSLIST_DB": "/srv/x/list.db",
        "GOODSLIST_IMAGES": "/srv/img",
        "GOODSLIST_API_PREFIX": "/api/",
        "GOODSLIST_API_URL": "https://api.example.org/",
        "GOODSLIST_SHARE_URL": "https://share.example.org",
        "GOODSLIST_LONG_POLL_SECONDS": "5",
        "GOODSLIST_CLEANUP_INTERVAL_MINUTES": "1",
        "GOODSLIST_CLEANUP_EMPTY_DAYS": "0",
        "GOODSLIST_CLEANUP_IDLE_DAYS": "7",
        "GOODSLIST_RATE_CREATE_PER_HOUR": "0",
        "GOODSLIST_RATE_CREATE_PER_DAY": "1",
        "GOODSLIST_RATE_WRITES_PER_MINUTE": "2",
        "GOODSLIST_RATE_PHOTOS_PER_HOUR": "3",
        "GOODSLIST_RATE_NOT_FOUND_PER_MINUTE": "4",
        "GOODSLIST_MAX_PERSISTENT_PHOTOS": "50",
        "GOODSLIST_PHOTO_GRACE_MINUTES": "0",
        "GOODSLIST_PRIVACY": "OFF",
        "GOODSLIST_PRIVACY_FILE": "/srv/privacy.md",
    })
    assert s.db_path == Path("/srv/x/list.db")
    assert s.images_dir == Path("/srv/img")
    assert s.api_prefix == "/api"
    assert s.api_url == "https://api.example.org"
    assert s.share_url == "https://share.example.org"
    assert (s.long_poll_seconds, s.cleanup_interval_minutes) == (5, 1)
    assert (s.cleanup_empty_days, s.cleanup_idle_days) == (0, 7)
    assert (
        s.rate_create_per_hour, s.rate_create_per_day, s.rate_writes_per_minute,
        s.rate_photos_per_hour, s.rate_not_found_per_minute,
    ) == (0, 1, 2, 3, 4)
    assert (s.max_persistent_photos, s.photo_grace_minutes) == (50, 0)
    assert s.privacy is False and s.operator is None and s.contact is None
    assert s.privacy_file == Path("/srv/privacy.md")


def test_images_default_follows_db():
    s = config.load({**BASE, "GOODSLIST_DB": "/tmp/x/test.db"})
    assert s.images_dir == Path("/tmp/x/images")


@pytest.mark.parametrize("prefix,expected", [
    ("/", ""), ("", ""), ("api", "/api"), ("/a/b/", "/a/b"), ("//x//", "/x"),
])
def test_prefix_normalized(prefix, expected):
    assert config.load({**BASE, "GOODSLIST_API_PREFIX": prefix}).api_prefix == expected


def test_empty_optional_values_unset():
    s = config.load({**BASE, "GOODSLIST_API_URL": " ", "GOODSLIST_SHARE_URL": "",
                     "GOODSLIST_PRIVACY_FILE": ""})
    assert s.api_url is None and s.share_url is None and s.privacy_file is None


def test_settings_frozen():
    s = config.load(BASE)
    with pytest.raises(AttributeError):
        s.long_poll_seconds = 1


@pytest.mark.parametrize("missing", [
    {}, {"GOODSLIST_OPERATOR": "x"}, {"GOODSLIST_CONTACT": "x"},
    {"GOODSLIST_OPERATOR": " ", "GOODSLIST_CONTACT": "x"},
])
def test_privacy_on_requires_operator_and_contact(missing):
    with pytest.raises(config.ConfigError) as exc:
        config.load({"GOODSLIST_PRIVACY": "on", **missing})
    msg = str(exc.value)
    assert "GOODSLIST_OPERATOR" in msg
    assert "GOODSLIST_CONTACT" in msg
    assert "GOODSLIST_PRIVACY=off" in msg


def test_privacy_off_needs_nothing():
    assert config.load({"GOODSLIST_PRIVACY": "off"}).privacy is False


def test_privacy_bad_value():
    with pytest.raises(config.ConfigError, match="GOODSLIST_PRIVACY"):
        config.load({**BASE, "GOODSLIST_PRIVACY": "yes"})


@pytest.mark.parametrize("name", [
    "GOODSLIST_LONG_POLL_SECONDS",
    "GOODSLIST_CLEANUP_INTERVAL_MINUTES",
    "GOODSLIST_CLEANUP_EMPTY_DAYS",
    "GOODSLIST_CLEANUP_IDLE_DAYS",
    "GOODSLIST_RATE_CREATE_PER_HOUR",
    "GOODSLIST_RATE_CREATE_PER_DAY",
    "GOODSLIST_RATE_WRITES_PER_MINUTE",
    "GOODSLIST_RATE_PHOTOS_PER_HOUR",
    "GOODSLIST_RATE_NOT_FOUND_PER_MINUTE",
    "GOODSLIST_MAX_PERSISTENT_PHOTOS",
    "GOODSLIST_PHOTO_GRACE_MINUTES",
])
@pytest.mark.parametrize("value", ["abc", "1.5", "-1", "1 2"])
def test_bad_ints(name, value):
    with pytest.raises(config.ConfigError, match=name):
        config.load({**BASE, name: value})


@pytest.mark.parametrize("value", ["", "  "])
def test_empty_int_is_default(value):
    # Compose files pass ${VAR:-}: an empty value means "not set".
    env = {k: value for k in (
        "GOODSLIST_LONG_POLL_SECONDS", "GOODSLIST_CLEANUP_INTERVAL_MINUTES",
        "GOODSLIST_CLEANUP_EMPTY_DAYS", "GOODSLIST_RATE_CREATE_PER_HOUR",
    )}
    s = config.load({**BASE, **env})
    assert s.long_poll_seconds == 25
    assert s.cleanup_interval_minutes == 60
    assert s.cleanup_empty_days == 30
    assert s.rate_create_per_hour == 10


@pytest.mark.parametrize("name", [
    "GOODSLIST_LONG_POLL_SECONDS", "GOODSLIST_CLEANUP_INTERVAL_MINUTES",
])
def test_zero_not_allowed_where_it_has_no_off_meaning(name):
    with pytest.raises(config.ConfigError, match=name):
        config.load({**BASE, name: "0"})


def test_bundle_defaults_and_validation():
    s = config.load(BASE)
    assert s.bundle_days == 7 and s.rate_bundles_per_hour == 30
    assert config.load({**BASE, "GOODSLIST_BUNDLE_DAYS": "2"}).bundle_days == 2
    with pytest.raises(config.ConfigError):
        config.load({**BASE, "GOODSLIST_BUNDLE_DAYS": "0"})
