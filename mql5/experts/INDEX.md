# Expert Advisor index (Tokyo-London Handover trading system)

Every MQL5 expert and helper script of this system that exists on the research machine, deduplicated by SHA-256.
All copies here are **sources** (`.mq5`). No compiled `.ex5` binaries are committed (`.gitignore` excludes `*.ex5`).
Account labels only (`demo1k`, `demo100k`, `tester`, `wm`); no account numbers appear anywhere in this folder.

The current reference EA is [`../TokyoLondonHandover.mq5`](../TokyoLondonHandover.mq5) (sanitised live EA 1.06 since v1.4.0).

## Files in this folder

| File | EA / script | Version | Ran on (label) | Original SHA-256 | SHA-256 in repo (sanitised) | Sanitisation |
|---|---|---|---|---|---|---|
| `LondonBreakoutLive_v1.03.mq5` | LondonBreakoutLive (live EA) | 1.03 | demo1k (installed source in the demo1k terminal); tester (tester_backup copy, identical) | `4f16b3d4b16c7ee56989f24f63d637d5274575c7debe628d2024d067dd8470a7` | `f00849da4ce0501629b22ec0b3713bfcfc7a05c2e63df34e807bd2186ba88a90` | Same approach as the repo 1.05 copy: local path removed from header comment; supervisor/news helper wording neutralised; default `FilesDir`/`DIR` label `LB\\demo1k` -> `LB\\demo`; default `AccountLabel` `demo1k` -> `demo` with a note never to use account numbers; account login and server removed from `state.json` heartbeat, `halt.json` and the init log line (init now logs the demo flag). No logic change. |
| `LondonBreakoutLive_v1.04.mq5` | LondonBreakoutLive (live EA) | 1.04 | demo100k (backup before 1.05); tester (`LBv104` copy, identical) | `53baea48c4cdaf68326f95cdf9f8365e5d16f354346fa588557fce804d1271dc` | `5f92dbeb1192e9ea1783a9280fc859dc3c83846c9faa974950192ff71eaaa028` | Same as above. Result is identical to the repo's v1.1.0 EA 1.04 except the file-name line of the header comment. |
| `LondonBreakoutLive_v1.05.mq5` | LondonBreakoutLive (live EA) | 1.05 | demo100k (current live EA source) | `5108400d12341d681c8e31ff8efb61e9d8b08d302c0cb4d55353939ae8adce91` | `489f4c73854148a9f84d08247ec15aa5055eeede15663d6e673d1a8e22eec623` | Same as above. Result is identical to `../TokyoLondonHandover.mq5` except the file-name line of the header comment. |
| `LondonBreakoutLive_v1.06.mq5` | LondonBreakoutLive (live EA) | 1.06 | demo100k and demo1k (installed 17 Dec 2026, 18:21 and 18:27 Tehran, after review) | `188f09bcab60b1485b20384fca455b21b829201a88414d07ad394e3f0551957b` | `ad728628990e156edfaa53dd75f653904791c9c6124262b5174325bc3d827e5d` | Same as 1.05: local path and author tag removed from header comment; supervisor/news helper wording neutralised; default `FilesDir`/`DIR` label `LB\\demo1k` -> `LB\\demo`; default `AccountLabel` `demo1k` -> `demo` with a note never to use account numbers; account login and server removed from `state.json` heartbeat, `halt.json` and the init log line. No logic change. Identical to `../TokyoLondonHandover.mq5` except the file-name line of the header comment. |
| `TokyoLondonHandover_v1.03.mq5` | TokyoLondonHandover (repo reference EA) | 1.03 | repo only (released in v1.0.0, commit 0f31033; unchanged through v1.0.2) | `52dad6c24719fff13a3d0a7d7c232142cfdbc5721f6d4a5f5c28164f9075a88c` | `52dad6c24719fff13a3d0a7d7c232142cfdbc5721f6d4a5f5c28164f9075a88c` | None needed: already the sanitised repo copy (uses `TLH` folder/label names and does not write login or server). Kept for version history; differs from the live 1.03 by naming/labels and comment text. |
| `LBProbe_v1.00.mq5` | LBProbe (helper script, read-only broker/account spec probe, no trading) | 1.00 | demo100k (source in `live/probe` and the demo100k terminal Scripts) | `c7228c41c872c8c3e3e8a3c3f90c9b44858aae0250668391010fb91fed986ffe` | `224b2573b80f22c422c11db9909c7de04bf036eb6029a972b34dfea4b94b2f7b` | Output line no longer writes account login and server (now writes the demo flag); output folder `LB\\demo100k` -> `LB\\demo` in comment and `FileOpen`. No logic change. |
| `LBProbe_v1.00_pre_syncwait.mq5` | LBProbe (earlier build, before the wait-for-account-sync loop was added) | 1.00 | wm (abandoned WM Markets terminal) | `e340d5c60fd9d4c730488d9bca0d5e2ae4cca10bca3522593c9a02e2cd06415c` | `a2f817200f1923faa33b99fc387cc267425194287c6086b2a54178cd01dfee05` | Same as LBProbe_v1.00. |

## Related files not duplicated here

| File | Version | Original SHA-256 | Note |
|---|---|---|---|
| `../TokyoLondonHandover.mq5` (current) | 1.06 | live source `188f09bcab60b1485b20384fca455b21b829201a88414d07ad394e3f0551957b` | Repo copy SHA-256 `e0a3d38f6a7499a2d207e1a07b1071e3f4f2876de1c30148b4f39f6f4fd0dd7e`; updated in v1.4.0. |
| `../TokyoLondonHandover.mq5` at v1.2.0-v1.3.0 | 1.05 | live source `5108400d12341d681c8e31ff8efb61e9d8b08d302c0cb4d55353939ae8adce91` | Repo copy SHA-256 `b65a741b7d3f3671a2c68e09a45c71323b3b436c2cc48fc08ba525a7dc8c0b26`; identical to `LondonBreakoutLive_v1.05.mq5` except the header file-name line. Recover with `git show v1.3.0:mql5/TokyoLondonHandover.mq5`. |
| repo EA at v1.1.0 (commit 6c52e1e) | 1.04 | live source `53baea48c4cdaf68326f95cdf9f8365e5d16f354346fa588557fce804d1271dc` | Repo copy SHA-256 `7f7b1daf569a988ce09d496dcc7c4a34e54b6f725c1b952f19eafe044a5a4871`; identical to `LondonBreakoutLive_v1.04.mq5` except the header file-name line, so not duplicated. Recover with `git show 6c52e1e:mql5/TokyoLondonHandover.mq5`. |

## Not included

- Compiled `.ex5` binaries of the EA and probe (in the terminals and backups): sources are preferred, and `.ex5` is gitignored.
- No EA sources with version 1.00, 1.01 or 1.02 exist on the machine; the earliest EA source is 1.03. (`live/old_v101/` holds old instance state files, not EA source.)
- `TradingRiskProbe.mq5` belongs to a different project and is not part of this system.
