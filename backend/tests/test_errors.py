def test_rota_inexistente_usa_o_formato_padrao_de_erro(client):
    response = client.get("/nao-existe")

    assert response.status_code == 404
    body = response.json()
    assert body["error"]["status"] == 404
    assert "message" in body["error"]
