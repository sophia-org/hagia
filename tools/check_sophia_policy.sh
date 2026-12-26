#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

# The gate runs itself once under a log, so that every skipped test is counted.
# This is the one table of how many skips each system may have. Tests decide by
# probing for what they need, so a count that differs is a surprise and fails.
if [ "${1:-}" != --counted ]; then
    system=$(uname -s)
    case "$system" in
        Linux) expected_skips=0 ;;
        # No PID namespaces: one test in tests/tgraceful_stop.nim.
        Darwin | FreeBSD | OpenBSD | NetBSD | DragonFly | Redox) expected_skips=1 ;;
        *)
            echo "$0 has no expected skip count for $system" >&2
            exit 1
            ;;
    esac
    log_dir=$(mktemp -d "${TMPDIR:-/tmp}/hagia-policy-log.XXXXXXXX")
    trap 'rm -rf "$log_dir"' EXIT HUP INT TERM
    # Colour or a quieter level would hide the marker from the count.
    export NIMTEST_COLOR=never NIMTEST_OUTPUT_LVL=PRINT_ALL
    {
        status=0
        sh "$0" --counted || status=$?
        echo "$status" >"$log_dir/status"
    } | tee "$log_dir/output"
    status=$(cat "$log_dir/status")
    [ "$status" -eq 0 ] || exit "$status"
    skips=$(grep -c '^ *\[SKIPPED\] ' "$log_dir/output" || true)
    echo "hagia_policy_skips count=$skips expected=$expected_skips"
    if [ "$skips" -ne "$expected_skips" ]; then
        echo "Hagia policy tests skipped $skips tests, not $expected_skips" >&2
        exit 1
    fi
    printf '%s\n' 'hagia_policy_tests schema=1 status=pass wire=9p2000.L scope=local_sdk_and_policy'
    exit 0
fi

build_dir=$(mktemp -d "${TMPDIR:-/tmp}/hagia-policy.XXXXXXXX")
trap 'rm -rf "$build_dir"' EXIT HUP INT TERM
cd "$root"
# Release dependency custody is a separate bound build. This contributor gate
# uses the developer's Nim toolchain and private per-run output/cache paths.
unset DISPLAY WAYLAND_DISPLAY
sdk=vendor/sophia-desktop-sdk/source
jobs=${CARGO_BUILD_JOBS:-$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)}
gnu_make=
for candidate in make gmake; do
    case "$("$candidate" --version 2>/dev/null)" in
        "GNU Make"*) gnu_make=$candidate; break ;;
    esac
done
if [ -z "$gnu_make" ]; then
    echo "Hagia policy tests require GNU make, as make or gmake" >&2
    exit 1
fi
# The SDK's own check calls sha256sum. Vendored files are not edited, so without
# that command its list is checked here and the rest of its check is run.
sdk_check=check-files
if command -v sha256sum >/dev/null 2>&1; then
    sdk_check=check
elif command -v sha256 >/dev/null 2>&1; then
    (cd "$sdk" && while read -r digest name; do
        if [ "$(sha256 -q "$name")" != "$digest" ]; then
            echo "$name: FAILED" >&2
            exit 1
        fi
    done <spec/SHA256SUMS)
else
    (cd "$sdk" && shasum -a 256 -c spec/SHA256SUMS)
fi
if ! "$gnu_make" -C "$sdk" -j"$jobs" BUILD="$build_dir/c-sdk" "$sdk_check"; then
    # Tell a system the SDK does not support from a test that failed. These two
    # programs hold the code known to compile on some systems only.
    if ! "$gnu_make" -C "$sdk" BUILD="$build_dir/c-sdk" \
        "$build_dir/c-sdk/desktop_connection_test" \
        "$build_dir/c-sdk/lock_client_test" >/dev/null 2>&1; then
        echo "The vendored Sophia C SDK and its tests do not compile on $(uname -s)." >&2
        echo "No Hagia test ran. docs/environment.md lists what the SDK needs." >&2
    fi
    exit 1
fi
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tdesktop-sdk" tests/tdesktop_sdk.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tninep" tests/tninep.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/twm-files" tests/twm_files.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/twm-file-bodies" tests/twm_file_bodies.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tsophia-wm-v1" tests/tsophia_wm_v1.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tsnapshot-identity" tests/tsnapshot_identity.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/twm-file-arrays" tests/twm_file_arrays.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/twm-file-projection" tests/twm_file_projection.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/twm-presentation" tests/twm_presentation.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/toverview" tests/toverview.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/toverview-adapter" tests/toverview_adapter.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/trecent-windows" tests/trecent_windows.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/trecent-windows-adapter" tests/trecent_windows_adapter.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/ttab-trees" tests/ttab_trees.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tedge-maximized" tests/tedge_maximized.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tgap-layout" tests/tgap_layout.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tcolumn-sizing" tests/tcolumn_sizing.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tpolicy-model" tests/tpolicy_model.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tfoundation" tests/tfoundation.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tscroller-ops" tests/tscroller_ops.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tscroller-navigation" tests/tscroller_navigation.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tprofile-handoff" tests/tprofile_handoff.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tpolicy-wire" tests/tpolicy_wire.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tfile-wire" tests/tfile_wire.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tpolicy-endpoint" tests/tpolicy_endpoint.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tpolicy-environment" tests/tpolicy_environment.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/twm-file-client" tests/twm_file_client.nim
nim c --hints:off --path:src --nimcache:"$build_dir/nimcache-hagia" \
    -o:"$build_dir/hagia" src/hagia.nim
nim c -r --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tpolicy-signals" tests/tpolicy_signals.nim
# Stop signals are exercised against the binary itself, not a linked loop.
nim c --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/tgraceful-stop" tests/tgraceful_stop.nim
HAGIA_BINARY="$build_dir/hagia" "$build_dir/tgraceful-stop"
nim c --hints:off --path:src --nimcache:"$build_dir/nimcache" \
    -o:"$build_dir/trecent-windows-replay" tests/trecent_windows_replay.nim
HAGIA_BINARY="$build_dir/hagia" "$build_dir/trecent-windows-replay"
# The environment contract probe is what an installer matches before trusting
# a binary with the generic names; its exact line is part of the contract.
contract=$("$build_dir/hagia" config check-environment-contract)
expected_contract='hagia_environment_contract schema=1 wm_policy=sophia-wm-policy-v1 names=SOPHIA_WM_POLICY_CHECKPOINT,SOPHIA_WM_POLICY_CANDIDATE,SOPHIA_WM_POLICY_PROFILE_ACTIVATION legacy=HAGIA_POLICY_CHECKPOINT,HAGIA_POLICY_CANDIDATE,HAGIA_POLICY_PROFILE_ACTIVATION precedence=presence'
if [ "$contract" != "$expected_contract" ]; then
    echo "Hagia environment contract probe changed: $contract" >&2
    exit 1
fi
# The CLI must validate the same policy values as runtime preparation.
"$build_dir/hagia" config check --config="$root/examples/config/default.kdl"
printf 'schema 1\npolicy { outer-gap 513; }\n' >"$build_dir/invalid-policy.kdl"
chmod 600 "$build_dir/invalid-policy.kdl"
if "$build_dir/hagia" config check --config="$build_dir/invalid-policy.kdl"; then
    echo "Hagia config check accepted invalid policy geometry" >&2
    exit 1
fi
# A bind Sophia could not register stops the session at login, so the CLI
# names the action and its line first.
printf 'schema 1\nshortcut {\n  bind "Super+x" "policy:no-such-action"\n}\n' \
    >"$build_dir/unknown-action.kdl"
chmod 600 "$build_dir/unknown-action.kdl"
if refusal=$("$build_dir/hagia" config check \
    --config="$build_dir/unknown-action.kdl" 2>&1); then
    echo "Hagia config check accepted an unknown policy action" >&2
    exit 1
fi
case "$refusal" in
    *'"no-such-action"'*'unknown-action.kdl:3'*) ;;
    *)
        echo "Hagia config check did not locate the unknown action: $refusal" >&2
        exit 1
        ;;
esac
# The size vocabulary reaches the CLI through the same validator, so the CLI
# path covers it too rather than only the in-process tests above.
printf 'schema 1\npolicy { default-column-width { fixed 99999; } }\n' \
    >"$build_dir/invalid-size.kdl"
chmod 600 "$build_dir/invalid-size.kdl"
if "$build_dir/hagia" config check --config="$build_dir/invalid-size.kdl"; then
    echo "Hagia config check accepted an out-of-range column size" >&2
    exit 1
fi
printf 'schema 1\npolicy { column-width-presets 33 50 67; }\n' \
    >"$build_dir/retired-size.kdl"
chmod 600 "$build_dir/retired-size.kdl"
if "$build_dir/hagia" config check --config="$build_dir/retired-size.kdl"; then
    echo "Hagia config check accepted a retired policy spelling" >&2
    exit 1
fi
