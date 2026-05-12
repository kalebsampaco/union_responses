# vm-s3-sync

Proceso diario en Windows para convertir archivos Excel a Parquet, cargarlos a S3 y actualizar metadatos para Athena.

## Flujo

1. Escanea recursivamente la ruta raiz (`Respond/...`) por anio/mes/subcarpetas.
2. Busca `afiliados_polars_optimized_con_pac*.xlsx`.
3. Si hay varios en una carpeta, toma el de mayor tamano.
4. Aplica delta por `size + mtime + hash`.
5. Convierte el XLSX a Parquet (`snappy`) con columnas normalizadas.
6. Sube a S3 en formato particionado para Athena:
   - `lake/union_responses/year=YYYY/month=MM-mes/day_folder=DD-.../archivo.parquet`
7. Si el objeto existe y cambia, guarda historial en:
   - `audit/history/...`
8. Guarda control-data y estado en:
   - `audit/control-data/runs/`
   - `audit/control-data/state/`
9. Si hubo cambios, dispara Glue Crawler (opcional).

## Requisitos

- Windows 10/Server con Python 3.10+
- AWS CLI v2 autenticado
- Dependencias Python:

```bat
pip install -r requirements.txt
```

## Configuracion

1. Copiar `config.example.json` a `config.json`
2. Ajustar:
   - `bucket_name`
   - `root_path`
   - `lake_prefix`
   - `glue_crawler_name`

Ejemplo minimo:

```json
{
  "aws_region": "us-east-1",
  "bucket_name": "mi-bucket",
  "root_path": "C:\\Users\\oscar.gallo\\Documents\\ProyectoUnionResponses\\Respond",
  "lake_prefix": "lake/union_responses",
  "glue_crawler_name": "union-responses-crawler"
}
```

## Ejecucion manual

```bat
python sync_to_s3.py --config config.json
```

## Programacion diaria en Windows

`run_sync.bat` ya ejecuta el proceso. Crear tarea diaria:

```bat
schtasks /Create /TN "UnionResponses-Daily-Sync" /TR "C:\ruta\vm-s3-sync\run_sync.bat" /SC DAILY /ST 01:10 /F
```

Hora sugerida: `01:10` (America/Bogota).

## Pipeline separado para Request

Se incluyo un flujo independiente para no mezclar Request y Response:

- Script: `sync_request_to_s3.py`
- Config: `config.request.json` (copiar desde `config.request.example.json`)
- Runner: `run_sync_request.bat`

Reglas del flujo Request:

- Escanea recursivamente bajo `Request/...`.
- Solo procesa archivos ubicados en carpetas finales con formato `N-Mes` (ej: `1-Enero`, `9-Septiembre`, `2-Febrero`).
- Solo toma archivos que comienzan por `AT_DEV_` o `ATHENA_DEV_`.
- Lee fecha desde el sufijo del nombre:
   - `_20260123-25` -> day_folder `23-25`
   - `_20260126` -> day_folder `26`
- Convierte a Parquet y sube a prefijo S3 independiente del Response.

Ejemplo de config Request:

```json
{
   "aws_region": "us-east-1",
   "bucket_name": "proyecto-union-responses",
   "root_path": "C:\\Users\\oscar.gallo\\Documents\\ProyectoUnionResponses\\Request",
   "lake_prefix": "lake/union_requests/request_dev",
   "glue_crawler_name": "union-requests-crawler"
}
```

Ejecucion manual Request:

```bat
python sync_request_to_s3.py --config config.request.json
```

## Glue Crawler y Athena

1. Crear un Glue Crawler sobre:
   - `s3://<bucket>/lake/union_responses/`
2. Base sugerida:
   - `union_responses_db`
3. El script lanza `start-crawler` solo cuando sube archivos nuevos/cambiados.

## Seguridad IAM recomendada

- Archivo de referencia: `iam-policy-s3-minimum.json`
- Agregar permisos Glue para crawler:
  - `glue:StartCrawler`
  - `glue:GetCrawler`
