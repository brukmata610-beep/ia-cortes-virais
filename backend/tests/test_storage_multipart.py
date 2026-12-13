from app.services import storage

STORAGE_SETTINGS = {
    "storage_endpoint_url": "https://s3.example.com",
    "storage_region": "us-east-005",
    "storage_bucket": "bucket-teste",
    "storage_access_key_id": "id-teste",
    "storage_secret_access_key": "segredo-teste",
}


def test_url_assinada_da_parte_tem_numero_upload_e_assinatura(make_settings):
    settings = make_settings(**STORAGE_SETTINGS)

    url = storage.presign_part_url(
        settings, "sources/u/p/original.mp4", "abc", 3, 600
    )

    assert url.startswith("https://s3.example.com/")
    assert "bucket-teste/sources/u/p/original.mp4" in url
    assert "partNumber=3" in url
    assert "uploadId=abc" in url
    assert "X-Amz-Signature=" in url
