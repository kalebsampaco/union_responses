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

YEAR_RE = re.compile(r"^\d{4}$")
MONTH_RE = re.compile(r"^\d{2}-.+")
NON_ALNUM_RE = re.compile(r"[^a-z0-9]+")
LOGGER = logging.getLogger("sync_to_s3")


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
    LOGGER.info("Logger inicializado con nivel=%s", logging.getLevelName(level))


def load_config(config_path: Path) -> dict:
    if not config_path.exists():
        raise FileNotFoundError(f"No existe el archivo de config: {config_path}")
    with config_path.open("r", encoding="utf-8") as f:
        cfg = json.load(f)

    required = ["aws_region", "bucket_name", "root_path", "lake_prefix"]
    missing = [k for k in required if not cfg.get(k)]
    if missing:
        raise ValueError(f"Faltan llaves requeridas en config: {', '.join(missing)}")

    cfg.setdefault("target_file_stem", "afiliados_polars_optimized_con_pac")
    cfg.setdefault("target_extension", ".xlsx")
    cfg.setdefault("target_file_names", [])
    cfg.setdefault("target_file_prefixes", [])
    cfg.setdefault("state_csv_path", ".state/file_state.csv")
    cfg.setdefault("run_logs_dir", "logs")
    cfg.setdefault("local_parquet_dir", ".staging/parquet")
    cfg.setdefault("audit_prefix", "audit")
    cfg.setdefault("run_crawler_on_change", True)
    cfg.setdefault("glue_crawler_name", "")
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


def discover_candidates(
    root: Path,
    target_stem: str,
    target_ext: str,
    target_file_names: List[str],
    target_file_prefixes: List[str],
) -> List[FileCandidate]:
    supported_extensions = {".xlsx", ".csv"}
    explicit_names = {
        name.strip().lower()
        for name in target_file_names
        if str(name).strip()
    }
    explicit_prefixes = [
        pfx.strip().lower()
        for pfx in target_file_prefixes
        if str(pfx).strip()
    ]

    if explicit_names or explicit_prefixes:
        selected: List[FileCandidate] = []
        for base, _, files in os.walk(root):
            base_path = Path(base)
            for filename in files:
                lower_name = filename.lower()
                if Path(lower_name).suffix not in supported_extensions:
                    continue
                if lower_name not in explicit_names and not any(
                    lower_name.startswith(prefix) for prefix in explicit_prefixes
                ):
                    continue
                fpath = base_path / filename
                stat = fpath.stat()
                selected.append(
                    FileCandidate(
                        file_path=fpath,
                        size=stat.st_size,
                        mtime=int(stat.st_mtime),
                    )
                )
        return sorted(selected, key=lambda c: str(c.file_path).lower())

    grouped: Dict[str, List[FileCandidate]] = {}
    stem_lower = target_stem.lower()
    ext_lower = target_ext.lower()

    for base, _, files in os.walk(root):
        base_path = Path(base)
        matches: List[FileCandidate] = []
        for filename in files:
            lower = filename.lower()
            if not lower.endswith(ext_lower):
                continue
            name_without_ext = lower[: -len(ext_lower)]
            if not name_without_ext.startswith(stem_lower):
                continue

            fpath = base_path / filename
            stat = fpath.stat()
            matches.append(
                FileCandidate(
                    file_path=fpath,
                    size=stat.st_size,
                    mtime=int(stat.st_mtime),
                )
            )

        if matches:
            grouped[str(base_path)] = matches

    selected: List[FileCandidate] = []
    for candidates in grouped.values():
        # Si hay varios en la misma carpeta, se toma el de mayor tamano.
        best = sorted(candidates, key=lambda c: (c.size, c.file_path.name.lower()), reverse=True)[0]
        selected.append(best)

    return sorted(selected, key=lambda c: str(c.file_path).lower())


def normalize_month(month_folder: str) -> str:
    return month_folder.strip().lower().replace(" ", "-")


def find_last_business_triplet(parts: List[str]) -> Optional[Tuple[str, str, str]]:
    triplet: Optional[Tuple[str, str, str]] = None
    for i in range(len(parts) - 2):
        if YEAR_RE.match(parts[i]) and MONTH_RE.match(parts[i + 1]):
            triplet = (parts[i], parts[i + 1], parts[i + 2])
    return triplet


def infer_partition_info(file_path: Path, root_path: Path) -> Tuple[str, str, str]:
    try:
        relative = file_path.relative_to(root_path)
        folder_parts = list(relative.parts[:-1])
    except ValueError:
        folder_parts = list(file_path.parts[:-1])

    triplet = find_last_business_triplet(folder_parts)
    if triplet:
        year, month_folder, day_folder = triplet
        return year, normalize_month(month_folder), day_folder

    now = dt.datetime.now()
    return str(now.year), f"{now.month:02d}-desconocido", "sin-fecha"


def infer_lake_s3_key(file_path: Path, root_path: Path, lake_prefix: str) -> str:
    year, month_norm, day_folder = infer_partition_info(file_path, root_path)
    file_name = f"{file_path.stem}.parquet"
    prefix = lake_prefix.strip("/")
    dataset_prefix = infer_dataset_prefix(file_path.name)
    return (
        f"{prefix}/{dataset_prefix}/year={year}/month={month_norm}/day_folder={day_folder}/{file_name}"
    )


def infer_dataset_prefix(file_name: str) -> str:
    lower_name = file_name.lower()
    if lower_name.startswith("contratos_at_dev_"):
        return "contratos_at_dev"
    if lower_name.startswith("resultado_validacion_historicos_"):
        return "resultado_validacion_historicos"
    if lower_name.startswith("0202_afiliados_polars_optimized_con_pac"):
        return "afiliados_polars_optimized_con_pac"
    return "otros"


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
        if count > 0:
            unique = f"{base}_{count + 1}"
        else:
            unique = base
        seen[base] = count + 1
        result.append(unique)
    return result


def normalize_object_columns_for_parquet(df: pd.DataFrame, source_name: str) -> pd.DataFrame:
    object_cols = list(df.select_dtypes(include=["object"]).columns)
    if not object_cols:
        return df

    LOGGER.info(
        "Archivo=%s columnas object detectadas=%s",
        source_name,
        len(object_cols),
    )

    for col in object_cols:
        non_null = df[col].dropna()
        if non_null.empty:
            df[col] = df[col].astype("string")
            continue

        type_counts = non_null.map(lambda v: type(v).__name__).value_counts().to_dict()
        LOGGER.info(
            "Archivo=%s columna=%s tipos_detectados=%s",
            source_name,
            col,
            type_counts,
        )

        def normalize_value(v):
            if pd.isna(v):
                return v
            if isinstance(v, (bytes, bytearray)):
                return v.decode("utf-8", errors="replace")
            return str(v)

        # Convertimos columnas object a string para estabilizar schema en pyarrow.
        df[col] = df[col].map(normalize_value).astype("string")

    return df


def read_csv_with_fallback(source_file: Path) -> pd.DataFrame:
    try:
        return pd.read_csv(source_file, encoding="utf-8-sig")
    except UnicodeDecodeError:
        return pd.read_csv(source_file, encoding="latin-1")


def convert_xlsx_to_parquet(
    source_file: Path,
    parquet_file: Path,
    source_sha: str,
) -> Tuple[int, int]:
    LOGGER.info("Leyendo XLSX: %s", source_file)
    df = pd.read_excel(source_file, engine="openpyxl")
    df.columns = normalize_columns([str(c) for c in df.columns])
    df = normalize_object_columns_for_parquet(df, source_file.name)
    df["ingestion_ts_utc"] = utc_now()
    df["source_file"] = source_file.name
    df["source_sha256"] = source_sha

    parquet_file.parent.mkdir(parents=True, exist_ok=True)
    LOGGER.info("Escribiendo parquet: %s", parquet_file)
    df.to_parquet(parquet_file, index=False, engine="pyarrow", compression="snappy")
    return len(df), len(df.columns)


def convert_csv_to_parquet(
    source_file: Path,
    parquet_file: Path,
    source_sha: str,
) -> Tuple[int, int]:
    LOGGER.info("Leyendo CSV: %s", source_file)
    df = read_csv_with_fallback(source_file)
    df.columns = normalize_columns([str(c) for c in df.columns])
    df = normalize_object_columns_for_parquet(df, source_file.name)
    df["ingestion_ts_utc"] = utc_now()
    df["source_file"] = source_file.name
    df["source_sha256"] = source_sha

    parquet_file.parent.mkdir(parents=True, exist_ok=True)
    LOGGER.info("Escribiendo parquet: %s", parquet_file)
    df.to_parquet(parquet_file, index=False, engine="pyarrow", compression="snappy")
    return len(df), len(df.columns)


def convert_source_to_parquet(
    source_file: Path,
    parquet_file: Path,
    source_sha: str,
) -> Tuple[int, int]:
    suffix = source_file.suffix.lower()
    if suffix == ".xlsx":
        return convert_xlsx_to_parquet(source_file, parquet_file, source_sha)
    if suffix == ".csv":
        return convert_csv_to_parquet(source_file, parquet_file, source_sha)
    raise ValueError(f"Extension no soportada para conversion: {source_file.name}")


def s3_object_exists(bucket: str, key: str, region: str) -> bool:
    rc, _, _ = run_aws(["s3", "ls", f"s3://{bucket}/{key}"], region)
    return rc == 0


def copy_s3_to_audit(bucket: str, key: str, audit_key: str, region: str) -> None:
    src = f"s3://{bucket}/{key}"
    dst = f"s3://{bucket}/{audit_key}"
    rc, out, err = run_aws(["s3", "cp", src, dst, "--only-show-errors"], region)
    if rc != 0:
        raise RuntimeError(f"No se pudo respaldar a auditoria. out={out} err={err}")


def upload_file(local_file: Path, bucket: str, key: str, region: str) -> None:
    rc, out, err = run_aws(
        ["s3", "cp", str(local_file), f"s3://{bucket}/{key}", "--only-show-errors"],
        region,
    )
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
        description="Convierte XLSX a Parquet y sincroniza a S3 con control delta"
    )
    parser.add_argument("--config", default="config.json", help="Ruta al JSON de configuracion")
    args = parser.parse_args()

    try:
        cfg = load_config(Path(args.config))
    except Exception as e:
        LOGGER.exception("Error cargando configuracion desde %s", args.config)
        print(f"Error cargando configuracion: {e}")
        return 1

    root_path = Path(cfg["root_path"])
    if not root_path.exists():
        LOGGER.error("No existe la ruta raiz: %s", root_path)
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
    LOGGER.info("Registros cargados en state: %s", len(state))
    candidates = discover_candidates(
        root_path,
        cfg["target_file_stem"],
        cfg["target_extension"],
        cfg.get("target_file_names", []),
        cfg.get("target_file_prefixes", []),
    )

    run_id = dt.datetime.utcnow().strftime("%Y%m%dT%H%M%SZ")
    records: List[dict] = []
    any_uploaded = False

    LOGGER.info(
        "Inicio run_id=%s bucket=%s root_path=%s candidatos=%s",
        run_id,
        bucket,
        root_path,
        len(candidates),
    )
    print(f"Archivos candidatos detectados: {len(candidates)}")

    total = len(candidates)
    for idx, candidate in enumerate(candidates, start=1):
        file_path = candidate.file_path
        file_key = str(file_path)
        old = state.get(file_key)
        LOGGER.info("[%s/%s] Procesando archivo: %s", idx, total, file_path)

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
            LOGGER.info("[%s/%s] Skip por size/mtime sin cambios: %s", idx, total, file_path.name)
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
            LOGGER.info("[%s/%s] Skip por hash sin cambios: %s", idx, total, file_path.name)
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

        s3_key = infer_lake_s3_key(file_path, root_path, lake_prefix)
        record["s3_key"] = s3_key

        year, month_norm, day_folder = infer_partition_info(file_path, root_path)
        local_parquet_path = (
            local_parquet_dir
            / f"year={year}"
            / f"month={month_norm}"
            / f"day_folder={day_folder}"
            / f"{file_path.stem}.parquet"
        )

        try:
            LOGGER.info("[%s/%s] Convirtiendo a parquet: %s", idx, total, file_path.name)
            rows, cols = convert_source_to_parquet(file_path, local_parquet_path, source_sha)
            parquet_sha = file_sha256(local_parquet_path)
            record["parquet_sha256"] = parquet_sha
            record["rows"] = str(rows)
            record["columns"] = str(cols)

            if s3_object_exists(bucket, s3_key, region):
                LOGGER.info("[%s/%s] Objeto existe en S3, creando backup audit: %s", idx, total, s3_key)
                ts = dt.datetime.utcnow().strftime("%Y%m%dT%H%M%SZ")
                partition_path = s3_key.rsplit("/", 1)[0]
                lake_prefix_clean = lake_prefix.strip("/")
                relative_partition = partition_path.replace(lake_prefix_clean, "", 1).strip("/")
                audit_key = (
                    f"{audit_prefix}/history/{relative_partition}/{ts}_{file_path.stem}.parquet"
                )
                audit_key = audit_key.replace("//", "/")
                copy_s3_to_audit(bucket, s3_key, audit_key, region)
                record["audit_key"] = audit_key

            upload_file(local_parquet_path, bucket, s3_key, region)
            LOGGER.info("[%s/%s] Upload completado: s3://%s/%s", idx, total, bucket, s3_key)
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
            LOGGER.exception("[%s/%s] Error procesando archivo: %s", idx, total, file_path)
            record["status"] = "error"
            record["reason"] = str(e)

        records.append(record)

    save_state(state_csv_path, state)
    LOGGER.info("State guardado en: %s", state_csv_path)

    run_log_path = append_run_log(run_logs_dir, run_id, records)
    LOGGER.info("Run CSV guardado en: %s", run_log_path)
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
        LOGGER.warning("No se pudo subir control-data a S3: %s", e)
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
    LOGGER.info(
        "Resumen run_id=%s uploaded=%s skipped=%s errors=%s crawler=%s",
        run_id,
        uploaded,
        skipped,
        errors,
        crawler_status,
    )
    return 0 if errors == 0 else 2


if __name__ == "__main__":
    sys.exit(main())
