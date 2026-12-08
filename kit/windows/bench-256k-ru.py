#!/usr/bin/env python3
"""Verify 256K context Needle-in-a-Haystack + decode speed + Russian zero-Hanzi quality on Qwen4-35B-A3B."""
import argparse
import glob
import json
import os
import re
import time
import urllib.request


def call_chat(url: str, model: str, messages, max_tokens=256, temp=0.0, effort=None, timeout=900):
    body = {
        "model": model,
        "messages": messages,
        "max_tokens": max_tokens,
        "temperature": temp,
        "stream": True,
        "stream_options": {"include_usage": True},
    }
    if effort:
        body["reasoning_effort"] = effort
    else:
        body["reasoning_effort"] = "none"
        body["chat_template_kwargs"] = {"enable_thinking": False}
    req = urllib.request.Request(
        url.rstrip("/") + "/v1/chat/completions",
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    )
    t0 = time.perf_counter()
    first = last = None
    out_text, out_reason = [], []
    usage, timings = {}, {}
    with urllib.request.urlopen(req, timeout=timeout) as r:
        for raw in r:
            s = raw.decode("utf-8", "replace").strip()
            if not s.startswith("data:"):
                continue
            d = s[5:].strip()
            if d == "[DONE]":
                break
            ev = json.loads(d)
            if ev.get("usage"):
                usage = ev["usage"]
            if ev.get("timings"):
                timings = ev["timings"]
            for ch in ev.get("choices") or []:
                dl = ch.get("delta") or {}
                c = dl.get("content") or ""
                rc = dl.get("reasoning_content") or dl.get("reasoning") or ""
                if c:
                    out_text.append(c)
                if rc:
                    out_reason.append(rc)
                if c or rc:
                    now = time.perf_counter()
                    first = first or now
                    last = now
    end = time.perf_counter()
    ptok = usage.get("prompt_tokens") or timings.get("prompt_n") or 0
    ctok = usage.get("completion_tokens") or timings.get("predicted_n") or 0
    ttft = (first or end) - t0
    span = (last - first) if (first and last and last > first) else 0.0
    dec_tps = (ctok - 1) / span if (span > 0 and ctok > 1) else 0.0
    srv_tps = timings.get("predicted_per_second") or dec_tps
    pp_tps = timings.get("prompt_per_second") or (ptok / ttft if ttft > 0 else 0.0)
    dn = timings.get("draft_n") or 0
    da = timings.get("draft_n_accepted") or 0
    acc = (100.0 * da / dn) if dn else 0.0
    return {
        "ptok": ptok,
        "ctok": ctok,
        "ttft_s": round(ttft, 2),
        "pp_tps": round(pp_tps, 1),
        "dec_tps": round(dec_tps, 1),
        "srv_tps": round(srv_tps, 1),
        "acc": round(acc, 1),
        "text": "".join(out_text),
        "reason": "".join(out_reason),
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", default="http://127.0.0.1:8080")
    ap.add_argument("--target-tokens", type=int, default=245000)
    ap.add_argument("--skip-256k", action="store_true")
    args = ap.parse_args()

    model = json.load(urllib.request.urlopen(args.url.rstrip("/") + "/v1/models", timeout=30))["data"][0]["id"]
    print(f"Model: {model}", flush=True)

    ru = call_chat(
        args.url, model,
        [{"role": "user", "content": "Напиши подробное техническое объяснение на русском языке (около 300 слов) о том, как работает разреженное внимание QSA и кэширование экспертов MoE на видеокарте с 16 ГБ VRAM."}],
        max_tokens=500, temp=0.6,
    )
    hanzi = re.findall(r"[\u4e00-\u9fff]", ru["text"])
    print(f"[RU prose] {ru['ctok']} tok | dec={ru['dec_tps']} t/s (srv={ru['srv_tps']}, acc={ru['acc']}%) | hanzi_leaks={len(hanzi)}", flush=True)

    code = call_chat(
        args.url, model,
        [{"role": "user", "content": "Write a complete C++20 lock-free SPSC ring buffer header with cache-line padding, acquire/release memory ordering, and unit tests."}],
        max_tokens=512, temp=0.0,
    )
    print(f"[Code]     {code['ctok']} tok | dec={code['dec_tps']} t/s (srv={code['srv_tps']}, acc={code['acc']}%)", flush=True)

    think = call_chat(
        args.url, model,
        [{"role": "user", "content": "A farmer has chickens and rabbits. There are 35 heads and 94 legs in total. Then 5 animals escape and the remaining animals have 80 legs. How many chickens and how many rabbits escaped? Give final line as ANSWER: c,r"}],
        max_tokens=1500, temp=0.0, effort="high",
    )
    ans = [ln.strip() for ln in think["text"].splitlines() if "ANSWER" in ln]
    print(f"[Think]    {think['ctok']} tok | dec={think['dec_tps']} t/s (srv={think['srv_tps']}, acc={think['acc']}%) | ans={ans[-1:] if ans else ''}", flush=True)

    if args.skip_256k:
        return

    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    src_dir = os.path.join(repo_root, "src")
    src_files = sorted(
        glob.glob(os.path.join(src_dir, "**", "*.cpp"), recursive=True)
        + glob.glob(os.path.join(src_dir, "**", "*.cu"), recursive=True)
    )
    corpus = []
    for p in src_files:
        try:
            corpus.append(f"// FILE: {os.path.basename(p)}\n" + open(p, errors="replace").read())
        except OSError:
            pass
    base_text = "\n\n".join(corpus) or ("// synthetic code block\nint f(int x) { return x * 2 + 1; }\n" * 2000)

    target_chars = int(args.target_tokens * 3.4)
    needle = "\n// SECRET_CALIBRATION_TOKEN_ALPHA: The launch code for Project Rhyolite-5060Ti is COBALT-7491-NEBULA.\n"
    buf = base_text
    rep = 1
    while len(buf) < target_chars:
        buf += f"\n// === ARCHIVE SHARD {rep} ===\n" + base_text
        rep += 1
    buf = buf[:target_chars]
    mid = len(buf) // 2
    nl = buf.find("\n", mid)
    if nl == -1:
        nl = mid
    big_prompt = buf[:nl] + needle + buf[nl:] + "\n\nQuestion 1: Find the exact SECRET_CALIBRATION_TOKEN_ALPHA launch code mentioned in the middle of the archive above, and write a detailed 250-word technical summary of the architecture files you read."

    print(f"Sending ~{args.target_tokens} token NIAH prompt ({len(big_prompt)/1e6:.2f} MB)...", flush=True)
    r256 = call_chat(args.url, model, [{"role": "user", "content": big_prompt}], max_tokens=384, temp=0.0, timeout=900)
    ok_needle = "COBALT-7491-NEBULA" in r256["text"]
    print(f"[256K NIAH] ptok={r256['ptok']} | ttft={r256['ttft_s']}s ({r256['pp_tps']} t/s pp) | ctok={r256['ctok']} | dec={r256['dec_tps']} t/s (srv={r256['srv_tps']}, acc={r256['acc']}%) | needle_exact={ok_needle}", flush=True)

    turn2 = call_chat(
        args.url, model,
        [
            {"role": "user", "content": big_prompt},
            {"role": "assistant", "content": r256["text"]},
            {"role": "user", "content": "Now write a complete C++20 helper class `ExpertCacheStats` with rolling EWMA hit-rate tracking, miss-latency histogram buckets, and JSON serialization, matching the codebase style above."},
        ],
        max_tokens=512, temp=0.0, timeout=600,
    )
    print(f"[256K Turn2 Code] ptok={turn2['ptok']} | ttft={turn2['ttft_s']}s | ctok={turn2['ctok']} | dec={turn2['dec_tps']} t/s (srv={turn2['srv_tps']}, acc={turn2['acc']}%)", flush=True)

    turn3 = call_chat(
        args.url, model,
        [
            {"role": "user", "content": big_prompt},
            {"role": "assistant", "content": r256["text"]},
            {"role": "user", "content": "Now write a complete C++20 helper class `ExpertCacheStats` with rolling EWMA hit-rate tracking, miss-latency histogram buckets, and JSON serialization, matching the codebase style above."},
            {"role": "assistant", "content": turn2["text"]},
            {"role": "user", "content": "Now add thread-safe snapshot merging (`merge_from`) and a unit test suite covering edge cases (zero samples, overflow, concurrent readers) in C++20."},
        ],
        max_tokens=512, temp=0.0, timeout=600,
    )
    print(f"[256K Turn3 Code] ptok={turn3['ptok']} | ttft={turn3['ttft_s']}s | ctok={turn3['ctok']} | dec={turn3['dec_tps']} t/s (srv={turn3['srv_tps']}, acc={turn3['acc']}%)", flush=True)


if __name__ == "__main__":
    main()
