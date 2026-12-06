"""Tiny support-triage agent. One tool, one model call, structured logs, Prometheus metrics, OpenTelemetry traces.

Two ways to reach the model, chosen by environment variable:
  - default: google-genai SDK straight to Vertex AI, authenticated by Workload Identity (no keys).
  - GATEWAY_URL set: OpenAI-compatible call to agentgateway, which holds the Vertex credentials and policies.
"""
import json, logging, os, sys, time, urllib.request, uuid
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from prometheus_client import Counter, Gauge, Histogram, make_asgi_app

PROJECT = os.getenv("GOOGLE_CLOUD_PROJECT", "")
LOCATION = os.getenv("GOOGLE_CLOUD_LOCATION", "global")   # newer Gemini models are served from the global endpoint
MODEL = os.getenv("MODEL_NAME", "gemini-3.8-flash")        # set MODEL_NAME to change it, no rebuild needed
GATEWAY_URL = os.getenv("GATEWAY_URL", "")                 # e.g. http://agentgateway-proxy.agentgateway-system.svc/v1/chat/completions
MOCK = os.getenv("MOCK_LLM", "0") == "1"                   # lets you test locally without Google Cloud
OTEL = os.getenv("OTEL_ENABLED", "0") == "1"
if not PROJECT and not MOCK:
    # On GKE the metadata server knows the project, so the manifests in Git carry no project ID at all.
    import google.auth, google.auth.exceptions
    try:
        PROJECT = google.auth.default()[1] or ""
    except google.auth.exceptions.DefaultCredentialsError:
        PROJECT = ""
# urlopen also accepts file:// and other schemes. Refuse to start unless the gateway URL is plain HTTP(S).
if GATEWAY_URL and not GATEWAY_URL.lower().startswith(("http://", "https://")):
    sys.exit(f"GATEWAY_URL must start with http:// or https://, got {GATEWAY_URL!r}")

# ---- OpenTelemetry: spans go straight to Cloud Trace using the pod's Workload Identity ----
tracer = None
if OTEL:
    from opentelemetry import trace
    from opentelemetry.sdk.trace import TracerProvider
    from opentelemetry.sdk.trace.export import BatchSpanProcessor
    from opentelemetry.exporter.cloud_trace import CloudTraceSpanExporter
    from opentelemetry.sdk.resources import Resource
    provider = TracerProvider(resource=Resource.create({"service.name": "triage-agent"}))
    provider.add_span_processor(BatchSpanProcessor(CloudTraceSpanExporter(project_id=PROJECT)))
    trace.set_tracer_provider(provider)
    tracer = trace.get_tracer("triage-agent")


class _Span:  # no-op stand-in so the code below has no if/else around every span
    def __enter__(self): return self
    def __exit__(self, *a): return False
    def set_attribute(self, *a): pass


def span(name):
    return tracer.start_as_current_span(name) if tracer else _Span()


def trace_fields():
    """Adds the Cloud Trace id to each log line, so Logs Explorer links a log to its trace."""
    if not tracer:
        return {}
    ctx = trace.get_current_span().get_span_context()
    if not ctx.is_valid:
        return {}
    return {"logging.googleapis.com/trace": f"projects/{PROJECT}/traces/{ctx.trace_id:032x}",
            "logging.googleapis.com/spanId": f"{ctx.span_id:016x}"}


class JsonFmt(logging.Formatter):  # Cloud Logging reads "severity" and "message" from JSON on stdout
    def format(self, r):
        d = {"severity": r.levelname, "message": r.getMessage()}
        d.update(getattr(r, "extra_fields", {}))
        return json.dumps(d)


h = logging.StreamHandler(sys.stdout); h.setFormatter(JsonFmt())
log = logging.getLogger("agent"); log.addHandler(h); log.setLevel(logging.INFO)

REQS = Counter("agent_requests_total", "Agent requests", ["status"])
LAT = Histogram("agent_request_seconds", "End-to-end latency", buckets=(.25, .5, 1, 2, 4, 8, 16))
TOK = Counter("agent_tokens_total", "Tokens used", ["kind"])
TOOLS = Counter("agent_tool_calls_total", "Tool calls", ["tool"])
INFLIGHT = Gauge("agent_inflight_requests", "Requests being handled right now (the KEDA scaling signal)")

app = FastAPI()
app.mount("/metrics", make_asgi_app())
if OTEL:
    from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor
    FastAPIInstrumentor.instrument_app(app, excluded_urls="healthz,metrics")


def lookup_order(order_id: str) -> dict:  # the one "tool": fake order system
    with span("tool.lookup_order") as s:
        s.set_attribute("order.id", order_id)
        TOOLS.labels("lookup_order").inc()
        return {"order_id": order_id, "status": "shipped", "eta_days": 2}


_client = None
def client():
    global _client
    if _client is None:
        from google import genai
        _client = genai.Client(vertexai=True, project=PROJECT, location=LOCATION)
    return _client


def call_model(prompt: str):
    """Returns (text, tokens_in, tokens_out)."""
    if MOCK:
        return f"[mock] {prompt[:60]}", 10, 12
    if GATEWAY_URL:
        body = json.dumps({"model": MODEL, "messages": [{"role": "user", "content": prompt}]}).encode()
        req = urllib.request.Request(GATEWAY_URL, data=body, headers={"Content-Type": "application/json"})
        # B310 reviewed: GATEWAY_URL is checked at startup to be http:// or https:// only
        with urllib.request.urlopen(req, timeout=60) as resp:  # nosec B310
            j = json.loads(resp.read())
        return j["choices"][0]["message"]["content"], j["usage"]["prompt_tokens"], j["usage"]["completion_tokens"]
    r = client().models.generate_content(model=MODEL, contents=prompt)
    u = r.usage_metadata
    return r.text, u.prompt_token_count, u.candidates_token_count


class Ask(BaseModel):
    question: str


@app.get("/healthz")
def healthz(): return {"ok": True}


@app.post("/ask")
def ask(body: Ask):
    rid = str(uuid.uuid4())[:8]; t0 = time.time()
    INFLIGHT.inc()
    try:
        facts = lookup_order("A-1001") if "order" in body.question.lower() else {}
        prompt = f"You are a support agent. Facts: {facts}\nCustomer: {body.question}\nReply in two sentences."
        with span("llm.generate") as s:
            s.set_attribute("llm.model", MODEL)
            text, tin, tout = call_model(prompt)
            s.set_attribute("llm.tokens_in", tin); s.set_attribute("llm.tokens_out", tout)
        TOK.labels("input").inc(tin); TOK.labels("output").inc(tout)
        dt = time.time() - t0; LAT.observe(dt); REQS.labels("ok").inc()
        log.info("request ok", extra={"extra_fields": {"request_id": rid, "model": MODEL, "latency_s": round(dt, 2),
                                                        "tokens_in": tin, "tokens_out": tout, **trace_fields()}})
        return {"answer": text, "request_id": rid}
    except Exception as e:
        LAT.observe(time.time() - t0); REQS.labels("error").inc()
        log.error("request failed", extra={"extra_fields": {"request_id": rid, "model": MODEL, "error_type": type(e).__name__,
                                                             "error": str(e)[:400], **trace_fields()}})
        raise HTTPException(status_code=502, detail="model call failed")
    finally:
        INFLIGHT.dec()
