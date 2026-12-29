"""A small fake Home Assistant server, to test the plugin without real devices."""

import argparse
import json
import logging
import math
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any
from urllib.parse import parse_qs, unquote, urlsplit

LOGGER: logging.Logger = logging.getLogger("mock_ha")
TOKEN: str = "test-token"
State = dict[str, Any]


def make_state(entity_id: str, state: str, name: str, **attributes: Any) -> State:
    """
    Builds a state object like the ones of Home Assistant.

    Args :
    entity_id (str): the entity id.
    state (str): the state.
    name (str): the friendly name.
    attributes (Any): the other attributes.

    Return :
    The state object (State)
    """
    return {"entity_id": entity_id, "state": state, "attributes": {"friendly_name": name, **attributes}}


STATES: dict[str, State] = {
    entity["entity_id"]: entity
    for entity in [
        make_state("light.desk", "on", "Desk lamp", brightness=128, supported_color_modes=["color_temp"],
                   color_temp_kelvin=3000, min_color_temp_kelvin=2200, max_color_temp_kelvin=6500),
        make_state("switch.coffee", "off", "Coffee machine"),
        make_state("sensor.temperature", "21.5", "Living room", device_class="temperature", unit_of_measurement="°C"),
        make_state("sensor.power", "120", "Power", device_class="power", state_class="measurement",
                   unit_of_measurement="W"),
        make_state("sensor.energy", "4.8", "Energy", device_class="energy", state_class="total_increasing",
                   unit_of_measurement="kWh"),
        make_state("sensor.no_history", "42", "No history", unit_of_measurement="%"),
        make_state("binary_sensor.door", "off", "Front door", device_class="door"),
        make_state("cover.blinds", "open", "Blinds", current_position=60, supported_features=15),
        make_state("climate.heating", "heat", "Heating", temperature=20.5, current_temperature=19.8, min_temp=7,
                   max_temp=30, target_temp_step=0.5, hvac_modes=["off", "heat", "auto"], supported_features=1),
        make_state("media_player.radio", "playing", "Radio", volume_level=0.4, media_title="Morning show",
                   supported_features=16384 | 1 | 4 | 16 | 32),
        make_state("scene.movie", "unknown", "Movie night"),
        make_state("input_number.level", "5", "Level", min=0, max=10, step=0.5),
        make_state("light.broken", "unavailable", "Broken lamp"),
        make_state("lock.door", "locked", "Front lock"),
    ]
}


def make_history(entity_id: str, start: datetime, end: datetime) -> list[State]:
    """
    Invents the past of a sensor, one state every 10 minutes at most.

    Args :
    entity_id (str): the entity id.
    start (datetime): the start of the period.
    end (datetime): the end of the period.

    Return :
    The states in time order, empty when the entity has no history (list[State])
    """
    step: timedelta = timedelta(minutes=10)
    count: int = int((end - start) / step)
    values: list[str] = []
    for index in range(count):
        hours: float = index / 6
        if entity_id == "sensor.temperature":
            # The sensor is lost for an hour
            values.append("unavailable" if 8 <= hours < 9 else str(round(20.5 + 1.5 * math.sin(hours / 4), 1)))
        elif entity_id == "sensor.power":
            values.append("2100" if index % 40 in (5, 6) else str(120 + index % 7 * 5))
        elif entity_id == "sensor.energy":
            # The meter starts again from zero after 12 hours
            values.append(str(round(100 + hours * 0.3 if hours < 12 else (hours - 12) * 0.4, 2)))
        elif entity_id == "binary_sensor.door":
            values.append("on" if index % 30 in (3, 4) else "off")
    history: list[State] = []
    for index, value in enumerate(values):
        # Home Assistant only stores changes
        if not history or history[-1]["state"] != value:
            history.append({"state": value, "last_changed": (start + index * step).isoformat()})
    if history:
        # The first state began before the period, and the last one is the current state
        history[0]["last_changed"] = (start - timedelta(hours=1)).isoformat()
        history.append({"state": STATES[entity_id]["state"], "last_changed": (end - timedelta(minutes=5)).isoformat()})
    return history


def apply_service(service: str, data: dict[str, Any]) -> None:
    """
    Changes a state the way a service would.

    Args :
    service (str): the service, such as "light.turn_on".
    data (dict[str, Any]): the service data, with an entity_id.
    """
    entity: State = STATES[data["entity_id"]]
    attributes: dict[str, Any] = entity["attributes"]
    domain, name = service.split(".")
    if name in ("turn_on", "turn_off") and domain != "scene":
        entity["state"] = name.removeprefix("turn_")
    if "brightness_pct" in data:
        attributes["brightness"] = round(data["brightness_pct"] * 2.55)
    for source, target in {"color_temp_kelvin": "color_temp_kelvin", "volume_level": "volume_level",
                           "temperature": "temperature", "position": "current_position"}.items():
        if source in data:
            attributes[target] = data[source]
    if name == "set_cover_position":
        entity["state"] = "open" if data["position"] > 0 else "closed"
    elif name in ("open_cover", "close_cover"):
        attributes["current_position"] = 100 if name == "open_cover" else 0
        entity["state"] = "open" if name == "open_cover" else "closed"
    elif name == "set_hvac_mode":
        entity["state"] = data["hvac_mode"]
    elif name == "media_play_pause":
        entity["state"] = "paused" if entity["state"] == "playing" else "playing"
    elif name == "set_value":
        entity["state"] = str(data["value"])


class Handler(BaseHTTPRequestHandler):
    """Answers the part of the REST API that the plugin uses."""

    def reply(self, status: int, body: Any) -> None:
        """
        Sends a JSON answer.

        Args :
        status (int): the HTTP status.
        body (Any): the data to send.
        """
        payload: bytes = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def allowed(self) -> bool:
        """
        Checks the token, and answers 401 when it is wrong.

        Return :
        True when the request may go on (bool)
        """
        if self.headers.get("Authorization") == f"Bearer {TOKEN}":
            return True
        self.reply(401, {"message": "Unauthorized"})
        return False

    def do_GET(self) -> None:
        """Answers the status and state requests."""
        if not self.allowed():
            return
        if self.path == "/api/":
            self.reply(200, {"message": "API running."})
        elif self.path == "/api/states":
            self.reply(200, list(STATES.values()))
        elif self.path.startswith("/api/history/period/"):
            self.reply_history()
        elif (entity_id := self.path.removeprefix("/api/states/")) in STATES:
            self.reply(200, STATES[entity_id])
        else:
            self.reply(404, {"message": "Entity not found."})

    def reply_history(self) -> None:
        """Answers a history request for one entity."""
        url = urlsplit(self.path)
        try:
            query: dict[str, list[str]] = parse_qs(url.query)
            start: datetime = datetime.fromisoformat(unquote(url.path.removeprefix("/api/history/period/")))
            end: datetime = datetime.fromisoformat(query["end_time"][0]) if "end_time" in query else datetime.now(timezone.utc)
            history: list[State] = make_history(query["filter_entity_id"][0], start, end)
        except (KeyError, ValueError):
            LOGGER.exception("Bad history request on %s", self.path)
            self.reply(400, {"message": "Bad request"})
            return
        self.reply(200, [history] if history else [])

    def do_POST(self) -> None:
        """Runs a service."""
        body: bytes = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if not self.allowed():
            return
        try:
            data: dict[str, Any] = json.loads(body)
            service: str = self.path.removeprefix("/api/services/").replace("/", ".")
            LOGGER.info("service %s %s", service, data)
            apply_service(service, data)
        except (KeyError, ValueError):
            LOGGER.exception("Bad service call on %s", self.path)
            self.reply(400, {"message": "Bad request"})
            return
        self.reply(200, [STATES[data["entity_id"]]])

    def log_message(self, format: str, *args: Any) -> None:
        """
        Sends the request log to the logging module.

        Args :
        format (str): the message format.
        args (Any): the values of the message.
        """
        LOGGER.info(format, *args)


def main() -> None:
    """Starts the server."""
    parser: argparse.ArgumentParser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8123)
    port: int = parser.parse_args().port
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    LOGGER.info("Listening on http://127.0.0.1:%d with the token %s", port, TOKEN)
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()


if __name__ == "__main__":
    main()
