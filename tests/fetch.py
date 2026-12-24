#!/usr/bin/env python3
"""下语音模型：两个下载源谁快用谁，断了换另一个接着下，内容不对就不用。每次只下原文件的前 4 MB。用法：fetch.py"""
import base64, hashlib, json, os, sys
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
src = os.path.expanduser("~/Library/Application Support/Dive/Ears/qwen3-asr-0.6b/mmproj.gguf"); N = 4 << 20; b = open(src, "rb").read(N); H, M = "huggingface", "modelscope"; T = os.path.expanduser("~/Library/Logs/Dive/test.jsonl"); ok = n = 0
Q = {"op": "fetch", "repo": "ggml-org/Qwen3-ASR-0.6B-GGUF", "file": "mmproj-Qwen3-ASR-0.6B-Q8_0.gguf", "size": N, "chunk": 512 << 10, "sum": hashlib.sha256(b).hexdigest()}
def run(name, want, **k):
    global ok, n
    at = os.path.getsize(T); r = call({**Q, **k}, 70); sw = open(T, "rb").read()[at:].count(b'"ears_place"'); good = r["installed"] == want and (want or r["note"] and "f" not in r["left"]); n += 1; ok += good
    print("✓" if good else "✗", name, f"{r['ms'] / 1000:.1f} 秒，换源 {sw} 次", r["note"], flush=True)
run("两边都通", True)
run("连不上 Hugging Face", True, down=[H])
run("连不上魔搭", True, down=[M])
run("下到三成，魔搭断了", True, later=[M])
run("下到三成，Hugging Face 断了", True, later=[H])
run("内容不对就不用", False, sum="0" * 64, size=N)
run("两边都连不上，说明白", False, down=[H, M])
print(f"{ok}/{n}")
