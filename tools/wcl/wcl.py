"""Warcraft Logs v2 GraphQL client for Equip This!'s offline data pipeline (6.0 M5).

The access token is read from the file named by WCL_TOKEN_FILE (a JSON file with "access_token",
as Warcraft Logs' OAuth client-credentials flow returns it). It's never printed, logged or written
anywhere else, and never ships with the addon. Requests are self-throttled: Warcraft Logs gives a
key a budget of points an hour; past BUDGET (default 900) we wait for the reset, and a 429 waits
for its Retry-After.
"""
import json, os, subprocess, sys, tempfile, time

HOST = os.environ.get("WCL_HOST", "forever.warcraftlogs.com")
BUDGET = int(os.environ.get("BUDGET", "900"))


def _token():
    path = os.environ.get("WCL_TOKEN_FILE")
    if not path:
        sys.exit("WCL_TOKEN_FILE isn't set: the path of a JSON file with your Warcraft Logs access_token")
    return json.load(open(path))["access_token"]


_TOK = None
_HDR = os.path.join(tempfile.gettempdir(), "wcl_headers.txt")


def query(q, variables=None):
    """One GraphQL request; returns its "data" (None after 30 failed tries). Errors are printed."""
    global _TOK
    _TOK = _TOK or _token()
    body = json.dumps({"query": q, "variables": variables or {}})
    for _ in range(30):
        # (the token goes in through a config on stdin's sibling: never on the command line)
        cfg = 'header = "Authorization: Bearer %s"\n' % _TOK
        with tempfile.NamedTemporaryFile("w", delete=False, suffix=".cfg") as cf:
            cf.write(cfg)
            cfgpath = cf.name
        try:
            r = subprocess.run(["curl", "-sS", "-m", "180", "-D", _HDR, "-K", cfgpath, "-H", "Content-Type: application/json",
                                "--data-binary", "@-", "https://%s/api/v2/client" % HOST], input=body.encode(), capture_output=True)
        finally:
            os.remove(cfgpath)
        try:
            d = json.loads(r.stdout or b"{}")
        except ValueError:
            d = {}
        if d.get("status") == 429 or (not d and b"429" in (r.stdout or b"")):
            wait = 600
            for line in open(_HDR, errors="ignore"):
                if line.lower().startswith("retry-after:"):
                    wait = int(line.split(":", 1)[1].strip()) + 15
            print("429: waiting %ds" % wait, flush=True)
            time.sleep(wait)
            continue
        if not d:
            print("empty reply, retrying", r.stderr[-200:], flush=True)
            time.sleep(20)
            continue
        if d.get("errors"):
            print("ERR", json.dumps(d["errors"])[:300], flush=True)
        return d.get("data")
    return None


def budget():
    """Points spent this hour; waits for the reset when past BUDGET."""
    r = ((query("{ rateLimitData { pointsSpentThisHour pointsResetIn limitPerHour } }") or {}).get("rateLimitData")) or {}
    spent = r.get("pointsSpentThisHour", 0)
    if spent > BUDGET:
        w = r.get("pointsResetIn", 600) + 10
        print("budget: %s spent, waiting %ds" % (spent, w), flush=True)
        time.sleep(w)
    return r
