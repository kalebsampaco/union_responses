---
noteId: "cf8c57f03d0811f19e45b1ec7d5cc7f3"
tags: []

---

# lambda-serverless

Repositorio serverless para procesar archivos `.xlsx` que llegan a S3.

## Flujo

1. Evento `ObjectCreated` en `s3://<bucket>/respond/.../*.xlsx`
2. Lambda lee el archivo Excel
3. Normaliza a CSV y guarda en:
   - `staging/normalized/<anio>/<mes>/<carpeta-fecha>/<archivo>.csv`
4. Guarda control-data CSV en:
   - `audit/control-data/lambda/<anio>/<mes>/<carpeta-fecha>/...`
5. (Opcional) Inserta en Aurora si `ENABLE_AURORA_INSERT=true`

## Parametros

- Region: `us-east-1` (default)
- Bucket parametrizable:
  - variable de entorno `BUCKET_NAME`
  - o `--param="bucketName=mi-bucket"`

## Despliegue

```bash
npm install
python -m venv .venv
. .venv/Scripts/activate
pip install -r requirements.txt

set BUCKET_NAME=mi-bucket-parametrizable
npx serverless deploy --region us-east-1 --stage dev
```

## Prueba local

```bash
. .venv/Scripts/activate
pip install -r requirements.txt
npx serverless invoke local -f ingestXlsx --path events/s3_event.json
```

## Pipeline Azure DevOps

Se incluye un pipeline en `azure-pipelines.yml` con dos etapas:

1. `Validate`: valida sintaxis Python, ejecuta pruebas y valida plantilla Serverless.
2. `Deploy`: despliega con Serverless a AWS.

Variables recomendadas en Azure DevOps (Library o Pipeline Variables):

- `AWS_ACCESS_KEY_ID` (secret)
- `AWS_SECRET_ACCESS_KEY` (secret)
- `BUCKET_NAME`
- `AWS_REGION` (default `us-east-1`)
- `STAGE` (default `dev`)
- `CONTROL_PREFIX`
- `NORMALIZED_PREFIX`
- `ENABLE_AURORA_INSERT`
- `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`, `DB_NAME`, `AURORA_TABLE`

Tambien tienes una plantilla local de variables en `.env.example`.

## Variables para Aurora (opcional)

- `ENABLE_AURORA_INSERT=true`
- `DB_HOST`
- `DB_PORT` (default 3306)
- `DB_USER`
- `DB_PASSWORD`
- `DB_NAME`
- `AURORA_TABLE`

## Nota

La insercion directa a Aurora funciona mejor cuando ya existe una tabla con columnas alineadas al encabezado del Excel. Para escenarios con esquema variable, se recomienda una capa intermedia (validacion/mapeo) antes del insert.
