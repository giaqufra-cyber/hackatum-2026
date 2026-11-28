"""Current Munich weather translated into the app's discrete weather states."""

import math
import threading
import time
from datetime import datetime, timezone

import requests
from flask import Blueprint, current_app

bp = Blueprint("weather", __name__)

WEATHER_URL = "https://api.open-meteo.com/v1/forecast"
MUNICH_LATITUDE = 48.1372
MUNICH_LONGITUDE = 11.5756

# Answers are reused for this long (app.config["WEATHER_CACHE_SECONDS"]
# overrides it), so the app gets the weather instantly and Open-Meteo is asked
# at most every few minutes.
CACHE_SECONDS = 600
_cache = {"at": None, "data": None}
_cache_lock = threading.Lock()

# The app's WeatherKind names; also the `weather` values of GET /trees/<id>/model.
WMO_WEATHER = {
    0: ("clear", 0), 1: ("clear", 0), 2: ("partlyCloudy", 0), 3: ("cloudy", 0),
    45: ("fog", 0.7), 48: ("fog", 0.7),
    51: ("drizzle", 0.3), 56: ("drizzle", 0.3), 53: ("drizzle", 0.5),
    55: ("drizzle", 0.7), 57: ("drizzle", 0.7),
    61: ("rain", 0.45), 80: ("rain", 0.45),
    63: ("rain", 0.75), 66: ("rain", 0.75), 81: ("rain", 0.75),
    65: ("rain", 1), 67: ("rain", 1), 82: ("rain", 1),
    71: ("snow", 0.4), 77: ("snow", 0.4), 73: ("snow", 0.7),
    85: ("snow", 0.7), 75: ("snow", 1), 86: ("snow", 1),
    95: ("thunder", 0.8), 96: ("thunder", 1), 99: ("thunder", 1),
}


def current_munich_weather():
    response = requests.get(WEATHER_URL, params={
        "latitude": MUNICH_LATITUDE,
        "longitude": MUNICH_LONGITUDE,
        "current": "temperature_2m,weather_code,is_day,wind_speed_10m",
        "timezone": "GMT",
    }, timeout=5)
    response.raise_for_status()
    current = response.json()["current"]
    code = current["weather_code"]
    if type(code) is not int or code not in WMO_WEATHER:
        raise ValueError("Unknown weather code")
    temperature = current["temperature_2m"]
    wind = current["wind_speed_10m"]
    day = current["is_day"]
    if (type(temperature) not in (int, float) or not math.isfinite(temperature)
            or type(wind) not in (int, float) or not math.isfinite(wind) or wind < 0
            or type(day) is not int or day not in (0, 1)):
        raise ValueError("Invalid current weather")
    observed_at = datetime.fromisoformat(current["time"])
    if observed_at.tzinfo is None:
        observed_at = observed_at.replace(tzinfo=timezone.utc)
    kind, intensity = WMO_WEATHER[code]
    return {
        "location": "Munich",
        "kind": kind,
        "intensity": intensity,
        "temperature_c": temperature,
        "wind_speed_kmh": wind,
        "is_day": bool(day),
        "observed_at": observed_at.astimezone(timezone.utc).isoformat().replace("+00:00", "Z"),
        "weather_code": code,
        "source": "Open-Meteo",
    }


def cached_munich_weather():
    """current_munich_weather(), reused for CACHE_SECONDS."""
    max_age = current_app.config.get("WEATHER_CACHE_SECONDS", CACHE_SECONDS)
    with _cache_lock:
        if _cache["at"] is not None and time.monotonic() - _cache["at"] < max_age:
            return _cache["data"]
    data = current_munich_weather()
    with _cache_lock:
        _cache.update(at=time.monotonic(), data=data)
    return data


@bp.get("/weather")
def weather():
    try:
        data = cached_munich_weather()
    except (requests.RequestException, ValueError, KeyError, TypeError, OverflowError):
        current_app.logger.warning("Unable to retrieve valid Munich weather", exc_info=True)
        return {"error": "Weather information is temporarily unavailable"}, 502
    return data
