#!/usr/bin/env python3
"""Runs the tests in a fake client. Needs: pip install lupa"""
import os, sys
import lupa.lua51 as lupa

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
failed = 0
for name, flavor, locale in [("t1_recipes", "classic", "enUS"), ("t1_recipes", "retail", "enUS"),
                             ("t2_ui", "classic", "enUS"), ("t2_ui", "retail", "enUS"), ("t3_locale", "classic", "deDE")]:
    lua = lupa.LuaRuntime()
    g = lua.globals()
    g.FLAVOR, g.LOCALE, g.ROOT = flavor, locale, root
    try:
        lua.execute('W = dofile(ROOT .. "/tests/harness.lua") W.load(ROOT) dofile(ROOT .. "/tests/%s.lua")' % name)
    except Exception as e:
        print(f"{name} {flavor}: ERROR {e}")
        failed += 1
        continue
    fails = list(g.W.fails.values())
    print(f"{name} {flavor} {locale}: {g.W.checks - len(fails)}/{g.W.checks} ok")
    for f in fails:
        print("   FAIL", f)
    failed += len(fails)
sys.exit(1 if failed else 0)
