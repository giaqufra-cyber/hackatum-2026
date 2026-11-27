"""hackaTUM starter backend (FastAPI).

Run:  uvicorn main:app --reload --port 8000   (or `make api` from the repo root)
Docs: http://localhost:8000/docs  (auto-generated, handy to show judges the API)

Design rules for a hackathon backend:
- every endpoint returns realistic data even without the partner API (demo never breaks)
- secrets only in .env, never in git
- one file until it hurts; split later
"""

from __future__ import annotations

import math
import os
from pathlib import Path

from dotenv import load_dotenv
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel

load_dotenv(Path(__file__).with_name(".env"))

app = FastAPI(title="hackaTUM 2026 API", version="0.1.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # fine for a hackathon demo, not for production
    allow_methods=["*"],
    allow_headers=["*"],
)


# --------------------------------------------------------------------------- data
@app.get("/api/health")
def health() -> dict:
    return {"ok": True, "llm": _llm_provider() or "offline"}


@app.get("/api/kpis")
def kpis() -> list[dict]:
    # TODO: compute from the partner's data
    return [
        {"label": "Time saved per case", "value": 6.4, "unit": "min", "delta": 0.72},
        {"label": "Conversion", "value": 18.3, "unit": "%", "delta": 0.21},
        {"label": "Errors avoided / week", "value": 142, "delta": 0.35},
        {"label": "Est. yearly impact", "value": 1.8, "unit": "M€", "delta": 0.0},
    ]


@app.get("/api/timeseries")
def timeseries() -> list[dict]:
    out = []
    for i in range(14):
        base = 120 + round(math.sin(i / 2) * 12) + i * 2
        out.append({"t": f"Day {i + 1}", "baseline": base, "withUs": round(base * (0.55 - i * 0.012))})
    return out


@app.get("/api/places")
def places() -> list[dict]:
    return [
        {"name": "TUM Garching (hackaTUM)", "lat": 48.2625, "lng": 11.668, "score": 98},
        {"name": "Marienplatz", "lat": 48.1374, "lng": 11.5755, "score": 81},
        {"name": "Hauptbahnhof", "lat": 48.1402, "lng": 11.5586, "score": 64},
        {"name": "Olympiapark", "lat": 48.1731, "lng": 11.5466, "score": 72},
        {"name": "Ostbahnhof", "lat": 48.1275, "lng": 11.6047, "score": 55},
    ]


# --------------------------------------------------------------------------- AI
SYSTEM_PROMPT = (
    "You are the assistant inside our hackathon product. "
    "Answer in 2-4 short sentences, concrete and confident. "
    "TODO: describe the product, the partner's domain and the actions you can take."
)


class ChatMessage(BaseModel):
    role: str
    content: str


class ChatRequest(BaseModel):
    messages: list[ChatMessage]


def _llm_provider() -> str | None:
    if os.getenv("ANTHROPIC_API_KEY"):
        return "anthropic"
    if os.getenv("OPENAI_API_KEY"):
        return "openai"
    return None


@app.post("/api/chat")
def chat(req: ChatRequest) -> dict:
    msgs = [m.model_dump() for m in req.messages if m.role in ("user", "assistant")]
    # Most APIs want the conversation to start with a user turn.
    while msgs and msgs[0]["role"] != "user":
        msgs.pop(0)
    provider = _llm_provider()
    try:
        if provider == "anthropic":
            import anthropic

            client = anthropic.Anthropic()
            resp = client.messages.create(
                model=os.getenv("ANTHROPIC_MODEL", "claude-sonnet-5-5"),
                max_tokens=600,
                system=SYSTEM_PROMPT,
                messages=msgs,
            )
            return {"reply": "".join(b.text for b in resp.content if b.type == "text")}
        if provider == "openai":
            from openai import OpenAI

            client = OpenAI()
            resp = client.chat.completions.create(
                model=os.getenv("OPENAI_MODEL", "gpt-4o-mini"),
                messages=[{"role": "system", "content": SYSTEM_PROMPT}, *msgs],
            )
            return {"reply": resp.choices[0].message.content}
    except Exception as exc:  # demo must survive a failing API
        return {"reply": f"(LLM error, scripted fallback) {_scripted(msgs)} [{type(exc).__name__}]"}
    return {"reply": _scripted(msgs)}


def _scripted(msgs: list[dict]) -> str:
    """Offline answer: script the 2-3 questions you will ask live in the demo."""
    last = msgs[-1]["content"].lower() if msgs else ""
    if "how" in last or "come" in last:
        return "I analysed your last 14 days: step A causes 42% of the delay. I suggest automating it — want me to do it now?"
    if "yes" in last or "do it" in last or "sì" in last:
        return "Done. Step A is now automated: estimated saving 6.4 minutes per case, about 1.8 M€ per year."
    return "Got it. I checked your data and found 3 opportunities; the biggest saves 6.4 minutes per case."
