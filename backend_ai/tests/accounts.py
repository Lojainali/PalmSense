"""Signed-in fixture accounts kept in temporary files, never the real databases."""
from pathlib import Path
from unittest.mock import patch

from backend_ai import main as api


def use_test_accounts(case, directory, emails=('farmer@example.com', 'other@example.com')):
    """Gives one test its own accounts and sessions stores; returns the accounts."""
    users = {email: {'password': '', 'doc': {'email': email}} for email in emails}
    for item in [patch.object(api, 'persistent_users', users),
                 patch.object(api, 'USERS_DB_FILE', str(Path(directory) / 'users.json')),
                 patch.object(api, 'persistent_sessions', {}),
                 patch.object(api, 'SESSIONS_DB_FILE', str(Path(directory) / 'sessions.json'))]:
        item.start()
        case.addCleanup(item.stop)
    return users


def bearer(email='farmer@example.com'):
    """Headers of a new sign-in session for a fixture account."""
    return {'Authorization': f'Bearer {api.issue_token(email)}'}
