#!/usr/bin/env python3
"""Read-only S/MIME route checks. Never sends mail, reads passwords, or starts apps."""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import platform
import plistlib
import shutil
import subprocess
import sys


def run(argv):
    try:
        p = subprocess.run(argv, capture_output=True, text=True, timeout=8)
        return p.returncode, p.stdout
    except (OSError, subprocess.TimeoutExpired):
        return 1, ""


def tool(name, fixed=None):
    if fixed and Path(fixed).is_file():
        return fixed
    return shutil.which(name)


def module(name):
    try:
        return importlib.util.find_spec(name) is not None
    except (ImportError, ValueError):
        return False


def discover_client(route, explicit=None):
    if explicit:
        p = Path(explicit).expanduser()
        return p if p.exists() else None
    system = platform.system()
    if system == "Darwin":
        roots = [Path('/Applications'), Path.home()/'Applications']
        patterns = {'thunderbird': 'Thunderbird*.app',
                    'apple-mail': 'Mail.app', 'outlook': 'Microsoft Outlook.app'}
        if route == 'apple-mail':
            roots.insert(0, Path('/System/Applications'))
        return next((p for root in roots for p in root.glob(patterns[route]) if p.is_dir()), None)
    if route == 'thunderbird':
        binary = tool('thunderbird')
        if binary:
            return Path(binary)
    if system == 'Windows':
        relative = {'thunderbird': 'Mozilla Thunderbird/thunderbird.exe',
                    'outlook': 'Microsoft Office/root/Office16/OUTLOOK.EXE'}
        if route in relative:
            for key in ['PROGRAMFILES', 'PROGRAMFILES(X86)']:
                if os.environ.get(key):
                    p = Path(os.environ[key])/relative[route]
                    if p.is_file():
                        return p
    return None


def inspect(args):
    checks = []
    def add(name, ok, detail, required=True):
        checks.append({'check': name, 'status': 'available' if ok else 'missing' if required else 'manual_required',
                       'required': required, 'detail': detail})
    system = platform.system()
    native = args.route == 'native-macos'
    verification = ('openssl' if native else 'client') if args.verification == 'auto' else args.verification
    add('Python runtime', sys.version_info >= (3, 10), 'Python 3.10 or later runs this checker')
    if native or args.delegated:
        add('cryptography package', module('cryptography'), 'Required for the documented in-memory certificate/signing operations')
    if args.delegated:
        for mod in ['rdflib', 'pyRdfa']:
            add(mod+' package', module(mod), 'Required for the documented RDF/RDFa delegation checks')
    if native or verification == 'openssl':
        openssl = tool('openssl')
        ok = bool(openssl and run([openssl, 'version'])[0] == 0)
        add('OpenSSL verifier', ok, 'Availability only; actual certificate-purpose and signature checks still required')
    if native:
        add('Native macOS route', system == 'Darwin', 'This route requires macOS; other sendmail implementations are not certified by this check')
        sendmail = tool('sendmail', '/usr/sbin/sendmail') if system == 'Darwin' else None
        postconf = tool('postconf', '/usr/sbin/postconf') if system == 'Darwin' else None
        add('Native sendmail executable', bool(sendmail), 'Presence checked; no message submitted')
        add('Postfix configuration reader', bool(postconf), 'Only non-secret configuration keys are read')
        add('Keychain access command', bool(tool('security')) if system == 'Darwin' else False,
            'Tool presence only; no Keychain item or password accessed')
        if postconf:
            config = {}
            for key in ['relayhost', 'smtp_sasl_auth_enable', 'smtp_tls_security_level']:
                code, output = run([postconf, '-h', key])
                if code == 0:
                    config[key] = output.strip()
            add('Relay configuration inspected', len(config) == 3, 'Configuration read without password maps')
            add('SMTP delivery topology', bool(config.get('relayhost')),
                'Relay configured' if config.get('relayhost') else 'No relayhost: confirm intentional direct delivery, DNS and network policy', False)
            add('Relay authentication configuration', config.get('smtp_sasl_auth_enable') == 'yes',
                'SASL enabled; actual credentials/login not tested' if config.get('smtp_sasl_auth_enable') == 'yes' else 'Confirm authentication requirements for the selected relay/direct-delivery topology', False)
            add('SMTP TLS policy', config.get('smtp_tls_security_level') in ['encrypt', 'verify', 'secure', 'dane', 'dane-only'],
                'Configured policy checked; peer trust and actual TLS handshake not tested', False)
        if system == 'Darwin':
            postqueue = tool('postqueue', '/usr/sbin/postqueue')
            active = bool(postqueue and run([postqueue, '-p'])[0] == 0)
            ondemand = False
            launchctl = tool('launchctl')
            plist = Path('/System/Library/LaunchDaemons/com.apple.postfix.master.plist')
            if launchctl and plist.is_file():
                try:
                    with plist.open('rb') as f:
                        settings = plistlib.load(f)
                    ondemand = bool(settings.get('QueueDirectories') and run([launchctl, 'print', 'system/com.apple.postfix.master'])[0] == 0)
                except (OSError, plistlib.InvalidFileException):
                    pass
            add('Transport activation', active or ondemand,
                'Mail service responds' if active else 'Loaded on-demand queue activation detected' if ondemand else 'Service not responding and no loaded on-demand activation found')
    else:
        add('Selected mail application installed', discover_client(args.route, args.client_path) is not None,
            'Installation detected without launching the application')
        add('Client signing and account readiness', False,
            'Confirm configured sending account, certificate/private key, email trust, signing control, SMTP access and usable automation/session', False)
        if args.route in ['apple-mail', 'outlook']:
            add('Client workflow validated', False,
                'Detection only: no established end-to-end signing workflow for this application in this skill', False)
    for name, supplied in [('Personal bundle readable', args.p12), ('Verification trust material readable', args.trust_anchor)]:
        if supplied:
            p = Path(supplied).expanduser()
            add(name, p.is_file() and os.access(p, os.R_OK), 'File readability checked; contents not printed or unlocked')
        else:
            add(name, False, 'Resolve selected identity credentials/trust material separately', False)
    add('SMTP connectivity and login', False, 'Not attempted: requires the selected configured route; successful submission still does not prove receipt', False)
    add('Received-mail access', False, 'Confirm access to the intended recipient’s exact received message', False)
    return {'route': args.route, 'verification': verification,
            'static_requirements_met': not any(x['required'] and x['status'] == 'missing' for x in checks),
            'ready_to_send': False,
            'note': 'Read-only static checks. Resolve manual requirements, certificate checks and user authorization before sending.',
            'checks': checks}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--route', required=True, choices=['native-macos', 'thunderbird', 'apple-mail', 'outlook'])
    p.add_argument('--verification', default='auto', choices=['auto', 'client', 'openssl'])
    p.add_argument('--delegated', action='store_true')
    p.add_argument('--client-path')
    p.add_argument('--p12')
    p.add_argument('--trust-anchor')
    result = inspect(p.parse_args())
    print(json.dumps(result, indent=2, ensure_ascii=False))
    return 0 if result['static_requirements_met'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
