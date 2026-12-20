import secrets
from unittest.mock import Mock

from app.security import check_password
from app.storage import S3Storage


def test_variant_password_policy():
    generated = "Aa1!" + secrets.token_urlsafe(32)
    assert check_password(generated, 15)["ok"]
    assert not check_password("Aa1!short", 15)["ok"]
    assert not check_password("NoSymbols123456789", 15)["ok"]


def test_signed_attachment_url():
    storage = S3Storage.__new__(S3Storage)
    storage.bucket = "project-test"
    storage.client = Mock()
    storage.client.generate_presigned_url.return_value = "https://example.test/signed"
    assert storage.signed_url("items/1/abc", "paper.pdf") == "https://example.test/signed"
    storage.client.generate_presigned_url.assert_called_once_with(
        "get_object",
        Params={
            "Bucket": "project-test",
            "Key": "items/1/abc",
            "ResponseContentDisposition": "attachment; filename*=UTF-8''paper.pdf",
        },
        ExpiresIn=60,
    )
