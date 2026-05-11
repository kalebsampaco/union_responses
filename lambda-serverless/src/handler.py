import csv
import io
import json
import os
from datetime import datetime, timezone
from typing import Dict, List, Tuple
from urllib.parse import unquote_plus

import boto3
import pymysql
from openpyxl import load_workbook

s3 = boto3.client("s3")


def parse_business_key(key: str) -> Dict[str, str]:
    parts = key.strip("/").split("/")
    if len(parts) < 5:
        return {
            "prefix": "respond",
            "year": "unknown",
            "month": "unknown",
            "folder_date": "unknown",
            "filename": parts[-1] if parts else "unknown.xlsx",
        }
    return {
        "prefix": parts[0],
        "year": parts[1],
        "month": parts[2],
        "folder_date": parts[3],
        "filename": parts[4],
    }


def read_xlsx_rows(bucket: str, key: str) -> Tuple[List[str], List[List[str]]]:
    obj = s3.get_object(Bucket=bucket, Key=key)
    data = obj["Body"].read()
    wb = load_workbook(io.BytesIO(data), read_only=True, data_only=True)
    ws = wb.active

    rows = list(ws.iter_rows(values_only=True))
    if not rows:
        return [], []

    header = [str(c).strip() if c is not None else "" for c in rows[0]]
    payload_rows: List[List[str]] = []
    for r in rows[1:]:
        normalized = ["" if c is None else str(c) for c in r]
        # Excluye filas completamente vacias.
        if any(col.strip() for col in normalized):
            payload_rows.append(normalized)
    return header, payload_rows


def upload_control_csv(bucket: str, control_key: str, record: Dict[str, str]) -> None:
    buff = io.StringIO()
    writer = csv.DictWriter(buff, fieldnames=list(record.keys()))
    writer.writeheader()
    writer.writerow(record)

    s3.put_object(
        Bucket=bucket,
        Key=control_key,
        Body=buff.getvalue().encode("utf-8"),
        ContentType="text/csv",
    )


def upload_normalized_csv(
    bucket: str,
    normalized_key: str,
    header: List[str],
    rows: List[List[str]],
) -> None:
    buff = io.StringIO()
    writer = csv.writer(buff)
    if header:
        writer.writerow(header)
    writer.writerows(rows)

    s3.put_object(
        Bucket=bucket,
        Key=normalized_key,
        Body=buff.getvalue().encode("utf-8"),
        ContentType="text/csv",
    )


def aurora_insert_if_enabled(header: List[str], rows: List[List[str]]) -> int:
    enabled = os.getenv("ENABLE_AURORA_INSERT", "false").lower() == "true"
    if not enabled:
        return 0

    host = os.getenv("DB_HOST", "")
    user = os.getenv("DB_USER", "")
    password = os.getenv("DB_PASSWORD", "")
    db_name = os.getenv("DB_NAME", "")
    table = os.getenv("AURORA_TABLE", "union_responses")
    port = int(os.getenv("DB_PORT", "3306"))

    if not all([host, user, password, db_name]) or not header:
        return 0

    cols = ", ".join([f"`{c}`" for c in header])
    placeholders = ", ".join(["%s"] * len(header))
    sql = f"INSERT INTO `{table}` ({cols}) VALUES ({placeholders})"

    conn = pymysql.connect(
        host=host,
        user=user,
        password=password,
        database=db_name,
        port=port,
        autocommit=False,
        connect_timeout=10,
    )

    inserted = 0
    try:
        with conn.cursor() as cur:
            for row in rows:
                if len(row) < len(header):
                    row = row + [""] * (len(header) - len(row))
                elif len(row) > len(header):
                    row = row[: len(header)]
                cur.execute(sql, row)
                inserted += 1
        conn.commit()
    finally:
        conn.close()

    return inserted


def lambda_handler(event, context):
    control_prefix = os.getenv("CONTROL_PREFIX", "audit/control-data/lambda")
    normalized_prefix = os.getenv("NORMALIZED_PREFIX", "staging/normalized")

    processed = []

    for rec in event.get("Records", []):
        bucket = rec["s3"]["bucket"]["name"]
        key = unquote_plus(rec["s3"]["object"]["key"])

        meta = parse_business_key(key)
        header, rows = read_xlsx_rows(bucket, key)

        ts = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        base_name = meta["filename"].rsplit(".", 1)[0]

        normalized_key = (
            f"{normalized_prefix}/{meta['year']}/{meta['month']}/{meta['folder_date']}/{base_name}.csv"
        )
        upload_normalized_csv(bucket, normalized_key, header, rows)

        inserted = aurora_insert_if_enabled(header, rows)

        control_record = {
            "processed_at_utc": ts,
            "source_bucket": bucket,
            "source_key": key,
            "normalized_key": normalized_key,
            "row_count": str(len(rows)),
            "column_count": str(len(header)),
            "columns": json.dumps(header, ensure_ascii=True),
            "aurora_rows_inserted": str(inserted),
            "status": "ok",
        }
        control_key = (
            f"{control_prefix}/{meta['year']}/{meta['month']}/{meta['folder_date']}/"
            f"control_{base_name}_{ts}.csv"
        )
        upload_control_csv(bucket, control_key, control_record)

        processed.append(
            {
                "bucket": bucket,
                "key": key,
                "normalized_key": normalized_key,
                "rows": len(rows),
                "cols": len(header),
            }
        )

    return {
        "statusCode": 200,
        "processed": processed,
    }
