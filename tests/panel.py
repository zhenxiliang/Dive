#!/usr/bin/env python3
"""真的画布窗口长什么样：在桌面壁纸后面开一块，画的过程里截几张。不用模型，不碰主人的屏幕。图存在 $S/ink/panel-毫秒.jpg。"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from ctl import call
D = os.environ.get("S", "/tmp") + "/ink"; os.makedirs(D, exist_ok=True)
L = '''```svg screen
<svg viewBox="0 0 1600 900">
<circle id="a" cx="400" cy="450" r="200" fill="#ffd60a" stroke="#333" stroke-width="12"/>
<path d="M250 640 Q400 800 550 640" fill="none" stroke="#e02020" stroke-width="18" stroke-linecap="round"/>
<line x1="700" y1="450" x2="1300" y2="300" stroke="#1d6fe0" stroke-width="12" marker-end="arrow"/>
<text x="1300" y="260" font-size="80" text-anchor="middle" fill="#1d6fe0">箭头指这里</text>
<text x="1100" y="650" font-size="60" transform="rotate(-15 1100 650)" fill="#333">斜着写</text>
<rect x="900" y="700" width="300" height="90" rx="20" fill="skyblue" stroke="navy" stroke-width="6" stroke-dasharray="20 10"/>
</svg>
```'''.split("\n")
print(call({"op": "panel", "dir": D, "lines": L, "at": [int(a) for a in sys.argv[1:]] or [250, 700, 3000]}))
