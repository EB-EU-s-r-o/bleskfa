import tempfile
import unittest
from pathlib import Path

from scripts.validate_workflow_deps import collect_dependencies, validate


class WorkflowDependencyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        (self.root / ".github" / "workflows").mkdir(parents=True)
        (self.root / "scripts").mkdir()

    def tearDown(self):
        self.temp.cleanup()

    def test_tracks_transitive_script_dependencies_and_direct_execution_modes(self):
        workflow = self.root / ".github" / "workflows" / "ci.yml"
        runner = self.root / "scripts" / "runner.sh"
        helper = self.root / "scripts" / "helper.sh"
        workflow.write_text("run: ./scripts/runner.sh\n", encoding="utf-8")
        runner.write_text('source "$ROOT/scripts/helper.sh"\n', encoding="utf-8")
        helper.write_text("true\n", encoding="utf-8")

        dependencies, directly_executed, errors = collect_dependencies(self.root)
        self.assertEqual(errors, [])
        self.assertIn("scripts/runner.sh", dependencies)
        self.assertIn("scripts/helper.sh", dependencies)
        self.assertIn("scripts/runner.sh", directly_executed)

        problems, _ = validate(
            self.root,
            {".github/workflows/ci.yml", "scripts/runner.sh"},
        )
        self.assertTrue(any("not tracked by Git: scripts/helper.sh" in item for item in problems))
        self.assertTrue(any("not executable: scripts/runner.sh" in item for item in problems))

    def test_expands_test_discovery_directory_and_ignores_generated_secrets(self):
        workflow = self.root / ".github" / "workflows" / "ci.yml"
        tests = self.root / "scripts" / "tests"
        tests.mkdir()
        (tests / "test_one.py").write_text("pass\n", encoding="utf-8")
        (tests / "test_two.py").write_text("pass\n", encoding="utf-8")
        (self.root / "app").mkdir()
        workflow.write_text(
            "run: python3 -m unittest discover -s scripts/tests\n"
            "run: create app/google-services.json\n",
            encoding="utf-8",
        )

        dependencies, _, errors = collect_dependencies(self.root)
        self.assertEqual(errors, [])
        self.assertIn("scripts/tests/test_one.py", dependencies)
        self.assertIn("scripts/tests/test_two.py", dependencies)
        self.assertNotIn("app/google-services.json", dependencies)

    def test_reports_missing_transitive_helper(self):
        workflow = self.root / ".github" / "workflows" / "ci.yml"
        runner = self.root / "scripts" / "runner.sh"
        workflow.write_text("run: bash scripts/runner.sh\n", encoding="utf-8")
        runner.write_text('source "$ROOT/scripts/missing.sh"\n', encoding="utf-8")

        _, _, errors = collect_dependencies(self.root)
        self.assertTrue(any("referenced path is missing: scripts/missing.sh" in item for item in errors))


class ReleaseWorkflowSecurityTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(__file__).resolve().parents[2]
        self.workflow = (self.root / ".github" / "workflows" / "authorized-release.yml").read_text(
            encoding="utf-8"
        )

    def test_dispatch_requires_trusted_branch_and_explicit_confirmation(self):
        self.assertIn("workflow_dispatch:", self.workflow)
        self.assertIn("confirm_release:", self.workflow)
        self.assertIn("default: false", self.workflow)
        self.assertIn("github.ref == 'refs/heads/main'", self.workflow)
        self.assertIn("github.ref == 'refs/heads/master'", self.workflow)
        self.assertIn("inputs.confirm_release == true", self.workflow)
        self.assertIn("name: play-release-approval", self.workflow)

    def test_password_secrets_are_scoped_only_to_the_signing_step(self):
        self.assertEqual(self.workflow.count("STORE_PASSWORD: ${{ secrets.STORE_PASSWORD }}"), 1)
        self.assertEqual(self.workflow.count("KEY_PASSWORD: ${{ secrets.KEY_PASSWORD }}"), 1)
        signed_job = self.workflow.split("  signed-release:", 1)[1]
        signed_job_steps = signed_job.split("    steps:\n", 1)[1]
        secret_step = signed_job_steps.split(
            "      - name: Check release eligibility and build signed candidate", 1
        )[1]
        self.assertIn("STORE_PASSWORD: ${{ secrets.STORE_PASSWORD }}", secret_step)
        self.assertIn("KEY_PASSWORD: ${{ secrets.KEY_PASSWORD }}", secret_step)
        self.assertNotIn("STORE_PASSWORD:", signed_job.split("    steps:\n", 1)[0])
        self.assertNotIn("KEY_PASSWORD:", signed_job.split("    steps:\n", 1)[0])
        self.assertNotIn("secrets.", self.workflow.split("  reject-unapproved-dispatch:", 1)[0])
        self.assertNotIn("continue-on-error:", self.workflow)

    def test_unprivileged_ci_has_no_release_secrets(self):
        normal_ci = (self.root / ".github" / "workflows" / "android-ci.yml").read_text(
            encoding="utf-8"
        )
        self.assertNotIn("secrets.", normal_ci)
        self.assertIn("NOT RUN", normal_ci)
        self.assertIn("bash scripts/tests/test_wave2ea.sh", normal_ci)


if __name__ == "__main__":
    unittest.main()
