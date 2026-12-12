#!/usr/bin/env python3
"""Regression test harness integrating Harrbor Portfolio Companion, app_router, and offsite backups."""

import os
import subprocess
import sys
import unittest

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


class PortfolioIntegrationTests(unittest.TestCase):
    def test_container_pytest_suite(self):
        ps = subprocess.run(
            ["docker", "ps", "--format", "{{.Names}}"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.splitlines()
        if "harrbor-portfolio" not in ps:
            self.skipTest("harrbor-portfolio container not running")
        portfolio_dir = os.path.join(KIT, "portfolio")
        tar_proc = subprocess.Popen(
            ["tar", "-cf", "-", "-C", portfolio_dir, "app", "tests"],
            stdout=subprocess.PIPE,
        )
        run_proc = subprocess.run(
            [
                "docker",
                "exec",
                "-i",
                "harrbor-portfolio",
                "sh",
                "-c",
                "rm -rf /tmp/pf-test && mkdir -p /tmp/pf-test && tar -xf - -C /tmp/pf-test && "
                "PYTHONPATH=/tmp/pf-test pytest -q /tmp/pf-test/tests/test_suite.py; rc=$?; rm -rf /tmp/pf-test; exit $rc",
            ],
            stdin=tar_proc.stdout,
            capture_output=True,
            text=True,
        )
        tar_proc.stdout.close()
        tar_proc.wait()
        self.assertEqual(run_proc.returncode, 0, run_proc.stdout + "\n" + run_proc.stderr)

    def test_app_router_has_wealthfolio_extras_and_auth_proxy(self):
        router_src = open(os.path.join(KIT, "umbrel-studio", "app_router.py"), encoding="utf-8").read()
        self.assertIn('WEALTHFOLIO_EXTRAS_JS_PATH = "/__studio_router/wealthfolio-extras.js"', router_src)
        self.assertIn('WEALTHFOLIO_EXTRAS_CSS_PATH = "/__studio_router/wealthfolio-extras.css"', router_src)
        self.assertIn('PORTFOLIO_PROXY_PREFIX = "/__studio_router/portfolio/"', router_src)
        self.assertIn('app_id == "wealthfolio"', router_src)
        self.assertIn('if not verify(cookies.get(COOKIE, ""), "c", host):', router_src)
        for fn in ("wealthfolio-extras.js", "wealthfolio-extras.css"):
            self.assertTrue(os.path.isfile(os.path.join(KIT, "umbrel-studio", "static", fn)))

    def test_offsite_snapshots_portfolio_and_wealthfolio_dbs(self):
        offsite_src = open(os.path.join(KIT, "lib", "offsite.py"), encoding="utf-8").read()
        self.assertIn("def _backup_sqlite", offsite_src)
        self.assertIn('"portfolio.db"', offsite_src)
        self.assertIn('"wealthfolio-%s.db"', offsite_src)

    def test_portfolio_step_module_exists(self):
        step_path = os.path.join(KIT, "steps", "2-custom", "47-portfolio.sh")
        self.assertTrue(os.path.isfile(step_path))
        src = open(step_path, encoding="utf-8").read()
        self.assertIn("register_step portfolio", src)
        self.assertIn("check_portfolio()", src)


if __name__ == "__main__":
    unittest.main(verbosity=2)
