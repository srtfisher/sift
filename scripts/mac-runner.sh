#!/bin/bash
# Runs Sift's Mac jobs from GitHub Actions on this Mac, each in a new virtual machine that is deleted afterward.
# See docs/mac-runner.md.
# shellcheck disable=SC2016
set -euo pipefail

repo=srtfisher/sift
label=sift-mac
image=ghcr.io/cirruslabs/macos-tahoe-xcode:26.5
base=sift-runner
vm=sift-job
agent=com.srtfisher.sift-runner
plist=$HOME/Library/LaunchAgents/$agent.plist
installed=$HOME/.local/bin/sift-mac-runner
log=$HOME/Library/Logs/sift-runner.log

boot() {
    local name=$1 machine
    shift
    caffeinate -i tart run --no-graphics --no-audio --no-clipboard "$@" "$name" &
    machine=$!
    until tart exec "$name" true 2> /dev/null; do
        kill -0 "$machine"
        nap 2
    done
}

# Bash only handles a signal between commands, but interrupts `wait` for one.
nap() {
    sleep "$1" &
    wait $!
}

queued_jobs() {
    local status run
    for status in queued in_progress; do
        gh api "repos/$repo/actions/runs?status=$status&per_page=100" --jq '.workflow_runs[].id'
    done | sort -u | while read -r run; do
        gh api "repos/$repo/actions/runs/$run/jobs?per_page=100" \
            --jq ".jobs[] | select(.status == \"queued\" and (.labels | index(\"$label\"))) | .name"
    done
}

require_softnet() {
    if [ ! -u "$(readlink -f "$(command -v softnet)")" ]; then
        echo "Softnet can't keep jobs away from this Mac's network yet. See docs/mac-runner.md." >&2
        exit 1
    fi
}

# GitHub turns away runners more than a few versions old, so this replaces any that isn't the latest.
install_runner() {
    tart exec "$1" /bin/zsh -lc 'set -eo pipefail
        releases=https://github.com/actions/runner/releases
        version=$(curl --retry 5 --retry-all-errors -fsSLo /dev/null -w "%{url_effective}" $releases/latest)
        version=${version##*/v}
        if [ "$(~/actions-runner/bin/Runner.Listener --version 2> /dev/null)" = "$version" ]; then exit 0; fi
        echo "Downloading version $version of the GitHub Actions runner"
        rm -rf ~/actions-runner && mkdir ~/actions-runner
        curl --retry 5 -fsSL $releases/download/v$version/actions-runner-osx-arm64-$version.tar.gz |
            tar xz -C ~/actions-runner'
}

prepare() {
    tart clone "$image" "$base"
    tart set "$base" --cpu 6 --memory 12288
    boot "$base"
    # macOS's own DNS for virtual machines doesn't answer when something like dnsmasq runs on this Mac.
    tart exec "$base" /bin/zsh -lc 'set -eo pipefail
        sudo networksetup -setdnsservers Ethernet 1.1.1.1 8.8.8.8
        curl --retry 5 --retry-all-errors --proto "=https" --tlsv1.2 -fsSL https://sh.rustup.rs |
            sh -s -- -y --target aarch64-apple-darwin
        source ~/.cargo/env
        rustc -V
        xcodebuild -version'
    install_runner "$base"
    tart exec "$base" sudo /sbin/shutdown -h now || true
    wait
}

clean_up() {
    trap - EXIT
    tart stop --timeout 5 "$vm" 2> /dev/null || true
    tart delete "$vm" 2> /dev/null || true
    if [ -n "${runner:-}" ]; then
        # GitHub has already removed a runner that finished its job.
        gh api -X DELETE "repos/$repo/actions/runners/$runner" > /dev/null 2>&1 || true
    fi
    rm -f "${output:-}"
}

run() {
    local waiting registration job
    waiting=$(queued_jobs)
    if [ -z "$waiting" ]; then exit 0; fi
    require_softnet
    if [ "$(gh api "repos/$repo" --jq .pull_request_creation_policy)" != collaborators_only ]; then
        echo "Anyone can open a pull request on $repo, so its jobs won't run here." >&2
        exit 1
    fi

    echo "$(date '+%F %T') Starting a virtual machine for: $(paste -sd, - <<< "$waiting")"
    trap clean_up EXIT
    trap 'exit 1' INT TERM HUP
    output=$(mktemp)
    tart delete "$vm" 2> /dev/null || true
    tart clone "$base" "$vm"
    boot "$vm" --net-softnet-block='out @host'
    install_runner "$vm"

    # The same folder as on GitHub's machines, because the caches hold relative paths.
    registration=$(gh api -X POST "repos/$repo/actions/runners/generate-jitconfig" \
        -f name="$vm-$(date +%s)" -F runner_group_id=1 -f "labels[]=$label" -f work_folder=/Users/runner/work \
        --jq '"\(.runner.id) \(.encoded_jit_config)"')
    runner=${registration%% *}
    tart exec -i "$vm" /bin/zsh -lc \
        'read -r ACTIONS_RUNNER_INPUT_JITCONFIG; export ACTIONS_RUNNER_INPUT_JITCONFIG; exec ~/actions-runner/run.sh' \
        <<< "${registration#* }" 2>&1 | tee "$output" &
    job=$!

    while kill -0 "$job" 2> /dev/null; do
        nap 15
        if [ "$SECONDS" -gt 3600 ]; then
            echo "Stopped a job after an hour." >&2
            exit 1
        fi
        # Someone may have canceled the job, or GitHub may have given it to another runner.
        if ! grep -q 'Running job' "$output" && [ -z "$(queued_jobs)" ]; then
            nap 15
            if ! grep -q 'Running job' "$output"; then
                echo "The job is gone."
                exit 0
            fi
        fi
    done
}

install_agent() {
    mkdir -p "$(dirname "$installed")"
    install -m 755 "$0" "$installed"
    launchctl bootout "gui/$UID/$agent" 2> /dev/null || true
    cat > "$plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$agent</string>
  <key>ProgramArguments</key><array><string>$installed</string><string>run</string></array>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin</string></dict>
  <key>StartInterval</key><integer>30</integer>
  <key>ExitTimeOut</key><integer>60</integer>
  <key>StandardOutPath</key><string>$log</string>
  <key>StandardErrorPath</key><string>$log</string>
</dict>
</plist>
EOF
    launchctl bootstrap "gui/$UID" "$plist"
}

uninstall() {
    launchctl bootout "gui/$UID/$agent" 2> /dev/null || true
    rm -f "$plist" "$installed" "$log"
    tart delete "$vm" 2> /dev/null || true
    tart delete "$base" "$image" || true
}

case ${1:-} in
    prepare) prepare ;;
    run) run ;;
    install) install_agent ;;
    uninstall) uninstall ;;
    *) echo "Usage: $0 prepare | run | install | uninstall" >&2; exit 2 ;;
esac
