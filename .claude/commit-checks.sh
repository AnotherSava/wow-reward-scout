#!/usr/bin/env bash
# What /yolo and /wrap-up run before they commit here.
#
# luacheck over the add-on's Lua, configured by .luacheckrc: Lua 5.1 syntax, unused and
# shadowed locals, and any global the config does not list. The add-on has no build and no
# test suite, and the game only reports a Lua error once it runs the code.
#
# A pass does not cover whether a WoW API still exists in the Forever client (wow_lua_lint
# from the hated-wow tools checks that), taint, or how anything behaves in the game.
#
# Prerequisite is luacheck on PATH; its absence fails, not skips.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2

luacheck . --no-color --codes
