import json
import os
import sys
import shutil
import tempfile
import plistlib
import argparse
import subprocess
import base64
from datetime import datetime, timedelta, timezone

from BuildEnvironment import run_executable_with_output, check_run_system


def remap_application_identifier(value, old_bundle_id, new_bundle_id):
    if not isinstance(value, str):
        return value
    suffixes = (
        '.watchkitapp.watchkitextension',
        '.NotificationContent',
        '.NotificationService',
        '.BroadcastUpload',
        '.SiriIntents',
        '.WidgetRuntime',
        '.watchkitapp',
        '.Widget',
        '.Share',
    )
    for suffix in suffixes:
        old_identifier = '.' + old_bundle_id + suffix
        if value.endswith(old_identifier):
            return value[:-len(old_identifier)] + '.' + new_bundle_id + suffix
    old_identifier = '.' + old_bundle_id
    if value.endswith(old_identifier):
        return value[:-len(old_identifier)] + '.' + new_bundle_id
    return value


def setup_temp_keychain(p12_path, p12_password=''):
    """Create a temporary keychain and import the p12 certificate."""
    keychain_name = 'generate-profiles-temp.keychain'
    keychain_password = 'temp123'

    # Delete if exists
    run_executable_with_output('security', arguments=['delete-keychain', keychain_name], check_result=False)

    # Create keychain
    run_executable_with_output('security', arguments=[
        'create-keychain', '-p', keychain_password, keychain_name
    ], check_result=True)

    # Add to search list
    existing = run_executable_with_output('security', arguments=['list-keychains', '-d', 'user'])
    run_executable_with_output('security', arguments=[
        'list-keychains', '-d', 'user', '-s', keychain_name, existing.replace('"', '')
    ], check_result=True)

    # Unlock and set settings
    run_executable_with_output('security', arguments=['set-keychain-settings', keychain_name])
    run_executable_with_output('security', arguments=[
        'unlock-keychain', '-p', keychain_password, keychain_name
    ])

    # Import p12
    run_executable_with_output('security', arguments=[
        'import', p12_path, '-k', keychain_name, '-P', p12_password,
        '-T', '/usr/bin/codesign', '-T', '/usr/bin/security'
    ], check_result=True)

    # Set partition list for access
    run_executable_with_output('security', arguments=[
        'set-key-partition-list', '-S', 'apple-tool:,apple:', '-k', keychain_password, keychain_name
    ], check_result=True)

    return keychain_name


def cleanup_temp_keychain(keychain_name):
    """Remove the temporary keychain."""
    run_executable_with_output('security', arguments=['delete-keychain', keychain_name], check_result=False)


def get_signing_identity_from_p12(p12_path, p12_password=''):
    """Extract the common name (signing identity) from the p12 certificate."""
    proc = subprocess.Popen(
        ['openssl', 'pkcs12', '-in', p12_path, '-passin', 'pass:' + p12_password, '-nokeys', '-legacy'],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE
    )
    cert_pem, _ = proc.communicate()

    proc2 = subprocess.Popen(
        ['openssl', 'x509', '-noout', '-subject', '-nameopt', 'oneline,-esc_msb'],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE
    )
    subject, _ = proc2.communicate(cert_pem)
    subject = subject.decode('utf-8').strip()

    # Parse CN from subject line like: subject= C = AE, O = ..., CN = Some Name
    if 'CN = ' in subject:
        cn = subject.split('CN = ')[-1].split(',')[0].strip()
        return cn

    return None


def get_certificate_base64_from_p12(p12_path, p12_password=''):
    """Extract the certificate as base64 from p12 file."""
    # Extract certificate in PEM format
    proc = subprocess.Popen(
        ['openssl', 'pkcs12', '-in', p12_path, '-passin', 'pass:' + p12_password, '-nokeys', '-legacy'],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE
    )
    cert_pem, _ = proc.communicate()

    # Convert to DER format
    proc2 = subprocess.Popen(
        ['openssl', 'x509', '-outform', 'DER'],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE
    )
    cert_der, _ = proc2.communicate(cert_pem)

    return base64.b64encode(cert_der).decode('utf-8')


def process_provisioning_profile(source, destination, certificate_data, signing_identity, keychain_name, expiration_date=None, old_bundle_id=None, new_bundle_id=None):
    parsed_plist = run_executable_with_output('security', arguments=['cms', '-D', '-i', source], check_result=True)
    parsed_plist_file = tempfile.mktemp()
    with open(parsed_plist_file, 'w+') as file:
        profile = plistlib.loads(parsed_plist.encode('utf-8'))

        if expiration_date is not None:
            profile['ExpirationDate'] = expiration_date
        if old_bundle_id and new_bundle_id:
            entitlements = profile.get('Entitlements', {})
            entitlements['application-identifier'] = remap_application_identifier(
                entitlements.get('application-identifier'), old_bundle_id, new_bundle_id
            )
            old_app_group_id = 'group.' + old_bundle_id
            new_app_group_id = 'group.' + new_bundle_id
            app_group_ids = entitlements.get('com.apple.security.application-groups', [])
            entitlements['com.apple.security.application-groups'] = [
                new_app_group_id if app_group_id == old_app_group_id else app_group_id
                for app_group_id in app_group_ids
            ]

        file.write(plistlib.dumps(profile, fmt=plistlib.FMT_XML).decode('utf-8'))

    # Remove all existing developer certificates
    while True:
        result = run_executable_with_output('plutil', arguments=['-remove', 'DeveloperCertificates.0', parsed_plist_file], check_result=False)
        if result is None or 'Could not' in str(result) or result == '':
            # Check if the removal actually failed by trying to extract
            check = run_executable_with_output('plutil', arguments=['-extract', 'DeveloperCertificates.0', 'raw', parsed_plist_file], check_result=False)
            if check is None or 'Could not' in str(check):
                break

    # Insert the new certificate
    run_executable_with_output('plutil', arguments=['-insert', 'DeveloperCertificates.0', '-data', certificate_data, parsed_plist_file])

    # Remove the DER-Encoded-Profile (signature)
    run_executable_with_output('plutil', arguments=['-remove', 'DER-Encoded-Profile', parsed_plist_file])

    # Sign with the certificate from the temporary keychain
    run_executable_with_output('security', arguments=[
        'cms', '-S', '-k', keychain_name, '-N', signing_identity, '-i', parsed_plist_file, '-o', destination
    ], check_result=True)

    os.unlink(parsed_plist_file)


def generate_provisioning_profiles(source_path, destination_path, certs_path, renew_expiration_days=None, old_bundle_id=None, new_bundle_id=None):
    p12_path = os.path.join(certs_path, 'SelfSigned.p12')

    if not os.path.exists(p12_path):
        print('{} does not exist'.format(p12_path))
        sys.exit(1)

    if not os.path.exists(destination_path):
        print('{} does not exist'.format(destination_path))
        sys.exit(1)

    # Extract certificate info from p12
    p12_password = ''  # fake-codesigning uses empty password
    certificate_data = get_certificate_base64_from_p12(p12_path, p12_password)
    signing_identity = get_signing_identity_from_p12(p12_path, p12_password)

    if not signing_identity:
        print('Could not extract signing identity from {}'.format(p12_path))
        sys.exit(1)

    print('Using signing identity: {}'.format(signing_identity))

    expiration_date = None
    if renew_expiration_days is not None:
        expiration_date = datetime.now(timezone.utc) + timedelta(days=renew_expiration_days)
        print('Renewing profile expiration dates through {}'.format(expiration_date.isoformat()))
    if old_bundle_id and new_bundle_id:
        print('Remapping profile application identifiers from {} to {}'.format(old_bundle_id, new_bundle_id))

    # Setup temporary keychain with the certificate
    keychain_name = setup_temp_keychain(p12_path, p12_password)

    try:
        for file_name in os.listdir(source_path):
            if file_name.endswith('.mobileprovision'):
                print('Processing {}'.format(file_name))
                process_provisioning_profile(
                    source=os.path.join(source_path, file_name),
                    destination=os.path.join(destination_path, file_name),
                    certificate_data=certificate_data,
                    signing_identity=signing_identity,
                    keychain_name=keychain_name,
                    expiration_date=expiration_date,
                    old_bundle_id=old_bundle_id,
                    new_bundle_id=new_bundle_id,
                )
        print('Done. Generated {} profiles.'.format(
            len([f for f in os.listdir(destination_path) if f.endswith('.mobileprovision')])
        ))
    finally:
        cleanup_temp_keychain(keychain_name)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(prog='generate-profiles')
    parser.add_argument('--source', required=True, help='Directory containing source provisioning profiles.')
    parser.add_argument('--destination', required=True, help='Existing directory for generated profiles.')
    parser.add_argument('--certs', required=True, help='Directory containing SelfSigned.p12.')
    parser.add_argument('--renew-expiration-days', type=int, help='Set generated profile expiration to this many days from now.')
    parser.add_argument('--old-bundle-id', help='Base bundle identifier in source profiles.')
    parser.add_argument('--new-bundle-id', help='Base bundle identifier for generated profiles.')
    args = parser.parse_args()

    if args.renew_expiration_days is not None and args.renew_expiration_days <= 0:
        parser.error('--renew-expiration-days must be positive')
    if bool(args.old_bundle_id) != bool(args.new_bundle_id):
        parser.error('--old-bundle-id and --new-bundle-id must be supplied together')
    generate_provisioning_profiles(args.source, args.destination, args.certs, args.renew_expiration_days, args.old_bundle_id, args.new_bundle_id)
