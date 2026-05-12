import argparse
import csv
import datetime as dt
import hashlib
import json
import logging
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import pandas as pd

LOGGER = logging.getLogger("sync_request_to_s3")
MONTH_FOLDER_RE = re.compile(r"^\d{1,2}-[a-zA-Z]+$")
FILE_DATE_RE = re.compile(r"_(\d{8})(?:-(\d{2}))?$")
NON_ALNUM_RE = re.compile(r"[^a-z0-9]+")
SPANISH_MONTHS = {
    "01": "enero",
    "02": "febrero",
    "03": "marzo",
    "04": "abril",
    "05": "mayo",
    "06": "junio",
    "07": "julio",
    "08": "agosto",
    "09": "septiembre",
    "10": "octubre",
    "11": "noviembre",
    "12": "diciembre",
}


@dataclass
class FileCandidate:
    file_path: Path
    size: int
    mtime: int


def utc_now() -> str:
    return dt.datetime.utcnow().replace(microsecond=0).isoformat() + "Z"


def setup_logging(log_level: str) -> None:
    level_name = (log_level or "INFO").upper()
    level = getattr(logging, level_name, logging.INFO)
    logging.basicConfig(
        level=level,
        format="%(asctime)s [%(levelname)s] %(message)s",
        datefmt="%Y-%m-%d %H:%M:%S",
    )


def load_config(config_path: Path) -> dict:
    if not config_path.exists():
        raise FileNotFoundError(f"No existe el archivo de config: {config_path}")
    with config_path.open("r", encoding="utf-8") as f:
        cfg = json.load(f)

    required = ["aws_region", "bucket_name", "root_path", "lake_prefix"]
    missing = [k for k in required if not cfg.get(k)]
    if missing:
        raise ValueError(f"Faltan llaves requeridas en config: {', '.join(missing)}")

    cfg.setdefault("target_file_prefixes", ["AT_DEV_", "ATHENA_DEV_"])
    cfg.setdefault("target_extensions", [".xlsx", ".csv"])
    cfg.setdefault("state_csv_path", ".state/request_file_state.csv")
    cfg.setdefault("run_logs_dir", "logs/request")
    cfg.setdefault("local_parquet_dir", ".staging/request_parquet")
    cfg.setdefault("audit_prefix", "audit/request")
    cfg.setdefault("run_crawler_on_change", True)
    cfg.setdefault("glue_crawler_name", "union_request")
    return cfg


def run_aws(cmd: List[str], region: str) -> Tuple[int, str, str]:
    full_cmd = ["aws", "--region", region] + cmd
    proc = subprocess.run(full_cmd, capture_output=True, text=True)
    return proc.returncode, proc.stdout.strip(), proc.stderr.strip()


def file_sha256(path: Path, chunk_size: int = 1024 * 1024) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(chunk_size)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def load_state(state_csv_path: Path) -> Dict[str, dict]:
    state: Dict[str, dict] = {}
    if not state_csv_path.exists():
        return state

    with state_csv_path.open("r", encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        for row in reader:
            state[row["file_path"]] = row
    return state


def save_state(state_csv_path: Path, state: Dict[str, dict]) -> None:
    state_csv_path.parent.mkdir(parents=True, exist_ok=True)
    fields = [
        "file_path",
        "size",
        "mtime",
        "source_sha256",
        "parquet_sha256",
        "s3_key",
        "rows",
        "columns",
        "last_uploaded_utc",
    ]
    with state_csv_path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        for key in sorted(state.keys()):
            writer.writerow(state[key])


def is_month_folder(folder_name: str) -> bool:
    return bool(MONTH_FOLDER_RE.match(folder_name.strip()))


def discover_candidates(root: Path, target_prefixes: List[str], target_extensions: List[str]) -> List[FileCandidate]:
    prefixes = [p.lower() for p in target_prefixes if str(p).strip()]
    extensions = {ext.lower() for ext in target_extensions if str(ext).strip()}

    candidates: List[FileCandidate] = []
    for base, _, files in os.walk(root):
        base_path = Path(base)
        if not is_month_folder(base_path.name):
            continue

        for filename in files:
            lower = filename.lower()
            if Path(lower).suffix not in extensions:
                continue
            if not any(lower.startswith(prefix) for prefix in prefixes):
                continue

            fpath = base_path / filename
            stat = fpath.stat()
            candidates.append(
                FileCandidate(
                    file_path=fpath,
                    size=stat.st_size,
                    mtime=int(stat.st_mtime),
                )
            )

    return sorted(candidates, key=lambda c: str(c.file_path).lower())


def sanitize_column(name: str, position: int) -> str:
    raw = str(name).strip().lower()
    cleaned = NON_ALNUM_RE.sub("_", raw).strip("_")
    if not cleaned:
        cleaned = f"col_{position}"
    return cleaned


def normalize_columns(cols: List[str]) -> List[str]:
    result: List[str] = []
    seen: Dict[str, int] = {}
    for idx, col in enumerate(cols):
        base = sanitize_column(col, idx)
        count = seen.get(base, 0)
        unique = f"{base}_{count + 1}" if count > 0 else base
        seen[base] = count + 1
        result.append(unique)
    return result


def normalize_object_columns_for_parquet(df: pd.DataFrame) -> pd.DataFrame:
    object_cols = list(df.select_dtypes(include=["object"]).columns)
    for col in object_cols:
        def normalize_value(v):
            if pd.isna(v):
                return v
            if isinstance(v, (bytes, bytearray)):
                return v.decode("utf-8", errors="replace")
            return str(v)

        df[col] = df[col].map(normalize_value).astype("string")
    return df


def read_csv_with_fallback(source_file: Path) -> pd.DataFrame:
    try:
        return pd.read_csv(source_file, encoding="utf-8-sig")
    except UnicodeDecodeError:
        return pd.read_csv(source_file, encoding="latin-1")


def convert_source_to_parquet(source_file: Path, parquet_file: Path, source_sha: str) -> Tuple[int, int]:
    suffix = source_file.suffix.lower()
    if suffix == ".xlsx":
        df = pd.read_excel(source_file, engine="openpyxl")
    elif suffix == ".csv":
        df = read_csv_with_fallback(source_file)
    else:
        raise ValueError(f"Extension no soportada para conversion: {source_file.name}")

    df.columns = normalize_columns([str(c) for c in df.columns])
    df = normalize_object_columns_for_parquet(df)
    df["ingestion_ts_utc"] = utc_now()
    df["source_file"] = source_file.name
    df["source_sha256"] = source_sha

    parquet_file.parent.mkdir(parents=True, exist_ok=True)
    df.to_parquet(parquet_file, index=False, engine="pyarrow", compression="snappy")
    return len(df), len(df.columns)


def parse_date_range_from_filename(file_name: str) -> Tuple[str, str, str]:
    stem = Path(file_name).stem
    match = FILE_DATE_RE.search(stem)
    if not match:
        raise ValueError(f"No se pudo extraer fecha del nombre de archivo: {file_name}")

    start = match.group(1)
    end_day = match.group(2)

    year = start[0:4]
    month_num = start[4:6]
    start_day = start[6:8]
    month_name = SPANISH_MONTHS.get(month_num, "desconocido")
    month_partition = f"{month_num}-{month_name}"

    if end_day:
        day_folder = f"{start_day}-{end_day}"
    else:
        day_folder = start_day

    return year, month_partition, day_folder


def infer_lake_s3_key(file_path: Path, lake_prefix: str) -> str:
    year, month_partition, day_folder = parse_date_range_from_filename(file_path.name)
    prefix = lake_prefix.strip("/")
    return (
        f"{prefix}/year={year}/month={month_partition}/day_folder={day_folder}/{file_path.stem}.parquet"
    )


def s3_object_exists(bucket: str, key: str, region: str) -> bool:
    rc, _, _ = run_aws(["s3", "ls", f"s3://{bucket}/{key}"], region)
    return rc == 0


def copy_s3_to_audit(bucket: str, key: str, audit_key: str, region: str) -> None:
    rc, out, err = run_aws(["s3", "cp", f"s3://{bucket}/{key}", f"s3://{bucket}/{audit_key}", "--only-show-errors"], region)
    if rc != 0:
        raise RuntimeError(f"No se pudo respaldar a auditoria. out={out} err={err}")


def upload_file(local_file: Path, bucket: str, key: str, region: str) -> None:
    rc, out, err = run_aws(["s3", "cp", str(local_file), f"s3://{bucket}/{key}", "--only-show-errors"], region)
    if rc != 0:
        raise RuntimeError(f"No se pudo subir archivo. out={out} err={err}")


def append_run_log(run_logs_dir: Path, run_id: str, records: List[dict]) -> Path:
    run_logs_dir.mkdir(parents=True, exist_ok=True)
    path = run_logs_dir / f"run_{run_id}.csv"
    fields = [
        "run_id",
        "timestamp_utc",
        "file_path",
        "size",
        "mtime",
        "source_sha256",
        "parquet_sha256",
        "rows",
        "columns",
        "status",
        "reason",
        "s3_key",
        "audit_key",
    ]
    with path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        for r in records:
            writer.writerow(r)
    return path


def start_crawler_if_needed(crawler_name: str, region: str) -> Tuple[bool, str]:
    if not crawler_name.strip():
        return False, "crawler_no_configurado"
    rc, out, err = run_aws(["glue", "start-crawler", "--name", crawler_name], region)
    if rc == 0:
        return True, "crawler_iniciado"
    if "CrawlerRunningException" in err:
        return False, "crawler_ya_en_ejecucion"
    return False, f"crawler_error:{err or out}"


def main() -> int:
    setup_logging(os.environ.get("SYNC_LOG_LEVEL", "INFO"))

    parser = argparse.ArgumentParser(
        description="Convierte Request AT_DEV/ATHENA_DEV a Parquet, sincroniza a S3 y ejecuta crawler"
    )
    parser.add_argument("--config", default="config.request.json", help="Ruta al JSON de configuracion")
    args = parser.parse_args()

    try:
        cfg = load_config(Path(args.config))
    except Exception as e:
        LOGGER.exception("Error cargando configuracion")
        print(f"Error cargando configuracion: {e}")
        return 1

    root_path = Path(cfg["root_path"])
    if not root_path.exists():
        print(f"No existe la ruta raiz: {root_path}")
        return 1

    region = cfg["aws_region"]
    bucket = cfg["bucket_name"]
    lake_prefix = cfg["lake_prefix"]
    audit_prefix = cfg["audit_prefix"].strip("/")
    state_csv_path = Path(cfg["state_csv_path"])
    run_logs_dir = Path(cfg["run_logs_dir"])
    local_parquet_dir = Path(cfg["local_parquet_dir"])

    state = load_state(state_csv_path)
    candidates = discover_candidates(
        root_path,
        cfg.get("target_file_prefixes", ["AT_DEV_", "ATHENA_DEV_"]),
        cfg.get("target_extensions", [".xlsx", ".csv"]),
    )

    run_id = dt.datetime.utcnow().strftime("%Y%m%dT%H%M%SZ")
    records: List[dict] = []
    any_uploaded = False

    print(f"Archivos candidatos detectados: {len(candidates)}")

    for candidate in candidates:
        file_path = candidate.file_path
        file_key = str(file_path)
        old = state.get(file_key)

        record = {
            "run_id": run_id,
            "timestamp_utc": utc_now(),
            "file_path": file_key,
            "size": candidate.size,
            "mtime": candidate.mtime,
            "source_sha256": "",
            "parquet_sha256": "",
            "rows": "0",
            "columns": "0",
            "status": "",
            "reason": "",
            "s3_key": "",
            "audit_key": "",
        }

        if old and int(old.get("size", "0")) == candidate.size and int(old.get("mtime", "0")) == candidate.mtime:
            record["status"] = "skip"
            record["reason"] = "sin_cambios_size_mtime"
            record["source_sha256"] = old.get("source_sha256", "")
            record["parquet_sha256"] = old.get("parquet_sha256", "")
            record["rows"] = old.get("rows", "0")
            record["columns"] = old.get("columns", "0")
            record["s3_key"] = old.get("s3_key", "")
            records.append(record)
            continue

        source_sha = file_sha256(file_path)
        record["source_sha256"] = source_sha

        if old and old.get("source_sha256") == source_sha:
            state[file_key] = {
                "file_path": file_key,
                "size": str(candidate.size),
                "mtime": str(candidate.mtime),
                "source_sha256": source_sha,
                "parquet_sha256": old.get("parquet_sha256", ""),
                "s3_key": old.get("s3_key", ""),
                "rows": old.get("rows", "0"),
                "columns": old.get("columns", "0"),
                "last_uploaded_utc": old.get("last_uploaded_utc", ""),
            }
            record["status"] = "skip"
            record["reason"] = "sin_cambio_hash"
            record["parquet_sha256"] = old.get("parquet_sha256", "")
            record["rows"] = old.get("rows", "0")
            record["columns"] = old.get("columns", "0")
            record["s3_key"] = old.get("s3_key", "")
            records.append(record)
            continue

        try:
            s3_key = infer_lake_s3_key(file_path, lake_prefix)
            record["s3_key"] = s3_key

            year, month_partition, day_folder = parse_date_range_from_filename(file_path.name)
            local_parquet_path = (
                local_parquet_dir
                / f"year={year}"
                / f"month={month_partition}"
                / f"day_folder={day_folder}"
                / f"{file_path.stem}.parquet"
            )

            rows, cols = convert_source_to_parquet(file_path, local_parquet_path, source_sha)
            parquet_sha = file_sha256(local_parquet_path)
            record["parquet_sha256"] = parquet_sha
            record["rows"] = str(rows)
            record["columns"] = str(cols)

            if s3_object_exists(bucket, s3_key, region):
                ts = dt.datetime.utcnow().strftime("%Y%m%dT%H%M%SZ")
                partition_path = s3_key.rsplit("/", 1)[0]
                lake_prefix_clean = lake_prefix.strip("/")
                relative_partition = partition_path.replace(lake_prefix_clean, "", 1).strip("/")
                audit_key = f"{audit_prefix}/history/{relative_partition}/{ts}_{file_path.stem}.parquet".replace("//", "/")
                copy_s3_to_audit(bucket, s3_key, audit_key, region)
                record["audit_key"] = audit_key

            upload_file(local_parquet_path, bucket, s3_key, region)
            any_uploaded = True

            state[file_key] = {
                "file_path": file_key,
                "size": str(candidate.size),
                "mtime": str(candidate.mtime),
                "source_sha256": source_sha,
                "parquet_sha256": parquet_sha,
                "s3_key": s3_key,
                "rows": str(rows),
                "columns": str(cols),
                "last_uploaded_utc": utc_now(),
            }
            record["status"] = "uploaded"
            record["reason"] = "parquet_nuevo_o_actualizado"
        except Exception as e:
            LOGGER.exception("Error procesando archivo %s", file_path)
            record["status"] = "error"
            record["reason"] = str(e)

        records.append(record)

    save_state(state_csv_path, state)

    run_log_path = append_run_log(run_logs_dir, run_id, records)
    try:
        upload_file(
            run_log_path,
            bucket,
            f"{audit_prefix}/control-data/runs/{run_log_path.name}",
            region,
        )
        upload_file(
            state_csv_path,
            bucket,
            f"{audit_prefix}/control-data/state/file_state_{run_id}.csv",
            region,
        )
        upload_file(
            state_csv_path,
            bucket,
            f"{audit_prefix}/control-data/state/file_state_latest.csv",
            region,
        )
    except Exception as e:
        print(f"Advertencia: no se pudo subir algun control-data a S3: {e}")

    crawler_status = "crawler_no_ejecutado"
    if any_uploaded and bool(cfg.get("run_crawler_on_change", True)):
        _, crawler_status = start_crawler_if_needed(cfg.get("glue_crawler_name", ""), region)

    uploaded = sum(1 for r in records if r["status"] == "uploaded")
    skipped = sum(1 for r in records if r["status"] == "skip")
    errors = sum(1 for r in records if r["status"] == "error")

    print(
        f"Resumen run_id={run_id} uploaded={uploaded} skipped={skipped} "
        f"errors={errors} crawler={crawler_status}"
    )
    return 0 if errors == 0 else 2


if __name__ == "__main__":
    sys.exit(main())
