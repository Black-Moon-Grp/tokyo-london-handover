# Running MetaTrader 5 on Ubuntu 24.04 (Wine + Xvfb + systemd)

This guide lists the exact commands used to run the two demo MT5 terminals for the EA in [mql5/](../mql5/) on a headless
Ubuntu 24.04 LTS x86_64 VPS (2 vCPU, 4 GB RAM, 2 GB swap). Everything runs as root except the terminals themselves,
which run as an unprivileged user \`box\`.

Placeholders: \`<VPS_IP>\`, \`<ACCOUNT_NUMBER>\`, \`<MT5_PASSWORD>\`, \`<BROKER_SERVER>\`, \`<SSH_KEY>\`.
**Never commit real values. Demo accounts only.**

Layout used below:

| Path | What |
|---|---|
| \`/workspace/wine-mt5/prefix\` | Wine prefix 1, standard install \`C:\Program Files\MetaTrader 5\` (instance \`demo1k\`) |
| \`/workspace/wine-mt5/prefix100k\` | Wine prefix 2, portable install \`C:\Program Files\MT5_demo100k\` (instance \`demo100k\`) |
| \`/workspace/trading-research/live/<instance>/\` | \`instance.conf\`, \`startup.ini\`, \`state.json\`, logs, \`STOP\` flag |
| \`/opt/mt5/scripts/\` | \`run_mt5.sh\`, \`stop_mt5.sh\`, \`mt5_tick.sh\` |
| \`/etc/systemd/system/\` | \`mt5-demo1k.service\`, \`mt5-demo100k.service\`, \`mt5-tick.service\`, \`mt5-tick.timer\` |

## 0. SSH access (from your workstation)

```bash
ssh-keygen -t ed25519 -f ~/.ssh/<SSH_KEY> -N ""
ssh-copy-id -i ~/.ssh/<SSH_KEY>.pub root@<VPS_IP>
chmod 600 ~/.ssh/<SSH_KEY>
ssh -i ~/.ssh/<SSH_KEY> -o IdentitiesOnly=yes root@<VPS_IP>
```

## 1. Base packages, 32-bit architecture, WineHQ, swap

```bash
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
dpkg --add-architecture i386

# WineHQ repository (Ubuntu 24.04 = noble)
apt-get install -y --no-install-recommends ca-certificates wget
mkdir -pm755 /etc/apt/keyrings
wget -q -O /etc/apt/keyrings/winehq-archive.key https://dl.winehq.org/wine-builds/winehq.key
wget -q -NP /etc/apt/sources.list.d/ https://dl.winehq.org/wine-builds/ubuntu/dists/noble/winehq-noble.sources
apt-get update -y

# Wine + headless X + tools
apt-get install -y --install-recommends winehq-stable
apt-get install -y xvfb x11-utils cabextract winetricks fonts-liberation curl wget rsync tmux htop python3
wine --version        # tested: wine-11.0

# 2 GB swap (MT5 x2 under Wine on 4 GB RAM)
if ! swapon --show | grep -q .; then
  fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048
  chmod 600 /swapfile
  mkswap /swapfile && swapon /swapfile
  grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi
swapon --show

# unprivileged user that runs the terminals
id box 2>/dev/null || useradd -m -s /bin/bash box
mkdir -p /workspace/wine-mt5 /workspace/trading-research/live/{demo1k,demo100k} /opt/mt5/scripts
chown -R box:box /workspace
```

Tip: the original install script wraps every step in a checkpoint (\`touch /root/vps_setup_state/<step>.done\`) so a
failed run resumes instead of starting over.

## 2. Xvfb (virtual display)

MT5 is a GUI app; it needs an X display even when nobody looks at it. One display per instance:

```bash
Xvfb :99 -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 &   # demo1k
Xvfb :98 -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 &   # demo100k
# stale lock after a crash:  rm -f /tmp/.X99-lock /tmp/.X11-unix/X99
```

The \`run_mt5.sh\` script in section 6 starts Xvfb automatically, so this is only needed for manual tests.

## 3. wine-mono 10.4.1 offline (avoids the hanging GUI installer)

On a fresh prefix, \`wineboot\` pops up the "Wine Mono Installer" dialog. On a headless display nobody can click it and
\`wineboot\` hangs forever. Install Mono system-wide first, then Wine finds it and never asks:

```bash
cd /tmp
wget https://dl.winehq.org/wine/wine-mono/10.4.1/wine-mono-10.4.1-x86.tar.xz
mkdir -p /usr/share/wine/mono
tar -C /usr/share/wine/mono -xJf wine-mono-10.4.1-x86.tar.xz
ls /usr/share/wine/mono        # -> wine-mono-10.4.1
```

(Alternative: \`wine msiexec /i wine-mono-10.4.1-x86.msi /qn\` inside an existing prefix.)
Gecko is not needed by MT5; skip it with \`WINEDLLOVERRIDES="mscoree=;mshtml="\` only if you do not install Mono.

## 4. Create the Wine prefixes (as user box)

```bash
su - box
export WINEARCH=win64 WINEDEBUG=-all
for P in prefix prefix100k; do
  export WINEPREFIX=/workspace/wine-mt5/$P DISPLAY=:99
  timeout 600 wineboot -i            # must finish in ~1 min; if it hangs, see section 3
  timeout 60 wine cmd /c echo WINE_OK
  wineserver -k
done
ls /workspace/wine-mt5/prefix/drive_c/windows/syswow64/kernel32.dll
```

## 5. Install MT5 and set up two isolated instances

### 5a. Normal install (if the CDN works from your server)

```bash
export WINEPREFIX=/workspace/wine-mt5/prefix DISPLAY=:99 WINEDEBUG=-all
wget -O /tmp/mt5setup.exe https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5setup.exe
wine /tmp/mt5setup.exe /auto
ls "$WINEPREFIX/drive_c/Program Files/MetaTrader 5/terminal64.exe"
```

### 5b. Workaround: download.mql5.com returns HTTP 403

\`download.mql5.com\` returned **HTTP 403** to our datacenter IP (the same URL worked from another machine). Install MT5 on any
working Linux/Wine machine with 5a, then copy the whole prefix (or just the terminal folder) to the VPS:

```bash
# on the working machine
E="ssh -i ~/.ssh/<SSH_KEY> -o IdentitiesOnly=yes -o BatchMode=yes"
cd /workspace/wine-mt5
for p in prefix prefix100k; do
  rsync -az --partial --chown=box:box \
    --exclude='/drive_c/Program Files/*/Bases/*/ticks/' \
    --exclude='/drive_c/Program Files/*/Tester/' \
    -e "$E" "$p/" "root@<VPS_IP>:/workspace/wine-mt5/$p/"
done
```

Excluding tick history and Tester folders keeps the copy small; the terminal downloads fresh history after login.
Copy the folder to a different name to get a second install (this is how \`MT5_demo100k\` was made):

```bash
cp -a "/workspace/wine-mt5/prefix/drive_c/Program Files/MetaTrader 5" \
      "/workspace/wine-mt5/prefix100k/drive_c/Program Files/MT5_demo100k"
chown -R box:box /workspace/wine-mt5
```

### 5c. Two isolated instances

Two terminals must not share a data folder or a wineserver. We use **two separate prefixes**, two displays, and for the
second one **portable mode** (\`/portable\` = data folder is the install folder).

```bash
cat > /workspace/trading-research/live/demo1k/instance.conf <<'EOF'
TERM_WIN="C:\Program Files\MetaTrader 5\terminal64.exe"
PORTABLE=0
EOF
cat > /workspace/trading-research/live/demo100k/instance.conf <<'EOF'
TERM_WIN="C:\Program Files\MT5_demo100k\terminal64.exe"
PORTABLE=1
PREFIX=/workspace/wine-mt5/prefix100k
DISP=:98
EOF
```

Copy the EA (\`mql5/LondonBreakoutLive.mq5\` / \`.ex5\`) into each instance's \`MQL5/Experts/\` folder
(standard install: \`drive_c/users/box/AppData/Roaming/MetaQuotes/Terminal/<hash>/MQL5/Experts/\`; portable: \`<install>/MQL5/Experts/\`).

## 6. startup.ini (auto-login + auto-attach EA)

```bash
cat > /workspace/trading-research/live/demo1k/startup.ini <<'EOF'
[Common]
Login=<ACCOUNT_NUMBER>
Password=<MT5_PASSWORD>
Server=<BROKER_SERVER>
NewsEnable=1
[Experts]
AllowLiveTrading=1
AllowDllImport=0
Enabled=1
Account=0
Profile=0
[StartUp]
Expert=TokyoLondonHandover
Symbol=XAUUSD
Period=M15
EOF
chown box:box /workspace/trading-research/live/*/startup.ini
chmod 600 /workspace/trading-research/live/*/startup.ini      # contains the password
```

Repeat for \`demo100k\` with its own login. The file is passed as a Windows path: \`/config:Z:\workspace\...\startup.ini\`.

## 7. Launcher scripts (/opt/mt5/scripts)

```bash
cat > /opt/mt5/scripts/run_mt5.sh <<'EOF'
#!/bin/bash
# run_mt5.sh <demo1k|demo100k> - systemd main process for one MT5 terminal (runs as user box)
A="$1"; D=/workspace/trading-research/live/$A
[ -f "$D/instance.conf" ] || { echo "no $D/instance.conf"; exit 1; }
source "$D/instance.conf"
export WINEPREFIX="${PREFIX:-/workspace/wine-mt5/prefix}" WINEARCH=win64 DISPLAY="${DISP:-:99}" WINEDEBUG=-all
[ -f "$D/STOP" ] && { echo "STOP file present - not starting"; exit 0; }
PAT=$(printf '%s' "$TERM_WIN" | sed 's/\\/./g')
N="${DISPLAY#:}"
if ! pgrep -u box -f "Xvfb $DISPLAY " >/dev/null; then
  rm -f "/tmp/.X$N-lock" "/tmp/.X11-unix/X$N"
  Xvfb "$DISPLAY" -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 &
  sleep 2
fi
WIN_INI="Z:$(printf '%s' "$D/startup.ini" | sed 's|/|\\|g')"
date +%s > "$D/last_start"
if [ "$PORTABLE" = 1 ]; then wine "$TERM_WIN" /portable /skipupdate /config:"$WIN_INI" >> "$D/terminal_stdout.log" 2>&1 &
else wine "$TERM_WIN" /skipupdate /config:"$WIN_INI" >> "$D/terminal_stdout.log" 2>&1 & fi
echo "$(date -u +%FT%TZ) [$A] terminal launched"
sleep 30
while pgrep -u box -f "$PAT" >/dev/null; do sleep 15; done   # exit -> systemd restarts it
echo "$(date -u +%FT%TZ) [$A] terminal exited"
exit 1
EOF

cat > /opt/mt5/scripts/stop_mt5.sh <<'EOF'
#!/bin/bash
A="$1"; D=/workspace/trading-research/live/$A; source "$D/instance.conf"
export WINEPREFIX="${PREFIX:-/workspace/wine-mt5/prefix}"
wineserver -k 2>/dev/null; sleep 3; true
EOF

cat > /opt/mt5/scripts/mt5_tick.sh <<'EOF'
#!/bin/bash
# every minute as root: news sync, restart an instance whose EA heartbeat is stale > 600 s, halt alerts
L=/workspace/trading-research/live
runuser -u box -- python3 $L/sync.py >> $L/sync_err.log 2>&1
for A in demo1k demo100k; do
  systemctl is-active --quiet mt5-$A.service || continue
  hb=$(python3 -c "import json,datetime as d;s=json.load(open('$L/$A/state.json'));print(int(d.datetime.fromisoformat(s['heartbeat_utc'].replace('Z','+00:00')).timestamp()))" 2>/dev/null || echo 0)
  st=$(cat $L/$A/last_start 2>/dev/null || echo 0); now=$(date +%s)
  if [ $((now-st)) -gt 600 ] && [ $((now-hb)) -gt 600 ]; then
    echo "$(date -u +%FT%TZ) [$A] EA heartbeat stale $((now-hb)) s -> restart" >> $L/$A/watchdog.log
    systemctl restart mt5-$A.service
  fi
done
for A in demo1k demo100k; do
  [ -f "$L/$A/halt.json" ] && runuser -u box -- python3 $L/halt_alert.py "$A" >> "$L/$A/watchdog.log" 2>&1
done
true
EOF
chmod 755 /opt/mt5/scripts/*.sh
```

\`sync.py\` (writes the EA news-block file) and \`halt_alert.py\` are project scripts; drop those lines if you do not use them.

## 8. systemd units

```bash
for A in demo1k demo100k; do
cat > /etc/systemd/system/mt5-$A.service <<EOF
[Unit]
Description=MetaTrader 5 $A (LondonBreakoutLive EA)
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=0
ConditionPathExists=!/workspace/trading-research/live/$A/STOP

[Service]
Type=simple
User=box
Group=box
Environment=HOME=/home/box USER=box
WorkingDirectory=/workspace/trading-research/live/$A
ExecStart=/opt/mt5/scripts/run_mt5.sh $A
ExecStop=/opt/mt5/scripts/stop_mt5.sh $A
Restart=always
RestartSec=15
KillMode=control-group
TimeoutStopSec=40

[Install]
WantedBy=multi-user.target
EOF
done

cat > /etc/systemd/system/mt5-tick.service <<'EOF'
[Unit]
Description=MT5 news sync + EA heartbeat watchdog

[Service]
Type=oneshot
ExecStart=/opt/mt5/scripts/mt5_tick.sh
EOF

cat > /etc/systemd/system/mt5-tick.timer <<'EOF'
[Unit]
Description=Run mt5-tick every minute

[Timer]
OnBootSec=2min
OnUnitActiveSec=60s
AccuracySec=5s

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now mt5-demo1k.service mt5-demo100k.service mt5-tick.timer
```

Stop one instance on purpose (survives reboots): \`touch /workspace/trading-research/live/demo1k/STOP && systemctl stop mt5-demo1k\`.
Start again: \`rm /workspace/trading-research/live/demo1k/STOP && systemctl start mt5-demo1k\`.

## 9. Verify, status, logs

```bash
systemctl is-active mt5-demo1k mt5-demo100k mt5-tick.timer
systemctl status mt5-demo100k --no-pager
journalctl -u mt5-demo100k -n 50 --no-pager
systemctl list-timers mt5-tick.timer
pgrep -af terminal64.exe
pgrep -af Xvfb
free -h; swapon --show
cat /workspace/trading-research/live/demo100k/state.json      # EA heartbeat / account state
tail -n 20 /workspace/trading-research/live/demo100k/watchdog.log
```

MT5 writes its logs as **UTF-16LE**; \`cat\`/\`grep\` show garbage. Convert first:

```bash
T="/workspace/wine-mt5/prefix100k/drive_c/Program Files/MT5_demo100k"
iconv -f UTF-16LE -t UTF-8 "$T/logs/$(date -u +%Y%m%d).log"       | tail -n 40   # terminal log
iconv -f UTF-16LE -t UTF-8 "$T/MQL5/Logs/$(date -u +%Y%m%d).log"  | tail -n 40   # Experts (EA) log
# python alternative
python3 -c "import sys;print(open(sys.argv[1],'rb').read().decode('utf-16-le','replace').lstrip('\ufeff')[-4000:])" "$T/MQL5/Logs/$(date -u +%Y%m%d).log"
```

For the standard (non-portable) instance the logs are under
\`drive_c/users/box/AppData/Roaming/MetaQuotes/Terminal/<hash>/logs\` and \`.../MQL5/Logs\`.
Look for \`authorized on <BROKER_SERVER>\` and \`expert TokyoLondonHandover ... loaded successfully\`.

## 10. Pitfalls we hit and their fixes

| Problem | Fix |
|---|---|
| First \`wineboot\` hung forever (invisible Wine Mono Installer dialog on Xvfb) | Pre-install wine-mono 10.4.1 under \`/usr/share/wine/mono\` (section 3) |
| \`download.mql5.com\` returned HTTP 403 to the VPS IP | Install on another machine and rsync the prefix / terminal folder (section 5b) |
| Two terminals in one prefix interfered (shared wineserver / data folder) | Separate prefixes, separate Xvfb displays, \`/portable\` for the second install |
| Terminal tried to self-update and restart on its own | Start with \`/skipupdate\` |
| \`Xvfb\` would not start after a crash ("server already active") | \`rm -f /tmp/.X99-lock /tmp/.X11-unix/X99\` (done in \`run_mt5.sh\`) |
| Logs unreadable with grep | UTF-16LE: use \`iconv\` (section 9) |
| Terminal alive but EA frozen | \`mt5-tick.timer\` restarts the service when the EA heartbeat in \`state.json\` is older than 600 s |
| "Virtual Hosting 403 / MQL5.community authorization failed" in log | Harmless (no MQL5.community account configured) |
| RAM pressure with two terminals on 4 GB | 2 GB swap (section 1) |
| Password in plain text in \`startup.ini\` | \`chmod 600\`, owner \`box\`, never commit it |
