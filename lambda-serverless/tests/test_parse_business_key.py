from src.handler import parse_business_key


def test_parse_business_key_happy_path():
    key = "respond/2026/03-marzo/02-0403/afiliados_polars_optimized_con_pac.xlsx"
    meta = parse_business_key(key)

    assert meta["prefix"] == "respond"
    assert meta["year"] == "2026"
    assert meta["month"] == "03-marzo"
    assert meta["folder_date"] == "02-0403"
    assert meta["filename"].endswith(".xlsx")


def test_parse_business_key_short_key():
    key = "respond/afiliados_polars_optimized_con_pac.xlsx"
    meta = parse_business_key(key)
    assert meta["year"] == "unknown"
    assert meta["month"] == "unknown"
    assert meta["folder_date"] == "unknown"
