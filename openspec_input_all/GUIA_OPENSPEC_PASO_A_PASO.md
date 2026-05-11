---
noteId: "d052cb10428011f19e45b1ec7d5cc7f3"
tags: []

---

# Guía OpenSpec con contexto PEMA_LARES

## 1) Preparar una carpeta única de entrada

Ya está creada en esta ruta:

- d:\Documentos_William_Saenz\medical_data\response-contabo\openspec_input_all

Incluye:

- pema_lares_openapi.yaml
- pema_lares_ddl.sql
- pema_lares_rules.yaml
- pema_lares_perfiles_roles.md
- .notebook/tmp
- INVENTARIO.txt

## 2) Flujo recomendado usando esta carpeta de contexto

1. Abrir terminal en esta carpeta:
   - d:\Documentos_William_Saenz\medical_data\response-contabo\openspec_input_all
2. Ejecutar: openspec init
3. Verificar que OpenSpec cree sus archivos base.
4. Crear un cambio y adjuntar como contexto los archivos pema_lares.
5. Validar: openspec validate
6. Revisar estado: openspec status

## 2.1) Comandos exactos para que OpenSpec detecte este contexto

Ejecuta estos comandos dentro de esta carpeta:

1. Inicializar OpenSpec:
   - openspec init
2. Verificar que detecta estructura de trabajo:
   - openspec list
   - openspec list --specs
3. Crear un cambio base para cargar contexto PEMA_LARES:
   - openspec new change integrar-contexto-pema-lares --description "Incorporar contexto OpenAPI/DDL/Rules/Perfiles"
4. Revisar el cambio creado:
   - openspec show integrar-contexto-pema-lares --type change
5. Validar consistencia:
   - openspec validate --all --strict
6. Ver estado final de artefactos:
   - openspec status

Nota: si quieres evitar prompts interactivos en CI o scripts, usa:
- openspec validate --all --strict --no-interactive
- openspec show integrar-contexto-pema-lares --type change --no-interactive

## 2.2) ¿Cómo sabe OpenSpec de dónde tomar el contexto?

OpenSpec toma contexto del directorio actual donde ejecutas el comando y de los artefactos que quedan dentro de la estructura openspec/changes.

Regla práctica:

1. Si ejecutas openspec en openspec_input_all, el contexto base es el contenido de esa carpeta.
2. Cuando creas un change, OpenSpec crea openspec/changes/<nombre-del-change>/README.md.
3. Ahí debes documentar explícitamente las fuentes de contexto que aplican al cambio:
   - pema_lares_openapi.yaml
   - pema_lares_ddl.sql
   - pema_lares_rules.yaml
   - pema_lares_perfiles_roles.md
   - .notebook/tmp (si necesitas trazabilidad de extracción)

Sugerencia: después de crear el change, abre su README.md y agrega una sección "Fuentes de contexto" con esos archivos.

## 2.3) Árbol esperado de OpenSpec

Después de openspec init:

```text
openspec_input_all/
├── .notebook/
├── pema_lares_openapi.yaml
├── pema_lares_ddl.sql
├── pema_lares_rules.yaml
├── pema_lares_perfiles_roles.md
├── INVENTARIO.txt
├── GUIA_OPENSPEC_PASO_A_PASO.md
└── openspec/
   ├── config.yaml
   ├── changes/
   │   └── archive/
   └── specs/
```

## 2.4) Plantilla para README del change

Ya tienes una plantilla lista para usar en:

- TEMPLATE_README_CHANGE_PEMA_LARES.md

Uso recomendado:

1. Crear el change:
   - openspec new change integrar-contexto-pema-lares --description "Incorporar contexto OpenAPI/DDL/Rules/Perfiles"
2. Copiar el contenido de TEMPLATE_README_CHANGE_PEMA_LARES.md en:
   - openspec/changes/integrar-contexto-pema-lares/README.md
3. Validar:
   - openspec validate --all --strict

Después de openspec new change integrar-contexto-pema-lares:

```text
openspec_input_all/
└── openspec/
   ├── config.yaml
   ├── specs/
   └── changes/
      ├── archive/
      └── integrar-contexto-pema-lares/
         ├── .openspec.yaml
         └── README.md
```

## 3) Rastrear Front y Back con este contexto

Para cada proyecto real (Front o Back):

1. Entrar a la carpeta del proyecto.
2. Ejecutar: openspec init
3. Crear especificaciones base de:
   - arquitectura
   - módulos
   - contratos API
   - reglas de negocio
   - datos y persistencia
4. Incorporar como referencia los archivos de esta carpeta consolidada (pema_lares_*).
5. Registrar brechas entre código real y documentación.
6. Ejecutar validación antes de crear nuevos cambios.

Comandos mínimos por proyecto (frontend o backend):

1. openspec init
2. openspec new change baseline-contexto-lares --description "Baseline del proyecto con contexto PEMA_LARES"
3. openspec list
4. openspec show baseline-contexto-lares --type change
5. openspec validate --all --strict
6. openspec status

## 4) Comandos útiles de OpenSpec

- openspec --help
- openspec list
- openspec list --specs
- openspec show <item>
- openspec validate
- openspec status
- openspec change
- openspec spec
- openspec archive <change-name>

## 5) Estrategia para unir Front y Back

1. Inicializar OpenSpec en frontend y backend por separado.
2. Definir un glosario común (entidades, estados, eventos y perfiles).
3. Mantener una matriz de trazabilidad:
   - Pantalla Front -> Endpoint Back -> Regla de negocio -> Tabla
4. Versionar artefactos pema_lares y vincularlos en ambos proyectos.

## 6) Recomendación práctica para tu caso

- Usa esta carpeta consolidada como paquete de contexto compartido.
- No borres .notebook/tmp porque contiene extracción y trazabilidad del manual.
- Ejecuta OpenSpec dentro de cada proyecto real para que rastree su código de forma nativa.
