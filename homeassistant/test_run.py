import unittest

import run


class BuildEnv(unittest.TestCase):
    def test_defaults_match_docker(self):
        env = run.build_env({})
        self.assertEqual(env["GOODSLIST_PRIVACY"], "off")
        self.assertEqual(env["GOODSLIST_DB"], "/data/goodslist.db")
        self.assertNotIn("GOODSLIST_OPERATOR", env)

    def test_options_become_variables(self):
        env = run.build_env({
            "privacy_notice": True, "operator": " Pat ", "contact": "pat@example.org",
            "api_url": "https://list.example.org", "share_url": "",
            "forwarded_allow_ips": "10.0.0.0/8",
        })
        self.assertEqual(env["GOODSLIST_PRIVACY"], "on")
        self.assertEqual(env["GOODSLIST_OPERATOR"], "Pat")
        self.assertEqual(env["GOODSLIST_API_URL"], "https://list.example.org")
        self.assertNotIn("GOODSLIST_SHARE_URL", env)
        self.assertEqual(env["FORWARDED_ALLOW_IPS"], "10.0.0.0/8")

    def test_extra_environment(self):
        env = run.build_env({"extra_environment": ["GOODSLIST_CLEANUP_IDLE_DAYS=0", "GOODSLIST_BUNDLE_DAYS = 3"]})
        self.assertEqual(env["GOODSLIST_CLEANUP_IDLE_DAYS"], "0")
        self.assertEqual(env["GOODSLIST_BUNDLE_DAYS"], "3")

    def test_extra_environment_rejects_foreign_names(self):
        for bad in ("PATH=/x", "GOODSLIST_", "nothing"):
            with self.assertRaises(SystemExit):
                run.build_env({"extra_environment": [bad]})


if __name__ == "__main__":
    unittest.main()
