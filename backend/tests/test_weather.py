"""Weather API contract and provider failure handling."""

import unittest
from unittest.mock import Mock, patch

import requests
from test_support import assert_test_database

from app import app
from auth import issue_token
from db import User, db
import weather
from weather import WMO_WEATHER


class WeatherTests(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        app.config["WEATHER_CACHE_SECONDS"] = 0  # every call asks the (mocked) provider
        with app.app_context():
            assert_test_database(db)
            user = User(username="weather-api-test", password_hash="unused")
            db.session.add(user)
            db.session.commit()
            self.user_id = user.id
            self.headers = {"Authorization": "Bearer " + issue_token(user)}
        self.client = app.test_client()
        self.current = {"weather_code": 2, "temperature_2m": 12.5, "wind_speed_10m": 8.2,
                        "is_day": 1, "time": "2026-11-28T12:00"}

    def tearDown(self):
        with app.app_context():
            db.session.delete(db.session.get(User, self.user_id))
            db.session.commit()

    def response(self, current):
        response = Mock()
        response.json.return_value = {"current": current}
        return response

    @patch("weather.requests.get")
    def test_current_weather_and_auth(self, get):
        get.return_value = self.response(self.current)
        self.assertEqual(self.client.get("/weather").status_code, 401)
        get.assert_not_called()
        response = self.client.get("/weather", headers=self.headers)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json, {
            "location": "Munich", "kind": "partlyCloudy", "intensity": 0,
            "temperature_c": 12.5, "wind_speed_kmh": 8.2, "is_day": True,
            "observed_at": "2026-11-28T12:00:00Z", "weather_code": 2,
            "source": "Open-Meteo",
        })
        self.assertEqual(get.call_args.kwargs["timeout"], 5)
        self.assertEqual(get.call_args.kwargs["params"]["timezone"], "GMT")

    @patch("weather.requests.get")
    def test_all_known_codes(self, get):
        for code, (kind, intensity) in WMO_WEATHER.items():
            with self.subTest(code=code):
                get.return_value = self.response({**self.current, "weather_code": code, "is_day": 0})
                result = self.client.get("/weather", headers=self.headers)
                self.assertEqual((result.json["kind"], result.json["intensity"], result.json["is_day"]),
                                 (kind, intensity, False))
        self.assertEqual({kind for kind, _ in WMO_WEATHER.values()},
                         {"clear", "partlyCloudy", "cloudy", "fog", "drizzle", "rain", "snow", "thunder"})

    @patch("weather.requests.get")
    def test_answers_are_reused_for_a_while(self, get):
        app.config["WEATHER_CACHE_SECONDS"] = 600
        weather._cache.update(at=None, data=None)
        try:
            get.return_value = self.response(self.current)
            for _ in range(3):
                self.assertEqual(self.client.get("/weather", headers=self.headers).status_code, 200)
            self.assertEqual(get.call_count, 1)
        finally:
            app.config["WEATHER_CACHE_SECONDS"] = 0
            weather._cache.update(at=None, data=None)

    @patch("weather.requests.get")
    def test_provider_failures(self, get):
        for value in (requests.Timeout(), requests.ConnectionError(), requests.HTTPError()):
            with self.subTest(error=type(value).__name__):
                get.side_effect = value
                self.assertEqual(self.client.get("/weather", headers=self.headers).status_code, 502)
        get.side_effect = None
        for current in ({}, {**self.current, "weather_code": 999},
                        {**self.current, "time": "invalid"}, {**self.current, "is_day": None},
                        {**self.current, "temperature_2m": float("nan")}):
            with self.subTest(current=current):
                get.return_value = self.response(current)
                response = self.client.get("/weather", headers=self.headers)
                self.assertEqual(response.status_code, 502)
                self.assertEqual(response.json, {"error": "Weather information is temporarily unavailable"})


if __name__ == "__main__":
    unittest.main()
