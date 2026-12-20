#!/usr/bin/env bash
# Build (or lint) every example the crate declares, in a configuration that
# satisfies it, with no list of names anywhere:
#
#   scripts/build-examples.sh            build
#   scripts/build-examples.sh clippy     lint, -D warnings
#
# `cargo build --examples` builds the examples whose `required-features` are
# satisfied and skips the rest without a word, so two passes cover every
# example: default features, then all features (which satisfies any
# `required-features`). The Makefile and ci.yml both call this; neither keeps
# a list. Until 2026-12-20 both did, and named examples that had been removed:
# ci.yml was red on main from 2026-08-06, and `make check` failed at its first.
set -euo pipefail
cd "$(dirname "$0")/.."
TARGET="${TARGET:-thumbv7em-none-eabihf}"
cmd="${1:-build}"
lint=()
case "$cmd" in
    build) ;;
    clippy) lint=(-- -D warnings) ;;
    *)
        echo "usage: $0 [build|clippy]" >&2
        exit 2
        ;;
esac
for features in "" "--all-features"; do
    # shellcheck disable=SC2086  # $features is zero or one argument, by design
    cargo "$cmd" --release --target "$TARGET" --examples $features "${lint[@]}"
done
