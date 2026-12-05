import os

import pytest


def pytest_collection_modifyitems(config, items):
    """`pytest -m integration` without the share fails, instead of passing with every test skipped."""
    if config.getoption("markexpr") == "integration" and not os.environ.get("MEDIAD_TEST_SHARE_URL"):
        raise pytest.UsageError("-m integration needs MEDIAD_TEST_SHARE_URL: start the demo share (compose.yaml)")
