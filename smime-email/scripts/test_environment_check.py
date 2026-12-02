import argparse
import io
from pathlib import Path
import unittest
from unittest.mock import patch
import environment_check as checker


def arguments(route, **kwargs):
    values = dict(route=route, verification='auto', delegated=False,
                  client_path=None, p12=None, trust_anchor=None)
    values.update(kwargs)
    return argparse.Namespace(**values)


class EnvironmentChecks(unittest.TestCase):
    def test_client_route_does_not_require_local_mta_or_python_crypto(self):
        with patch.object(checker, 'discover_client', return_value=Path('/example/client')), patch.object(checker, 'module', return_value=False), patch.object(checker, 'tool', return_value=None), patch.object(checker, 'run') as run:
            result = checker.inspect(arguments('thunderbird'))
        self.assertTrue(result['static_requirements_met'])
        self.assertFalse(result['ready_to_send'])
        run.assert_not_called()

    def test_missing_application_blocks_that_route(self):
        with patch.object(checker, 'discover_client', return_value=None):
            result = checker.inspect(arguments('outlook'))
        self.assertFalse(result['static_requirements_met'])

    def test_installed_outlook_still_requires_workflow_validation(self):
        with patch.object(checker, 'discover_client', return_value=Path('/example/client')):
            result = checker.inspect(arguments('outlook'))
        self.assertTrue(result['static_requirements_met'])
        self.assertFalse(result['ready_to_send'])
        self.assertTrue(any(x['check'] == 'Client workflow validated' and x['status'] == 'manual_required' for x in result['checks']))

    def test_delegation_dependencies_are_not_silently_ignored(self):
        with patch.object(checker, 'discover_client', return_value=Path('/example/client')), patch.object(checker, 'module', return_value=False):
            result = checker.inspect(arguments('thunderbird', delegated=True))
        self.assertFalse(result['static_requirements_met'])

    def test_native_route_rejects_non_macos(self):
        with patch.object(checker.platform, 'system', return_value='Linux'), patch.object(checker, 'tool', return_value=None), patch.object(checker, 'module', return_value=True):
            result = checker.inspect(arguments('native-macos'))
        self.assertFalse(result['static_requirements_met'])

    def test_stopped_but_loaded_ondemand_postfix_is_usable(self):
        def run(argv):
            executable = Path(argv[0]).name
            if executable == 'postqueue':
                return 1, 'mail system is down'
            if executable == 'postconf':
                return 0, {'relayhost': '[smtp.example.org]:587', 'smtp_sasl_auth_enable': 'yes', 'smtp_tls_security_level': 'encrypt'}[argv[-1]]
            return 0, ''
        with patch.object(checker.platform, 'system', return_value='Darwin'), patch.object(checker, 'tool', side_effect=lambda name, fixed=None: fixed or '/usr/bin/'+name), patch.object(checker, 'module', return_value=True), patch.object(checker, 'run', side_effect=run), patch.object(checker.Path, 'is_file', return_value=True), patch.object(checker.Path, 'open', return_value=io.BytesIO()), patch.object(checker.plistlib, 'load', return_value={'QueueDirectories': ['/var/spool/postfix/maildrop']}):
            result = checker.inspect(arguments('native-macos'))
        self.assertTrue(result['static_requirements_met'])
        self.assertTrue(any(x['check'] == 'Transport activation' and 'on-demand' in x['detail'] for x in result['checks']))
        self.assertFalse(result['ready_to_send'])


if __name__ == '__main__':
    unittest.main()
