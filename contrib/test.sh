#!/bin/bash
# Self-test for kiro-ssh and kiro-wsl with a fake kiro-cli, ssh, scp and unshare. No network, no real login.
# Run: contrib/test.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail=0; check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

# Fake kiro-cli: two sign-in steps, each waits for one callback on its port.
# Step 2 has no port in its URL, to test the "any port" fallback.
cat > "$t/kiro-cli" <<'EOF'
#!/bin/bash
[ "${1:-}" = login ] || { echo "kiro-cli $*"; exit 0; }
wait1() { python3 -c "
import http.server,sys
class H(http.server.BaseHTTPRequestHandler):
  def do_GET(s): s.send_response(200); s.end_headers()
  def log_message(*a): pass
http.server.HTTPServer(('127.0.0.1',int(sys.argv[1])),H).handle_request()" $1; }
"$BROWSER" "https://app.kiro.dev/signin?redirect_uri=http%3A%2F%2Flocalhost%3A47101&x=1"; wait1 47101
"$BROWSER" "https://login.microsoftonline.com/a?redirect_uri=weird"; wait1 47102
echo "Logged in with External IdP"
EOF
printf '#!/bin/sh\necho "ssh $*" >> %s/calls; exit ${SSHRC:-0}\n' "$t" > "$t/ssh"
printf '#!/bin/sh\necho "scp $*" >> %s/calls\n' "$t" > "$t/scp"
chmod +x "$t"/*
export PATH="$t:$PATH"

echo "== kiro-ssh"
out=$(SSH_CONNECTION=x "$here/kiro-ssh" --version)
check "passes other commands to kiro-cli" '[ "$out" = "kiro-cli --version" ]'
# Paste: right port, then a foreign address, then any localhost port for step 2.
out=$( (sleep 1; printf 'http://localhost:47101/cb\nhttp://evil.example/\nhttp://localhost:47102/cb\n') |
  SSH_CONNECTION=x timeout 30 "$here/kiro-ssh" login 2>&1); rc=$?
check "login exits 0" '[ $rc = 0 ]'
check "rejects a non-localhost address" '[[ $out == *"must start with http://localhost"* ]]'
check "finishes both steps" '[ "$(grep -c "sign-in done" <<< "$out")" = 2 ]'
check "shows the kiro-cli result" '[[ $out == *"Logged in with External IdP"* ]]'

echo "== kiro-wsl (the copy part; runs off WSL here, so the plain login path)"
if grep -qi microsoft /proc/sys/kernel/osrelease; then echo "skip: on WSL this would open a real browser"; exit $fail; fi
# Plain login path: the fake kiro-cli needs its callbacks, so send them like a browser would.
login() { ( for p in 47101 47102; do until curl -fs "http://localhost:$p/cb" -o /dev/null; do sleep 0.2; done; done ) &
  BROWSER=true timeout 30 "$here/kiro-wsl" login "$@" > "$t/out" 2>&1; rc=$?; wait; }
: > "$t/calls"; login myhost
check "copies to the host after login" '[ $rc = 0 ] && grep -q "^scp .*data.sqlite3 myhost:.local/share/kiro-cli/" "$t/calls"'
check "checks the host before login" '[ "$(head -c 9 "$t/calls")" = "ssh myhos" ]'
: > "$t/calls"; SSHRC=3 BROWSER=true "$here/kiro-wsl" login myhost > "$t/out" 2>&1; rc=$?
check "stops when kiro-cli is not on the host" '[ $rc = 1 ] && grep -q "cli.kiro.dev/install" "$t/out" && ! grep -q scp "$t/calls"'
exit $fail
