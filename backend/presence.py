"""Being at a tree: some things only work while you stand next to it.

Leaving a message or hanging something (a note, a thing, time) at a tree,
reading the messages and notes that wait there, and taking a gift all need
you within REACH_M metres of the tree. The app sends your position with
those requests: `lat` and `lon` in the JSON body, or as query parameters for
GET requests.

The position comes from the phone, so this is a check of what the app
reports, not proof. Trees without a known location (none in the real data)
can't be checked, so the rule doesn't apply to them.
"""

import math

from flask import abort, request

from db import haversine_m

REACH_M = 35


def user_position():
    """(lat, lon) the app sent with this request, or None."""
    data = request.get_json(silent=True)
    source = data if isinstance(data, dict) and "lat" in data else request.args
    try:
        lat, lon = float(source.get("lat")), float(source.get("lon"))
    except (TypeError, ValueError):
        return None
    if not (math.isfinite(lat) and math.isfinite(lon) and -90 <= lat <= 90
            and -180 <= lon <= 180):
        return None
    return lat, lon


def has_location(tree):
    return (tree.latitude is not None and tree.longitude is not None
            and math.isfinite(tree.latitude) and math.isfinite(tree.longitude))


def near(tree, position=None):
    """Whether the request's position is within REACH_M of `tree`."""
    if not has_location(tree):
        return True
    position = position or user_position()
    return position is not None and haversine_m(*position, tree.latitude,
                                                tree.longitude) <= REACH_M


def require_near(tree, doing):
    """403 unless the request's position is within REACH_M of `tree`."""
    if not near(tree):
        abort(403, f"Walk to the tree (within {REACH_M} m) to {doing}")
